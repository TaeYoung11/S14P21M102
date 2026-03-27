import 'dart:async';

import 'package:flutter/material.dart';

import '../../css_style.dart';
import '../../app_settings.dart';
import '../../route_flow/route_manager.dart';
import '../../utils/vibration_util.dart';
import '../ar/models/route_step.dart';
import '../ar/models/step_type.dart';
import '../search/models/route_api_models.dart';
import '../search/models/route_ui_models.dart';
import '../search/services/route_realtime_adapter.dart';
import '../search/services/route_realtime_loader.dart';
import '../ar/models/transport_type.dart';
import '../../background_navigation_service.dart';
import '../../utils/foreground_util.dart';
import 'widgets/transit_route_timeline.dart';
import 'widgets/transport_status_card.dart';

/// 이동(탑승 중) 화면(버스/지하철 공통).
///
/// - 실시간 도착 정보(API 연동)
/// - 좌우 화살표로 전체 여정 단계 미리보기
/// - "전체 경로 보기" → 실제 정류장/역 타임라인 바텀시트
class RidingScreen extends StatefulWidget {
  final TransportType transportType;
  final String title;
  final RouteStep? routeStep;

  const RidingScreen({
    super.key,
    this.transportType = TransportType.subway,
    this.title = '',
    this.routeStep,
  });

  @override
  State<RidingScreen> createState() => _RidingScreenState();
}

class _RidingScreenState extends State<RidingScreen>
    with WidgetsBindingObserver {
  late final Timer _tipTimer;
  int _tipIndex = 0;

  final RouteRealtimeLoader _realtimeLoader = RouteRealtimeLoader();
  RouteStep? _routeStep;
  RouteSegmentDetail? _routeSegment;
  Timer? _realtimeTimer;
  bool _isRealtimeLoading = false;

  RealtimePanelData? _realtimeOrigin;
  RealtimePanelData? _realtimePanel; // UI 출력용 메인 패널
  bool _approachingNotified = false;

  /// 백그라운드에서 도착 감지 후 포그라운드 복귀 시 하차 화면 전환을 실행하기 위한 플래그
  bool _pendingArrivalNavigation = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  /// 버스가 출발지 정류장을 지나치면(=탑승 완료) true로 세팅 후 돌아오지 않음
  bool _busHasBoarded = false;

  /// 이전에 arrival1.leftStation > 0 이 확인됨 (기본값 0으로 오판정 방지)
  bool _originWasSeen = false;

  /// 탑승 직후 저장한 마지막 정류장 idx (백업 보호용)
  int _lastKnownBoardedIdx = 0;
  /// arrival1 기준 위치 추적 상태
  int? _currentIdx;
  /// 탑승 후 버스 위치 API에서 가져온 타겟 버스 스냅샷
  BusLocationSnapshot? _busLocSnapshot;
  /// 탑승 후 지하철 위치 API에서 가져온 타겟 지하철 스냅샷
  SubwayLocationSnapshot? _subwayLocSnapshot;

  List<String> get _tips => switch (widget.transportType) {
    TransportType.bus => const [
      "버스에서는 하차벨을 미리 눌러 주세요.",
      "문이 완전히 열린 뒤 천천히 승/하차하세요.",
      "안전을 위해 이동 중 통로 이동을 자제해 주세요.",
    ],
    TransportType.subway => const [
      "승강장 안전선 안쪽에서 대기하세요.",
      "문이 닫힐 때 무리하게 탑승하지 마세요.",
      "비상 상황 시 비상통화장치로 승무원에게 알려 주세요.",
    ],
    TransportType.walk => const ["안전을 위해 횡단보도에서 주위를 살펴 주세요."],
  };

  String get _label => switch (widget.transportType) {
    TransportType.bus => "버스 이동",
    TransportType.subway => "지하철 이동",
    TransportType.walk => "이동",
  };

  // 버스 번호 / 지하철 호선
  String get _vehicleName {
    final lane = _routeSegment?.laneName?.trim();
    if (lane != null && lane.isNotEmpty) return lane;
    return widget.title.trim().isNotEmpty ? widget.title.trim() : _label;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _routeStep = widget.routeStep;
    _routeSegment = _routeStep?.segment;

    // [Initialization Upgrade] RouteManager에 이미 매칭된 차량 정보가 있다면
    // 탑승 확인 단계를 거쳐 온 것이므로 즉시 '탑승 완료' 상태로 초기화합니다.
    final rm = RouteManager.instance;
    if (rm.matchedPlateNo != null || rm.matchedVehId != null) {
      _busHasBoarded = true;
      debugPrint('🚌 [RidingScreen] Detected pre-matched vehicle. Initializing as Boarded.');
    }

    if (_routeSegment != null) {
      _loadRealtimePanel();
      _startRealtimePolling();
    }
    _tipTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      setState(() => _tipIndex = (_tipIndex + 1) % _tips.length);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tipTimer.cancel();
    _realtimeTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed && _pendingArrivalNavigation) {
      _pendingArrivalNavigation = false;
      // 렌더링 파이프라인이 완전히 복구된 후 화면 전환 실행
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final rm = RouteManager.instance;
        if (rm.isActive && rm.currentStep?.stepType == StepType.riding) {
          debugPrint('🔔 [RidingScreen] App resumed → executing pending arrival navigation');
          rm.nextStep();
        }
      });
    }
  }

  // ─── 실시간 API ────────────────────────────────────────────────────────────

  void _startRealtimePolling() {
    _realtimeTimer?.cancel();
    _realtimeTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      if (_isRealtimeLoading) return;
      _loadRealtimePanel();
    });
  }

  Future<void> _loadRealtimePanel() async {
    final segment = _routeSegment;
    if (segment == null) return;
    if (_isRealtimeLoading) return;
    if (!mounted) return;

    setState(() => _isRealtimeLoading = true);
    try {
      // [Optimization] 탑승 상태에 따라 필요한 API만 선별적으로 호출하여 트래픽과 부하를 줄입니다.
      RealtimePanelData dataOrigin = const RealtimePanelData.empty();
      RealtimePanelData dataDest = const RealtimePanelData.empty();
      List<BusLocationSnapshot> busLocations = const [];
      List<SubwayLocationSnapshot> subwayLocations = const [];

      if (!_busHasBoarded || (_currentIdx == null || _currentIdx! <= 0)) {
        // 탑승 전이거나 섣불리 탑승 확인을 눌러 아직 첫 정류장을 완전히 지나지 않았다면 출발지 정보도 파악
        dataOrigin = await _realtimeLoader.load(segment, isRiding: false);
      }
      
      if (_busHasBoarded) {
        // 탑승 후: 내릴 정거장 정보(Destination)와 현재 차량의 실시간 위치 조회
        dataDest = await _realtimeLoader.load(segment, isRiding: true);
        if (segment.trafficType == 2) {
          busLocations = await _realtimeLoader.loadBusLocations(
            segment,
            matchedPlateNo: RouteManager.instance.matchedPlateNo,
          );
        } else if (segment.trafficType == 1) {
          subwayLocations = await _realtimeLoader.loadSubwayLocations(
            segment,
            matchedVehId: RouteManager.instance.matchedVehId,
          );
        }
      }
      if (!mounted) return;

      final rm = RouteManager.instance;

      // 2. 타겟 버스 선정: 사용자가 매칭한 버스 번호를 우선 사용.
      String? targetPlate = rm.matchedPlateNo;
      String? targetVehId = rm.matchedVehId;

      if (targetPlate == null && targetVehId == null) {
        // "출발지정류장ID에 버스가 없으면 그 직전 버스 기준으로..."
        if (dataOrigin.snapshots.isNotEmpty) {
          targetPlate = dataOrigin.snapshots.first.plateNo;
          targetVehId = dataOrigin.snapshots.first.vehId;
        }

        if ((targetPlate != null && targetPlate.isNotEmpty) || (targetVehId != null && targetVehId.isNotEmpty)) {
          rm.setMatchedVehicle(vehId: targetVehId, plateNo: targetPlate);
        }
      }

      // 빈 문자열인 경우 명시적 null 처리 (잘못된 매칭 방지)
      if (targetPlate != null && targetPlate.trim().isEmpty) targetPlate = null;
      if (targetVehId != null && targetVehId.trim().isEmpty) targetVehId = null;

      // 새로 매칭된 타겟 버스를 상태에 영구 등록하여
      // 버스가 정류장을 지나도 도착지 기준 API(dataDest)를 통해 추적을 이어가게 함!
      if (rm.matchedPlateNo == null && rm.matchedVehId == null && (targetPlate != null || targetVehId != null)) {
        rm.setMatchedVehicle(vehId: targetVehId, plateNo: targetPlate);
      }

      // 3. 타겟 버스의 뒷자리 4자리 추출
      final targetPlateSuffix = (targetPlate != null && targetPlate.length >= 4)
          ? targetPlate.substring(targetPlate.length - 4)
          : targetPlate;

      // 4. 각 API에서 타겟 버스 필터링 함수
      BusArrivalSnapshot? findTarget(RealtimePanelData panel) {
        if (targetPlateSuffix == null && targetVehId == null) return null;
        try {
          return panel.snapshots.firstWhere((s) {
            // [Optimization] 노선 번호(routeNo)도 일치하는지 확인하여 타 노선과의 중복 방지
            final bool routeMatch = s.routeNo.isNotEmpty && 
                (segment.laneName?.contains(s.routeNo) ?? true);
            
            if (targetVehId != null && s.vehId == targetVehId) return routeMatch;
            if (targetPlateSuffix != null &&
                s.plateNo != null &&
                s.plateNo!.length >= 4) {
              return s.plateNo!.substring(s.plateNo!.length - 4) == targetPlateSuffix && routeMatch;
            }
            return false;
          });
        } catch (_) {
          return null;
        }
      }

      final matchedAtOrigin = findTarget(dataOrigin);
      final matchedAtDest = findTarget(dataDest);

      // 패널 구성 헬퍼 (지역 변수로 캡처)
      RealtimePanelData localBuildMatchedPanel(
        RealtimePanelData basePanel,
        BusArrivalSnapshot matchedData,
      ) {
        return RealtimePanelData(
          headline: matchedData.routeNo,
          details: basePanel.details,
          expandLabel: basePanel.expandLabel,
          minutes: matchedData.remainMinutes,
          stops: matchedData.stationsLeft,
          message: matchedData.isArrivingSoon
              ? '곧 도착'
              : (matchedData.remainMinutes <= 0 && matchedData.stationsLeft <= 0
                    ? '곧 도착'
                    : null),
          extraInfo: [
            matchedData.congestion,
            matchedData.plateNo,
          ].whereType<String>().where((e) => e.isNotEmpty).join(' · '),
          snapshots: [matchedData],
        );
      }

      // --- 상태 업데이트용 로컬 변수 계산 ---
      bool nextOriginWasSeen = _originWasSeen;
      
      // [Critical Fix] 특정 타겟 버스(9691번 등)의 남은 정거장 정보를 전용으로 추출합니다.
      // 기존에는 snapshots.first를 사용해서, 타겟 버스 뒤에 오는 버스가 있으면 인덱스가 튀는 현상이 있었습니다.
      final matchedOriginStops = matchedAtOrigin?.stationsLeft;

      if (matchedOriginStops != null && matchedOriginStops > 0) {
        nextOriginWasSeen = true;
      }

      final destSnap = matchedAtDest; // 탑승 후 알 수 없는 열차의 목적지 예측을 막기 위해 무작위 첫 번째 열차(fallback) 삭제
      final nextDestStopsLeft = destSnap?.stationsLeft;

      final stations = segment.stations;
      final totalSegmentStops = stations.length;
      final stopsToDest = destSnap?.stationsLeft;

      bool nextBusHasBoarded = _busHasBoarded;
      if (!nextBusHasBoarded) {
        if (matchedOriginStops != null && matchedOriginStops > 0) {
          nextBusHasBoarded = false;
        } else if (nextOriginWasSeen && (matchedOriginStops == null || matchedOriginStops <= 0)) {
          // 출발지에 들어오는 버스를 한 번이라도 봤고, 이제 남은 정거장이 0이거나 리스트에서 사라졌다면 탑승으로 간주
          nextBusHasBoarded = true;
        }
      }

      int? nextLastKnownIdx = _lastKnownBoardedIdx;
      int? nextCurrentIdx = _currentIdx;
      BusLocationSnapshot? nextBusLoc;
      SubwayLocationSnapshot? nextSubwayLoc;

      if (stations.isNotEmpty) {
        if (nextBusHasBoarded) {
          // [기존 탑승 중 로직]
          if (segment.trafficType == 2 && busLocations.isNotEmpty) {
            final plate = rm.matchedPlateNo;
            if (plate != null && plate.length >= 4) {
              final suffix = plate.substring(plate.length - 4);
              nextBusLoc = busLocations.where((s) => s.busPlateNo.endsWith(suffix)).firstOrNull;
            }
            nextBusLoc ??= busLocations.first;
            nextSubwayLoc = null;

            int? midx;
            bool definitiveMatch = false;
            
            // 1. fromStationId로 매칭
            if (nextBusLoc.fromStationId != null) {
              final tid = nextBusLoc.fromStationId;
              final idx = stations.indexWhere((st) => 
                  st.stationId?.toString() == tid ||
                  st.localStationId == tid ||
                  st.arsId == tid);
              if (idx >= 0) {
                midx = idx;
                definitiveMatch = true;
              }
            }
            
            // 2. toStationId로 매칭 (성공시 midx - 1 지점이 현재 위치와 가까움)
            if (!definitiveMatch && nextBusLoc.toStationId != null) {
              final tid = nextBusLoc.toStationId;
              final tmidx = stations.indexWhere((st) => 
                  st.stationId?.toString() == tid ||
                  st.localStationId == tid ||
                  st.arsId == tid);
              if (tmidx > 0) {
                midx = tmidx - 1;
                definitiveMatch = true;
              } else if (tmidx == 0) {
                midx = -1; // 탑승 정류장이 '다음 역'이므로 접근 중
                definitiveMatch = true;
              }
            }

            // 3. 글로벌 노선 Seq 값이 로컬 역 순서와 우연히 동일하게 떨어지면 엉뚱한 역으로 매칭되므로(오류 원인) Seq 매칭은 삭제합니다.

            // 4. 이름 기반 매칭 추가
            if (!definitiveMatch) {
              final stNm = nextBusLoc.fromStationName;
              if (stNm != null && stNm.isNotEmpty) {
                final normalizedLive = RouteRealtimeAdapter.normalizeStationName(stNm);
                final idx = stations.indexWhere((st) => 
                    RouteRealtimeAdapter.normalizeStationName(st.name) == normalizedLive);
                if (idx >= 0) {
                  midx = idx;
                  definitiveMatch = true;
                }
              }
            }

            if (definitiveMatch && midx != null && midx >= 0) {
              nextLastKnownIdx = midx;
              nextCurrentIdx = midx;
              debugPrint('📏 [Match-Found] midx: $midx / $totalSegmentStops (from: ${nextBusLoc.fromStationId}, to: ${nextBusLoc.toStationId})');
            } else if ((definitiveMatch && midx == -1) || (matchedOriginStops != null && matchedOriginStops > 0)) {
               // 아직 도착 전 (midx = -1로 명확히 확정되었거나 혹은 출발역까지 남은 정거장이 있음)
               final stopsAway = matchedOriginStops ?? 1; // 기본값 1
               nextCurrentIdx = 0 - stopsAway;
               debugPrint('🕒 [Approaching-Boarding] Bus is $stopsAway stops away.');
            } else if (stopsToDest != null && stopsToDest == 0) {
              // 목적지 부근이거나 지나쳤을 가능성
               nextCurrentIdx = totalSegmentStops;
               debugPrint('🏁 [Passed-Alighting] Bus seems to have passed or arrived at destination.');
            } else {
               // 알 수 없는 상태, 이전 위치 유지
               debugPrint('❓ [Match-Failed] midx was null or invalid. Reverting to last known: $_lastKnownBoardedIdx');
               nextCurrentIdx = _lastKnownBoardedIdx;
            }
          } else if (segment.trafficType == 1 && subwayLocations.isNotEmpty) {
            String? vehId = rm.matchedVehId;

            // [Auto-Targeting] 탑승 시 API 한계로 vehId가 없을 경우, 현재 우리가 있다고 예상하는 역의 열차를 자동으로 물려줍니다.
            if ((vehId == null || vehId.isEmpty)) {
              final searchStartIdx = nextLastKnownIdx;
              final searchLimitIdx = (searchStartIdx + 1).clamp(0, stations.length - 2); 
              for (int i = searchStartIdx; i <= searchLimitIdx; i++) {
                final normSt = RouteRealtimeAdapter.normalizeStationName(stations[i].name);
                final trainAtSt = subwayLocations.where((s) => 
                    RouteRealtimeAdapter.normalizeStationName(s.stationName) == normSt
                ).firstOrNull;
                
                if (trainAtSt != null) {
                  vehId = trainAtSt.trainNo;
                  rm.setMatchedVehicle(vehId: vehId);
                  debugPrint('🚇 [Auto-Target] Locked onto train $vehId at $normSt');
                  break;
                }
              }
            }

            if (vehId != null && vehId.isNotEmpty) {
              nextSubwayLoc = subwayLocations.where((s) => s.trainNo == vehId).firstOrNull;
            }
            
            if (nextSubwayLoc != null) {
              final norm = RouteRealtimeAdapter.normalizeStationName(nextSubwayLoc.stationName);
              final midx = stations.indexWhere((st) => 
                  RouteRealtimeAdapter.normalizeStationName(st.name) == norm);
              if (midx >= 0) {
                nextLastKnownIdx = midx;
                nextCurrentIdx = midx;
              } else {
                nextCurrentIdx = _lastKnownBoardedIdx;
                // [Auto-Targeting Correction] 잡은 열차가 다음 역이 아닌 엉뚱한 역으로 빠졌다면(반대 방향 등) 타겟팅을 버립니다.
                if (nextCurrentIdx < totalSegmentStops - 2) {
                   rm.setMatchedVehicle(vehId: null, plateNo: targetPlate);
                   debugPrint('🚇 [Auto-Target-Drop] Train $vehId went off-route (Wrong direction?). Dropping target.');
                }
              }
            } else {
              // 지하철 실시간 조회가 안 되거나, vehId를 알 수 없는 경우 fallback 로직
              if (stopsToDest != null) {
                final cidx = (totalSegmentStops - 1 - stopsToDest).clamp(0, totalSegmentStops - 1);
                nextLastKnownIdx = cidx;
                nextCurrentIdx = cidx;
              } else {
                nextCurrentIdx = _lastKnownBoardedIdx;
              }
            }
          } else {
            if (stopsToDest != null) {
              final cidx = (totalSegmentStops - 1 - stopsToDest).clamp(0, totalSegmentStops - 1);
              nextLastKnownIdx = cidx;
              nextCurrentIdx = cidx;
            } else {
              nextCurrentIdx = _lastKnownBoardedIdx;
            }
          }
        } else {
          // [탑승 전: 출발지 접근 로직]
          nextBusLoc = null;
          nextSubwayLoc = null;
          if (matchedOriginStops != null) {
            // [Critical Fix] 반드시 매칭된 타겟 버스의 남은 정거장 정보를 음수로 변환합니다.
            nextCurrentIdx = 0 - matchedOriginStops; 
            debugPrint('🕒 [Approaching] Target Bus(${rm.matchedPlateNo}) is $matchedOriginStops stops away.');
          } else {
            nextCurrentIdx = null;
          }
        }
      }

      final nextRealtimeOrigin = matchedAtOrigin != null
          ? localBuildMatchedPanel(dataOrigin, matchedAtOrigin)
          : ((targetPlate == null && targetVehId == null) && dataOrigin.snapshots.isNotEmpty
                ? localBuildMatchedPanel(dataOrigin, dataOrigin.snapshots.first)
                : null);
      
      final nextRealtimeDest = matchedAtDest != null
          ? localBuildMatchedPanel(dataDest, matchedAtDest)
          : null; // [Critical Fix] 탑승 후 목적지 API에서 임의의 첫 번째 열차를 내 열차로 착각하지 않도록 방지

      final nextRealtimePanel = nextRealtimeOrigin ?? nextRealtimeDest ?? const RealtimePanelData.empty();

      // 하차 알림 로직 용 계산
      final leftStopsDestValue = nextDestStopsLeft ?? 999;
      final totalStopsCount = stations.length;
      
      final isOneStopAway = leftStopsDestValue == 1 || 
           (nextCurrentIdx != null && nextCurrentIdx >= 0 && totalStopsCount > 1 && nextCurrentIdx == totalStopsCount - 2);
           
      final isArrived = (leftStopsDestValue == 0 && nextDestStopsLeft != null) ||
           (nextRealtimeDest?.message?.contains('곧 도착') ?? false) ||
           (nextCurrentIdx != null && nextCurrentIdx >= 0 && totalStopsCount > 0 && nextCurrentIdx >= totalStopsCount - 1);

      final busId = segment.busId;
      if (segment.trafficType == 2) {
        debugPrint('🚌 [Riding-Status] BusID: $busId, Plate: $targetPlate, CurrentIdx: $nextCurrentIdx/$totalSegmentStops, Arrived: $isArrived');
      } else {
        debugPrint('🚇 [Riding-Status] Train: $targetVehId, CurrentIdx: $nextCurrentIdx/$totalSegmentStops, Arrived: $isArrived');
      }

      bool shouldNavigate = false;
      if (isArrived) {
        if (rm.isActive && rm.currentStep?.stepType == StepType.riding) {
          shouldNavigate = true;
        }
      }

      if (!mounted) return;

      bool shouldShowApproachingPopup = false;

      setState(() {
        _originWasSeen = nextOriginWasSeen;
        _busHasBoarded = nextBusHasBoarded;
        _lastKnownBoardedIdx = nextLastKnownIdx ?? _lastKnownBoardedIdx;
        _currentIdx = nextCurrentIdx;
        _busLocSnapshot = nextBusLoc;
        _subwayLocSnapshot = nextSubwayLoc;
        _realtimeOrigin = nextRealtimeOrigin;
        _realtimePanel = nextRealtimePanel;

        // 탑승 후(nextCurrentIdx >= 0)에만 하차 준비 알림 동작 (접근 중 오발 방지)
        if (isOneStopAway && !isArrived && nextCurrentIdx != null && nextCurrentIdx >= 0) {
          BackgroundNavigationService.updateStatus('내릴 준비', '다음 정류장이 목적지입니다! 하차를 준비해주세요.');
          if (!_approachingNotified) {
            AppSettingsStorage.getVibrationEnabled().then((isEnabled) {
              if (isEnabled) VibrationUtil.notifyApproaching();
            });
            _approachingNotified = true;
            shouldShowApproachingPopup = true;
          }
        } else if (!isArrived) {
          _approachingNotified = false;
          final currentIdxValue = nextCurrentIdx ?? 0;
          if (currentIdxValue >= 0) {
             final remainStops = (totalStopsCount - 1) - currentIdxValue;
             if (remainStops > 0) {
                final suffix = segment.trafficType == 2 ? '정거장' : '역';
                BackgroundNavigationService.updateStatus('탑승 이동 중', '목적지까지 $remainStops$suffix 남았습니다.');
             }
          } else {
             // 접근 중 (탑승 전): 출발 정류장까지 남은 거리 표시
             final stopsAway = currentIdxValue.abs();
             final suffix = segment.trafficType == 2 ? '정거장' : '역';
             BackgroundNavigationService.updateStatus('접근 중', '출발 $suffix까지 $stopsAway$suffix 남았습니다.');
          }
        }
      });

      // 1정거장 남음 팝업 (setState 외부에서 실행)
      if (shouldShowApproachingPopup && mounted) {
        final destName = segment.endName ?? '목적지';
        _showApproachingPopup(destName);
      }

      if (shouldNavigate) {
        // 도착 확정 → 폴링 즉시 중단하여 중복 nextStep 호출 방지
        _realtimeTimer?.cancel();
        _realtimeTimer = null;

        // 도착 시점에 즉시 진동 발생 (백그라운드에서도 동작)
        rm.markArrivalVibrationFired();
        AppSettingsStorage.getVibrationEnabled().then((isEnabled) {
          if (isEnabled) VibrationUtil.notifyArrival();
        });

        final destination = segment.endName ?? "도착지";
        BackgroundNavigationService.updateStatus(
          '🚩 하차 알림',
          "'$destination'에 도착했습니다. 안전하게 하차하세요.",
        );

        if (_lifecycleState == AppLifecycleState.resumed) {
          // 포그라운드 상태: 즉시 하차 화면으로 전환
          rm.nextStep();
        } else {
          // 백그라운드/잠금 상태: 알람처럼 전체 화면 알림을 띄우고, resumed 콜백에서 화면 전환 실행
          debugPrint('🔔 [RidingScreen] Arrival detected in background. Showing alarm-style alighting notification...');
          _pendingArrivalNavigation = true;
          ForegroundUtil.showAlightingAlarm(destination: destination);
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _realtimePanel = const RealtimePanelData.empty());
    } finally {
      if (mounted) setState(() => _isRealtimeLoading = false);
    }
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final rm = RouteManager.instance;

    return PopScope(
      canPop: !rm.isActive,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (rm.isActive) await rm.previousStep();
      },
      child: Scaffold(
        backgroundColor: AppColors.scaffoldBg,
        appBar: AppBar(
          title: Text(_label, style: AppTextStyles.title16Bold),
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            onPressed: () {
              if (rm.isActive) {
                rm.previousStep();
              } else {
                Navigator.pop(context);
              }
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          actions: [
            if (_routeSegment != null)
              TextButton.icon(
                onPressed: () => showTransitRouteSheet(
                  context,
                  segment: _routeSegment!,
                  realtimePanel: _realtimePanel,
                  isOriginRelative: _realtimeOrigin != null,
                  currentIdx: _currentIdx,
                  liveDataProvider: () => (
                    realtimePanel: _realtimePanel,
                    isOriginRelative: _realtimeOrigin != null,
                    currentIdx: _currentIdx,
                  ),
                ),
                icon: const Icon(Icons.format_list_bulleted_rounded, size: 16),
                label: const Text('전체 경로'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              children: [
                // ── 현재/다음 역 카드 ──
                _buildStationCard(),
                const SizedBox(height: 16),

                // ── 전체 노선 확인 버튼 (추가) ──
                if (_routeSegment != null) ...[
                  ElevatedButton.icon(
                    onPressed: () => showTransitRouteSheet(
                      context,
                      segment: _routeSegment!,
                      realtimePanel: _realtimePanel,
                      isOriginRelative: _realtimeOrigin != null,
                      currentIdx: _currentIdx,
                      liveDataProvider: () => (
                        realtimePanel: _realtimePanel,
                        isOriginRelative: _realtimeOrigin != null,
                        currentIdx: _currentIdx,
                      ),
                    ),
                    icon: const Icon(
                      Icons.format_list_bulleted_rounded,
                      size: 18,
                    ),
                    label: Text(
                      "${widget.transportType == TransportType.bus ? '버스' : '지하철'} 전체 경로 확인",
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.primary,
                      minimumSize: const Size(double.infinity, 54),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: AppColors.primary.withValues(alpha: 0.2),
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // ── 여정 전체 단계 탐색 ──
                if (rm.isActive) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const JourneyStepNavigator(),
                  ),
                  const SizedBox(height: 14),
                ],

                // ── 팁 배너 ──
                _buildTipBanner(),

                const SizedBox(height: 16),

                // ── 다음 단계 버튼 ──
                if (rm.isActive)
                  ElevatedButton.icon(
                    onPressed: rm.nextStep,
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: Text(
                      "${_routeSegment?.endName ?? '목적지'} 도착 및 하차",
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 2,
                      shadowColor: AppColors.primary.withValues(alpha: 0.3),
                    ),
                  ),
                const SizedBox(height: 10),

                // ── 경로 이탈/재탐색 버튼 ──
                OutlinedButton.icon(
                  onPressed: () => _showErrorReportDialog(context),
                  icon: const Icon(Icons.report_problem_outlined, size: 18),
                  label: const Text("잘못 타셨나요? 경로 재탐색"),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 44),
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent, width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── 현재/다음 역 카드 ─────────────────────────────────────────────────────

  Widget _buildStationCard() {
    final seg = _routeSegment;
    final currentName = seg?.startName ?? widget.title;
    final nextName = seg?.endName;

    final stations = seg?.stations ?? [];
    final currentIdx = _currentIdx; 
    
    String? currentStation;
    String? nextStation;
    String? finalStation = nextName;
    double progress = 0.0;

    // 메인 로직(updateBusLocation)에서 공들여 계산한 _currentIdx를 최우선으로 사용합니다.
    if (stations.isNotEmpty && currentIdx != null) {
      final totalStops = stations.length;
      if (currentIdx < 0) {
        // 탑승 전 (접근 중): 현재 정류장을 출발지로 고정
        currentStation = stations.first.name;
        nextStation = totalStops > 1 ? stations[1].name : (nextName ?? "도착");
        progress = 0.0;
      } else {
        final safeIdx = currentIdx.clamp(0, totalStops - 1);
        final nextIdx = safeIdx + 1;
        currentStation = stations[safeIdx].name;
        nextStation = nextIdx < totalStops ? stations[nextIdx].name : (nextName ?? "도착");
        progress = (totalStops > 1) ? (safeIdx / (totalStops - 1)).clamp(0.0, 1.0) : 1.0;
      }
    } else {
      currentStation = currentName;
      nextStation = nextName ?? "도착";
      progress = 0.0;
    }

    String? finalStatusMessage;
    if (stations.isNotEmpty && currentIdx != null) {
      if (currentIdx < 0) {
        final absIdx = currentIdx.abs();
        finalStatusMessage = "$absIdx정거장 전 접근 중";
      } else {
        final remaining = stations.length - 1 - currentIdx;
        if (remaining > 0) {
          finalStatusMessage = "$remaining정거장 남음";
        } else {
          finalStatusMessage = "곧 도착";
        }
      }
    }

    return Row(
      children: [
        Expanded(
          child: TransportStatusCard(
            transportType: widget.transportType,
            vehicleName: _vehicleName,
            vehicleId: (widget.transportType == TransportType.bus)
                ? (RouteManager.instance.matchedPlateNo ??
                      RouteManager.instance.matchedVehId ??
                      (_realtimeOrigin?.snapshots.isNotEmpty == true
                          ? _realtimeOrigin!.snapshots.first.plateNo
                          : null))
                : (widget.transportType == TransportType.subway
                      ? RouteManager.instance.matchedVehId 
                      : null),
            currentStation: currentStation,
            nextStation: nextStation,
            finalStation: finalStation,
            progress: progress,
            statusMessage: finalStatusMessage,
            busLocationInfo: _busLocSnapshot,
            subwayLocationInfo: _subwayLocSnapshot,
            followingSnapshots: (currentIdx != null && currentIdx < 0)
                ? _realtimeOrigin?.snapshots
                : null,
          ),
        ),
      ],
    );
  }

  // ─── 팁 배너 ───────────────────────────────────────────────────────────────

  Widget _buildTipBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.lightbulb_outline_rounded,
              size: 16,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: Text(
                _tips[_tipIndex],
                key: ValueKey<int>(_tipIndex),
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.black87,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── 1정거장 전 하차 준비 팝업 ────────────────────────────────────────────

  void _showApproachingPopup(String destination) {
    final suffix = widget.transportType == TransportType.bus ? '정거장' : '역';
    final icon = widget.transportType == TransportType.bus
        ? Icons.directions_bus_filled_rounded
        : Icons.directions_subway_filled_rounded;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        icon: Icon(icon, color: AppColors.primary, size: 40),
        title: const Text('하차 준비'),
        content: Text(
          "'$destination'까지 1$suffix 남았습니다.\n하차를 준비해 주세요!",
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
            ),
            child: const Text('확인', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  // ─── 경로 이탈 다이얼로그 ──────────────────────────────────────────────────

  void _showErrorReportDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('경로 이탈 확인'),
        content: const Text(
          '다른 노선을 타셨거나 경로를 벗어나셨나요?\n'
          '경로 검색 화면으로 이동하여 다시 검색할 수 있습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소', style: TextStyle(color: Colors.black54)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              RouteManager.instance.recalculateRoute();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('경로 재탐색'),
          ),
        ],
      ),
    );
  }
}
