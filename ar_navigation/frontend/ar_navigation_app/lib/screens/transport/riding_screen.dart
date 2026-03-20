import 'dart:async';

import 'package:flutter/material.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../../utils/vibration_util.dart';
import '../ar/models/route_step.dart';
import '../ar/models/step_type.dart';
import '../search/models/route_api_models.dart';
import '../search/models/route_ui_models.dart';
import '../search/services/route_realtime_loader.dart';
import '../ar/models/transport_type.dart';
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

class _RidingScreenState extends State<RidingScreen> {
  late final Timer _tipTimer;
  int _tipIndex = 0;

  final RouteRealtimeLoader _realtimeLoader = RouteRealtimeLoader();
  RouteStep? _routeStep;
  RouteSegmentDetail? _routeSegment;
  Timer? _realtimeTimer;
  bool _isRealtimeLoading = false;
  RealtimePanelData? _realtimePanel;
  bool _approachingNotified = false;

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
    _routeStep = widget.routeStep;
    _routeSegment = _routeStep?.segment;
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
    _tipTimer.cancel();
    _realtimeTimer?.cancel();
    super.dispose();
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

    setState(() => _isRealtimeLoading = true);
    try {
      // 1. 기본 실시간 데이터 로드 (가장 빠른 버스 기준 정보 포함)
      var data = await _realtimeLoader.load(segment, isRiding: true);
      if (!mounted) return;

      final rm = RouteManager.instance;
      // 2. 사용자 요청: 탑승한 특정 버스(vehId 또는 plateNo 뒷자리 등)로 필터링 시도
      if (rm.matchedVehId != null || rm.matchedPlateNo != null) {
        // 찾고자 하는 차량 번호의 뒷 4자리 추출
        final targetPlateSuffix = (rm.matchedPlateNo != null && rm.matchedPlateNo!.length >= 4)
            ? rm.matchedPlateNo!.substring(rm.matchedPlateNo!.length - 4)
            : rm.matchedPlateNo;

        final matches = data.snapshots.where((s) {
          // 1. vehId 직접 비교
          if (rm.matchedVehId != null && s.vehId == rm.matchedVehId) return true;
          // 2. plateNo 뒷자리 4자리 정밀 비교
          if (targetPlateSuffix != null && s.plateNo != null && s.plateNo!.length >= 4) {
             final sP = s.plateNo!;
             final sPSuffix = sP.substring(sP.length - 4);
             if (sPSuffix == targetPlateSuffix) return true;
          }
          return false;
        }).toList();

        if (matches.isNotEmpty) {
          final best = matches.first;
          // 일치하는 차량이 있으면 해당 차량 정보로 덮어쓰기
          data = RealtimePanelData(
            headline: best.routeNo,
            details: data.details,
            expandLabel: data.expandLabel,
            minutes: best.remainMinutes,
            stops: best.stationsLeft,
            message: best.isArrivingSoon ? '곧 도착' : (best.remainMinutes <= 0 && best.stationsLeft <= 0 ? '곧 도착' : null),
            extraInfo: [best.congestion, best.plateNo].whereType<String>().where((e) => e.isNotEmpty).join(' · '),
            snapshots: matches,
          );
        } else {
          // 일치하는 특정 차량 데이터가 없을 경우:
          // 이미 'data' 변수에 로드된 '가장 빨리 오는 버스' 정보를 그대로 사용하여 안내 중단 방지
          debugPrint('[RidingScreen] 매칭 실패 - 타겟번호: $targetPlateSuffix, 현재목록: ${data.snapshots.map((s) => s.plateNo).toList()}');
        }
      }

      setState(() {
        _realtimePanel = data;

        // 하차 알림 및 화면 전환 로직
        final leftStops = data.stops ?? 999;
        if (leftStops == 1) {
          if (!_approachingNotified) {
            VibrationUtil.notifyApproaching();
            _approachingNotified = true;
          }
        } else if (leftStops == 0 || (data.message?.contains('곧 도착') ?? false)) {
          if (rm.isActive && rm.currentStep?.stepType == StepType.riding) {
            rm.nextStep();
          }
        } else {
          _approachingNotified = false;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _realtimePanel = const RealtimePanelData.empty());
    } finally {
      if (mounted) setState(() => _isRealtimeLoading = false);
    }
  }

  // ─── Realtime 위젯 ─────────────────────────────────────────────────────────

  Widget _buildRealtimeBadge() {
    final realtime = _realtimePanel;
    if (_routeSegment == null) return const SizedBox.shrink();

    if (_isRealtimeLoading) {
      return const _RealtimeShimmer();
    }

    if (realtime == null ||
        (realtime.headline.isEmpty && realtime.message == null)) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF5F5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFFDDDD)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFD64545),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              '실시간',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: _buildRealtimeText(realtime)),
        ],
      ),
    );
  }

  Widget _buildRealtimeText(RealtimePanelData realtime) {
    if (realtime.minutes != null || realtime.stops != null) {
      return RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: AppTextStyles.body13Bold.copyWith(color: Colors.black87),
          children: [
            if (realtime.minutes != null)
              TextSpan(
                text: '${realtime.minutes}분 ',
                style: const TextStyle(color: Color(0xFFD64545)),
              ),
            if (realtime.stops != null)
              TextSpan(
                text: '${realtime.stops}정거장 전',
                style: const TextStyle(
                  color: Color(0xFF99A1AD),
                  fontWeight: FontWeight.normal,
                ),
              ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty) ...() {
              final info = realtime.extraInfo!;
              if (info.contains('(') && info.contains(')')) {
                final parts = info.split('(');
                final plate = parts[0];
                final congestion = parts[1].replaceAll(')', '');
                
                final isLow = congestion.contains('여유');
                final isMid = congestion.contains('보통');
                final isHigh = congestion.contains('혼잡');
                final tColor = isLow 
                    ? const Color(0xFF1E8E3E) 
                    : (isMid ? const Color(0xFF1A73E8) : (isHigh ? const Color(0xFFD93025) : const Color(0xFF6B7280)));
                
                return [
                  TextSpan(text: ' · $plate'),
                  TextSpan(
                    text: ' ($congestion)', 
                    style: TextStyle(color: tColor, fontWeight: FontWeight.bold),
                  ),
                ];
              }
              return [TextSpan(text: ' · $info')];
            }(),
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
                ),
                icon: const Icon(
                  Icons.format_list_bulleted_rounded,
                  size: 16,
                ),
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
                    ),
                    icon: const Icon(Icons.format_list_bulleted_rounded, size: 18),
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

                // ── 실시간 정보 ──
                _buildRealtimeBadge(),
                if (_realtimePanel != null &&
                    (_realtimePanel!.minutes != null ||
                        _realtimePanel!.stops != null ||
                        _realtimePanel!.message != null))
                  const SizedBox(height: 14),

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
                    side: const BorderSide(
                      color: Colors.redAccent,
                      width: 1.2,
                    ),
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

    // 실시간 stops으로 중간 역 계산
    final stations = seg?.stations ?? [];
    final remainingStops = _realtimePanel?.stops;
    String? currentStation;
    String? nextStation;

    if (stations.isNotEmpty && remainingStops != null) {
      final currentIdx = (stations.length - 1 - remainingStops)
          .clamp(0, stations.length - 1)
          .toInt();
      final nextIdx = currentIdx + 1;
      currentStation = stations[currentIdx].name;
      nextStation = nextIdx < stations.length
          ? stations[nextIdx].name
          : nextName;
    }

    final progress = (stations.isNotEmpty && remainingStops != null && stations.length > 1)
        ? ((stations.length - remainingStops - 1) / (stations.length - 1)).toDouble().clamp(0.0, 1.0)
        : 0.0;

    return Row(
      children: [
        // 왼쪽 화살표 (이전 단계)
        _NavigationArrow(
          direction: AxisDirection.left,
          onTap: () => RouteManager.instance.previousStep(),
          enabled: RouteManager.instance.currentIndex > 0,
        ),
        const SizedBox(width: 8),

        Expanded(
          child: TransportStatusCard(
            transportType: widget.transportType,
            vehicleName: _vehicleName,
            vehicleId: (widget.transportType == TransportType.bus)
                ? RouteManager.instance.matchedVehId
                : (widget.transportType == TransportType.subway
                    ? RouteManager.instance.matchedVehId // trainNo 저장되어 있을 수 있음
                    : null),
            currentStation: currentStation ?? currentName,
            nextStation: nextStation ?? nextName ?? '도착',
            progress: progress,
            statusMessage: _realtimePanel?.message ?? 
                (remainingStops != null ? "$remainingStops정거장 남음" : null),
          ),
        ),

        const SizedBox(width: 8),
        // 오른쪽 화살표 (다음 단계)
        _NavigationArrow(
          direction: AxisDirection.right,
          onTap: () => RouteManager.instance.nextStep(),
          enabled: RouteManager.instance.currentIndex < RouteManager.instance.steps.length - 1,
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

class _NavigationArrow extends StatelessWidget {
  final AxisDirection direction;
  final VoidCallback onTap;
  final bool enabled;

  const _NavigationArrow({
    required this.direction,
    required this.onTap,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final isLeft = direction == AxisDirection.left;
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: enabled
              ? AppColors.primary.withValues(alpha: 0.1)
              : Colors.grey.withValues(alpha: 0.05),
          shape: BoxShape.circle,
        ),
        child: Icon(
          isLeft ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
          color: enabled ? AppColors.primary : Colors.grey.shade400,
          size: 28,
        ),
      ),
    );
  }
}

/// 로딩 중 shimmer 효과 위젯
class _RealtimeShimmer extends StatefulWidget {
  const _RealtimeShimmer();

  @override
  State<_RealtimeShimmer> createState() => _RealtimeShimmerState();
}

class _RealtimeShimmerState extends State<_RealtimeShimmer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.4, end: 0.9).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, child) => Container(
        height: 36,
        decoration: BoxDecoration(
          color: Colors.grey.withValues(alpha: _anim.value * 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const SizedBox(width: 14),
            Container(
              width: 44,
              height: 16,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: _anim.value * 0.3),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 120,
              height: 14,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: _anim.value * 0.2),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
