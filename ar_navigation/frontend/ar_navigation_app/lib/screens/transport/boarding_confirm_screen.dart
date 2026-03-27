import 'dart:async';

import 'package:flutter/material.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/route_step.dart';
import '../ar/models/transport_type.dart';
import '../search/models/route_api_models.dart';
import '../search/models/route_ui_models.dart';
import '../search/services/route_realtime_loader.dart';

/// 탑승 확인 화면 (bus/subway).
class BoardingConfirmScreen extends StatefulWidget {
  final TransportType transportType;
  final String title;
  final RouteStep? routeStep;

  const BoardingConfirmScreen({
    super.key,
    this.transportType = TransportType.subway,
    this.title = '',
    this.routeStep,
  });

  @override
  State<BoardingConfirmScreen> createState() => _BoardingConfirmScreenState();
}

class _BoardingConfirmScreenState extends State<BoardingConfirmScreen> {
  final RouteRealtimeLoader _realtimeLoader = RouteRealtimeLoader();
  RouteStep? _routeStep;
  RouteSegmentDetail? _routeSegment;
  Timer? _realtimeTimer;
  bool _isRealtimeLoading = false;
  RealtimePanelData? _realtimePanel;

  IconData get _icon => switch (widget.transportType) {
    TransportType.bus => Icons.directions_bus_filled_rounded,
    TransportType.subway => Icons.directions_subway_filled_rounded,
    TransportType.walk => Icons.directions_walk_rounded,
  };

  String get _vehicleLabel => switch (widget.transportType) {
    TransportType.bus => '\uBC84\uC2A4',
    TransportType.subway => '\uC9C0\uD558\uCCA0',
    TransportType.walk => '\uB3C4\uBCF4',
  };

  String get _displayTitle =>
      widget.title.trim().isEmpty ? _vehicleLabel : widget.title.trim();

  @override
  void initState() {
    super.initState();
    _routeStep = widget.routeStep;
    _routeSegment = _routeStep?.segment;
    if (_routeSegment != null) {
      // 첫 로드는 initState 직후 단 1회만 실행
      _loadRealtimePanel();
      _startRealtimePolling();
    }
  }

  @override
  void dispose() {
    _realtimeTimer?.cancel();
    super.dispose();
  }

  void _startRealtimePolling() {
    _realtimeTimer?.cancel();
    // 탑승 안내 화면 - 사용자 요청에 따라 30초 주기로 통일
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
      final data = await _realtimeLoader.load(segment);
      if (!mounted) return;
      setState(() => _realtimePanel = data);
      _checkAutoBoarding();
    } catch (_) {
      if (!mounted) return;
      setState(() => _realtimePanel = const RealtimePanelData.empty());
    } finally {
      if (mounted) {
        setState(() => _isRealtimeLoading = false);
      }
    }
  }

  void _checkAutoBoarding() {
    final matched = _getBestMatchedBus();
    if (matched == null) return;

    // 만약 버스가 도착했거나(remainMinutes <= 0 혹은 stationsLeft <= 0) 도착 예정 상태라면 탑승으로 간주하고 자동 전환
    if (matched.remainMinutes <= 0 || matched.stationsLeft <= 0 || matched.isArrivingSoon) {
      debugPrint('🚩 [BoardingConfirmScreen] Target vehicle is arriving/arrived. Auto transitioning to next step.');
      if (RouteManager.instance.isActive) {
        RouteManager.instance.setMatchedVehicle(
          vehId: matched.vehId,
          plateNo: matched.plateNo,
        );
        RouteManager.instance.nextStep();
      }
    }
  }

  Widget _buildRealtimeInline() {
    final realtime = _realtimePanel;
    if (_routeSegment == null) {
      return const SizedBox.shrink();
    }
    if (_isRealtimeLoading) {
      return Text(
        '\uC2E4\uC2DC\uAC04 \uB3C4\uCC29 \uC815\uBCF4\uB97C \uBD88\uB7EC\uC624\uB294 \uC911...',
        style: AppTextStyles.muted13,
      );
    }
    if (realtime == null ||
        (realtime.headline.isEmpty && realtime.message == null)) {
      return Text(
        '\uC2E4\uC2DC\uAC04 \uC815\uBCF4\uAC00 \uC544\uC9C1 \uC5C6\uC2B5\uB2C8\uB2E4.',
        style: AppTextStyles.muted13,
      );
    }

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF0F0),
            border: Border.all(color: const Color(0xFFFFCDCD)),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            '\uC2E4\uC2DC\uAC04',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Color(0xFFD64545),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(child: _buildRealtimeHeadlineText(realtime)),
      ],
    );
  }

  Widget _buildRealtimeHeadlineText(RealtimePanelData realtime) {
    if (realtime.minutes != null || realtime.stops != null) {
      return RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: AppTextStyles.body13Bold.copyWith(color: Colors.black87),
          children: [
            if (realtime.minutes != null)
              TextSpan(
                text: '${realtime.minutes}\uBD84 ',
                style: const TextStyle(color: Color(0xFFD64545)),
              ),
            if (realtime.stops != null)
              TextSpan(
                text: '${realtime.stops}\uC815\uAC70\uC7A5 \uC804',
                style: const TextStyle(
                  color: Color(0xFF99A1AD),
                  fontWeight: FontWeight.normal,
                ),
              ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(text: ' · ${realtime.extraInfo}'),
          ],
        ),
      );
    }

    if (realtime.message != null && realtime.message!.isNotEmpty) {
      return Text(
        realtime.message!,
        style: AppTextStyles.body13Bold.copyWith(
          color: const Color(0xFFD64545),
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Text(
      realtime.headline,
      style: AppTextStyles.body13Bold.copyWith(color: const Color(0xFFD64545)),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final routeManager = RouteManager.instance;

    return PopScope(
      canPop: !routeManager.isActive,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (routeManager.isActive) {
          await routeManager.previousStep();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF1A1A1A),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(
              children: [
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    onPressed: () {
                      if (routeManager.isActive) {
                        routeManager.previousStep();
                      } else {
                        Navigator.pop(context);
                      }
                    },
                    icon: const CircleAvatar(
                      backgroundColor: Colors.white24,
                      child: Icon(Icons.arrow_back, color: Colors.white),
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(_icon, color: AppColors.primary, size: 54),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        _buildVehicleTitle(),
                        style: AppTextStyles.title20Bold,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      // 탑승 예정 버스 상세 정보 (추가)
                      if (widget.transportType == TransportType.bus)
                        _buildMatchedBusInfo(),
                      const SizedBox(height: 10),
                      // ── 안내 문구 ──
                      Text(
                        "'$_displayTitle' 탑승을 준비하세요.\n안전 거리를 유지하세요.",
                        style: AppTextStyles.muted13,
                        textAlign: TextAlign.center,
                      ),
                      // ── 실시간 정보 인라인 표시 (있을 때만) ──
                      if (_routeSegment != null) ...[
                        const SizedBox(height: 16),
                        _buildRealtimeInline(),
                      ],
                      const SizedBox(height: 20),
                      // 추가: 출입구 확인 문구
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.orange.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline,
                              color: Colors.orange,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                "현재 '$_displayTitle' 입구 근처에 계신가요?",
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Colors.black87,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _showWrongPlaceDialog(context),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                side: const BorderSide(
                                  color: Color(0x22000000),
                                  width: 2,
                                ),
                              ),
                              child: const Text(
                                '잘못된 위치',
                                style: TextStyle(
                                  color: Colors.black54,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () => _confirmBoarding(context),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: const Text(
                                '탑승 확인',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showWrongPlaceDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('위치 재확인'),
        content: const Text('현재 위치가 안내된 경로와 다른가요?\n새로운 경로를 계산합니다.'),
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
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('경로 재탐색', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _confirmBoarding(BuildContext context) {
    debugPrint('🚩 [BoardingConfirmScreen] Confirm boarding button clicked (Fallback).');
    if (RouteManager.instance.isActive) {
      final matched = _getBestMatchedBus();
      if (matched != null) {
        debugPrint('🏁 [BoardingConfirmScreen] Match Found: ${matched.plateNo} (${matched.vehId})');
        RouteManager.instance.setMatchedVehicle(
          vehId: matched.vehId,
          plateNo: matched.plateNo,
        );
      }
      RouteManager.instance.nextStep();
    }
  }

  /// 탑승 수단 + 번호를 합쳐서 표시.
  /// 버스: "버스 탑승\n241" / 지하철: "지하철 탑승\n2호선" / 미제공: "버스 탑승"
  String _buildVehicleTitle() {
    final laneName = _routeSegment?.laneName?.trim();
    final hasLane = laneName != null && laneName.isNotEmpty;
    return hasLane ? '$_vehicleLabel 탑승\n$laneName' : '$_vehicleLabel 탑승';
  }

  Widget _buildMatchedBusInfo() {
    final snapshot = _getBestMatchedBus();
    if (snapshot == null) return const SizedBox.shrink();

    // 사용자 요청: plateNo의 마지막 4자리를 '차대번호'로 명명하여 표시
    String chassId = '정보 없음';
    if (snapshot.plateNo != null && snapshot.plateNo!.isNotEmpty) {
      final p = snapshot.plateNo!;
      chassId = p.length >= 4 ? p.substring(p.length - 4) : p;
    }
    
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            '차대번호: $chassId',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.blue,
            ),
          ),
        ],
      ),
    );
  }

  /// 사용자 요청에 따른 매칭 로직 (개선: 가장 가까운 버스 우선)
  BusArrivalSnapshot? _getBestMatchedBus() {
    final panel = _realtimePanel;
    if (panel == null || panel.snapshots.isEmpty) return null;

    final busId = _routeSegment?.busId;
    final targetLane = _routeSegment?.laneName?.trim() ?? '';
    debugPrint('🚩 [Boarding-Confirm] Target Route: $targetLane, BusID: $busId');
    
    // 노선명이 일치하는 스냅샷들만 필터링
    final candidates = panel.snapshots.where((s) => s.routeNo.contains(targetLane)).toList();
    if (candidates.isEmpty) return panel.snapshots.first;

    // [Optimization] 도착 시간이 가장 짧거나 정거장이 가장 적게 남은 차량을 우선 매칭합니다. (사용자가 탈 확률이 가장 높음)
    candidates.sort((a, b) {
      final aTime = a.remainMinutes;
      final bTime = b.remainMinutes;
      if (aTime != bTime) return aTime.compareTo(bTime);
      
      final aStops = a.stationsLeft;
      final bStops = b.stationsLeft;
      return aStops.compareTo(bStops);
    });

    return candidates.first;
  }
}
