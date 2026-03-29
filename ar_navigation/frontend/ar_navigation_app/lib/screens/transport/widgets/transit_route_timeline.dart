import 'dart:async';

import 'package:flutter/material.dart';
import '../../../css_style.dart';
import '../../../route_flow/route_manager.dart';
import '../../ar/models/route_step.dart';
import '../../ar/models/step_type.dart';
import '../../ar/models/transport_type.dart';
import '../../search/models/route_api_models.dart';
import '../../search/models/route_ui_models.dart';

/// 탑승 중 구간의 전체 정류장/역 타임라인 위젯.
///
/// 버스/지하철 공통으로 사용하며, [RouteSegmentDetail.stations]의
/// 실제 데이터를 기반으로 현재 위치를 강조하여 표시합니다.
class TransitRouteTimeline extends StatelessWidget {
  /// 현재 탑승 구간 데이터
  final RouteSegmentDetail segment;

  /// 실시간 데이터 (정거장 수 기반 현재 위치 계산)
  final RealtimePanelData? realtimePanel;

  /// 탑승(출발) 정류장의 후속 차량 정보
  final List<BusArrivalSnapshot>? boardingSnapshots;

  final bool isOriginRelative;
  final int? currentIdx;

  const TransitRouteTimeline({
    super.key,
    required this.segment,
    this.realtimePanel,
    this.boardingSnapshots,
    this.isOriginRelative = false,
    this.currentIdx,
  });

  @override
  Widget build(BuildContext context) {
    final stations = segment.stations;
    final totalCount = stations.length;

    if (totalCount == 0) {
      return _buildEmptyState();
    }

    // 명시적 인덱스가 우선, 없으면 실시간 stops 값으로 현재 위치 추정
    final int computedIdx;
    if (currentIdx != null) {
      computedIdx = currentIdx!;
    } else {
      final remainingStops = realtimePanel?.stops;
      if (remainingStops != null) {
        if (isOriginRelative) {
          // 출발지 기준: index = 0(출발지) - 남은정거장
          computedIdx = (0 - remainingStops).toInt();
        } else {
          // 목적지 기준: index = (전체-1) - 남은정거장
          computedIdx = (totalCount - 1 - remainingStops).toInt();
        }
      } else {
        computedIdx = 0; // 실시간 데이터 없으면 첫 정류장 강조
      }
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: totalCount,
      itemBuilder: (context, i) {
        final station = stations[i];
        final isPassed = i < computedIdx;
        final isCurrent = i == computedIdx;
        final isLast = i == totalCount - 1;
        final isStart = i == 0;

        return _TimelineNode(
          name: station.name,
          isCurrent: isCurrent,
          isPassed: isPassed,
          isStart: isStart,
          isLast: isLast,
          transportType: segment.trafficType == 1
              ? TransportType.subway
              : TransportType.bus,
          snapshots: isStart ? boardingSnapshots : null,
        );
      },
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(Icons.route_outlined, color: AppColors.mutedLight, size: 40),
          const SizedBox(height: 8),
          Text(
            '경유 정거장 정보가 없습니다.',
            style: AppTextStyles.muted13,
          ),
        ],
      ),
    );
  }
}

class _TimelineNode extends StatelessWidget {
  final String name;
  final bool isCurrent;
  final bool isPassed;
  final bool isStart;
  final bool isLast;
  final TransportType transportType;
  final List<BusArrivalSnapshot>? snapshots;

  const _TimelineNode({
    required this.name,
    required this.isCurrent,
    required this.isPassed,
    required this.isStart,
    required this.isLast,
    required this.transportType,
    this.snapshots,
  });

  Color get _lineColor {
    if (isPassed || isCurrent) return AppColors.primary.withValues(alpha: 0.3);
    return AppColors.divider;
  }

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 타임라인 선 + 점 ──
          SizedBox(
            width: 44,
            child: Column(
              children: [
                // 위쪽 연결선 (첫 노드 제외)
                if (!isStart)
                  Container(width: 2, height: 12, color: _lineColor),
                // 점
                _buildDot(),
                // 아래쪽 연결선 (마지막 노드 제외)
                if (!isLast)
                  Expanded(
                    child: Container(width: 2, color: _lineColor),
                  ),
              ],
            ),
          ),

          const SizedBox(width: 10),

          // ── 역/정류장 이름 ──
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          style: TextStyle(
                            fontSize: isCurrent ? 15 : 14,
                            fontWeight: isCurrent
                                ? FontWeight.w700
                                : (isStart || isLast)
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                            color: isCurrent
                                ? AppColors.primary
                                : isPassed
                                    ? AppColors.mutedLight
                                    : const Color(0xFF1C2540),
                          ),
                        ),
                      ),
                      if (isCurrent) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.2),
                            ),
                          ),
                          child: Text(
                            '현재',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (isCurrent) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        SizedBox(
                          width: 10,
                          height: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: AppColors.primary.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '현재 위치',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.primary.withValues(alpha: 0.8),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (isStart && !isCurrent) ...[
                    const SizedBox(height: 2),
                    Text(
                      '탑승 정류장',
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ],
                  if (snapshots != null && snapshots!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    ...snapshots!.take(3).map((s) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.danger.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '실시간',
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w800,
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          if (s.plateNo != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                s.plateNo!,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            s.remainMinutes > 0 ? '${s.remainMinutes}분 후 도착' : '곧 도착',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.danger,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    )),
                  ],
                  if (isLast && !isCurrent) ...[
                    const SizedBox(height: 2),
                    Text(
                      '하차 정류장',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDot() {
    if (isCurrent) {
      return Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: AppColors.primary,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.primaryLight, width: 3),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.3),
              blurRadius: 10,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Icon(
          transportType == TransportType.subway
              ? Icons.train_rounded
              : Icons.directions_bus_rounded,
          size: 14,
          color: Colors.white,
        ),
      );
    }

    if (isPassed) {
      return Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: AppColors.mutedLight,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.check_rounded, size: 10, color: Colors.white),
      );
    }

    // Future / start / last stations
    return Container(
      width: (isStart || isLast) ? 18 : 14,
      height: (isStart || isLast) ? 18 : 14,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(
          color: (isStart || isLast) ? AppColors.inputBorder : AppColors.divider,
          width: (isStart || isLast) ? 2 : 1.5,
        ),
      ),
    );
  }
}

/// 전체 경로 바텀시트를 띄우는 유틸리티 함수.
///
/// [riding_screen], [subway_status_screen] 등에서 공통으로 사용합니다.
/// 실시간 데이터를 바텀시트에 전달하기 위한 콜백 타입
typedef TransitRouteDataProvider = ({
  RealtimePanelData? realtimePanel,
  bool isOriginRelative,
  int? currentIdx,
});

void showTransitRouteSheet(
  BuildContext context, {
  required RouteSegmentDetail segment,
  RealtimePanelData? realtimePanel,
  List<BusArrivalSnapshot>? boardingSnapshots,
  bool isOriginRelative = false,
  int? currentIdx,
  TransitRouteDataProvider Function()? liveDataProvider,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _TransitRouteSheet(
      segment: segment,
      realtimePanel: realtimePanel,
      boardingSnapshots: boardingSnapshots,
      isOriginRelative: isOriginRelative,
      currentIdx: currentIdx,
      liveDataProvider: liveDataProvider,
    ),
  );
}

class _TransitRouteSheet extends StatefulWidget {
  final RouteSegmentDetail segment;
  final RealtimePanelData? realtimePanel;
  final List<BusArrivalSnapshot>? boardingSnapshots;
  final bool isOriginRelative;
  final int? currentIdx;
  final TransitRouteDataProvider Function()? liveDataProvider;

  const _TransitRouteSheet({
    required this.segment,
    this.realtimePanel,
    this.boardingSnapshots,
    this.isOriginRelative = false,
    this.currentIdx,
    this.liveDataProvider,
  });

  @override
  State<_TransitRouteSheet> createState() => _TransitRouteSheetState();
}

class _TransitRouteSheetState extends State<_TransitRouteSheet>
    with SingleTickerProviderStateMixin {
  Timer? _refreshTimer;
  late final AnimationController _dotAnimController;
  late final Animation<double> _dotAnim;

  @override
  void initState() {
    super.initState();
    _dotAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _dotAnim = CurvedAnimation(
      parent: _dotAnimController,
      curve: Curves.easeInOut,
    );
    // liveDataProvider가 있으면 5초마다 갱신
    if (widget.liveDataProvider != null) {
      _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _dotAnimController.dispose();
    super.dispose();
  }

  RealtimePanelData? get _realtimePanel {
    final live = widget.liveDataProvider?.call();
    return live?.realtimePanel ?? widget.realtimePanel;
  }

  bool get _isOriginRelative {
    final live = widget.liveDataProvider?.call();
    return live?.isOriginRelative ?? widget.isOriginRelative;
  }

  int? get _currentIdx {
    final live = widget.liveDataProvider?.call();
    return live?.currentIdx ?? widget.currentIdx;
  }

  RouteSegmentDetail get segment => widget.segment;

  String get _headerTitle {
    final lane = segment.laneName?.trim();
    final type = segment.trafficType == 1 ? '지하철' : '버스';
    return lane != null && lane.isNotEmpty ? '$type · $lane' : '$type 전체 경로';
  }

  String get _stationCount {
    final count = segment.stations.length;
    return count > 0 ? '$count개 정류장' : '';
  }

  @override
  Widget build(BuildContext context) {
    final isSubway = segment.trafficType == 1;

    return Container(
      height: MediaQuery.of(context).size.height * 0.78,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // 그라데이션 헤더 스트립
          Container(
            height: 3,
            decoration: BoxDecoration(
              gradient: AppGradients.primary,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
            ),
          ),

          // 핸들
          const SizedBox(height: 14),
          Container(
            width: 48,
            height: 5,
            decoration: BoxDecoration(
              color: AppColors.mutedLight,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 20),

          // 헤더
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                // Route icon in gradient container
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: AppGradients.primary,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    isSubway ? Icons.train_rounded : Icons.directions_bus_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _headerTitle,
                        style: AppTextStyles.title20Bold,
                      ),
                      if (_stationCount.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          _stationCount,
                          style: AppTextStyles.muted13,
                        ),
                      ],
                    ],
                  ),
                ),
                // Close button
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.inputBg,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 요약 행
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Text(
                  '총 ${segment.stations.length}개 정류장',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '\u00b7',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.mutedLight,
                    ),
                  ),
                ),
                FadeTransition(
                  opacity: _dotAnim,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: AppColors.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '실시간 업데이트 중',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.divider),

          // 타임라인
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: TransitRouteTimeline(
                segment: segment,
                realtimePanel: _realtimePanel,
                boardingSnapshots: widget.boardingSnapshots,
                isOriginRelative: _isOriginRelative,
                currentIdx: _currentIdx,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// riding_screen/boarding_confirm_screen 등에서 사용하는
/// 여정 단계 전체 보기 카드 위젯 (좌우 화살표 포함).
class JourneyStepNavigator extends StatefulWidget {
  const JourneyStepNavigator({super.key});

  @override
  State<JourneyStepNavigator> createState() => _JourneyStepNavigatorState();
}

class _JourneyStepNavigatorState extends State<JourneyStepNavigator> {
  late final PageController _pageController;
  int _previewIndex = 0;

  @override
  void initState() {
    super.initState();
    _previewIndex = RouteManager.instance.currentIndex;
    _pageController = PageController(initialPage: _previewIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goLeft() {
    if (_previewIndex <= 0) return;
    setState(() => _previewIndex--);
    _pageController.animateToPage(
      _previewIndex,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _goRight() {
    final steps = RouteManager.instance.steps;
    if (_previewIndex >= steps.length - 1) return;
    setState(() => _previewIndex++);
    _pageController.animateToPage(
      _previewIndex,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final steps = RouteManager.instance.steps;
    final currentIdx = RouteManager.instance.currentIndex;

    if (steps.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 헤더
        Row(
          children: [
            Icon(Icons.timeline_rounded, size: 16, color: AppColors.muted),
            const SizedBox(width: 6),
            Text(
              '전체 여정',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.primarySurface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${_previewIndex + 1} / ${steps.length}',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // 카드 + 화살표
        Row(
          children: [
            // 왼쪽 화살표
            _ArrowButton(
              icon: Icons.chevron_left_rounded,
              enabled: _previewIndex > 0,
              onTap: _goLeft,
            ),
            const SizedBox(width: 6),

            // 단계 카드 (PageView)
            Expanded(
              child: SizedBox(
                height: 82,
                child: PageView.builder(
                  controller: _pageController,
                  onPageChanged: (i) => setState(() => _previewIndex = i),
                  itemCount: steps.length,
                  itemBuilder: (context, i) {
                    final step = steps[i];
                    final isActive = i == currentIdx;
                    return _StepCard(
                      step: step,
                      stepIndex: i,
                      isCurrentStep: isActive,
                    );
                  },
                ),
              ),
            ),

            const SizedBox(width: 6),

            // 오른쪽 화살표
            _ArrowButton(
              icon: Icons.chevron_right_rounded,
              enabled: _previewIndex < steps.length - 1,
              onTap: _goRight,
            ),
          ],
        ),

        // 점 인디케이터
        const SizedBox(height: 10),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(steps.length, (i) {
              final isSelected = i == _previewIndex;
              final isCurrent = i == currentIdx;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: isSelected ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: isCurrent
                      ? AppColors.primary
                      : isSelected
                          ? AppColors.primaryLight
                          : AppColors.divider,
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _ArrowButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _ArrowButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: enabled
              ? AppColors.primary
              : AppColors.inputBg,
          shape: BoxShape.circle,
          border: Border.all(
            color: enabled
                ? AppColors.primary
                : AppColors.divider,
          ),
        ),
        child: Icon(
          icon,
          size: 20,
          color: enabled ? Colors.white : AppColors.mutedLight,
        ),
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  final RouteStep step;
  final int stepIndex;
  final bool isCurrentStep;

  const _StepCard({
    required this.step,
    required this.stepIndex,
    required this.isCurrentStep,
  });

  IconData get _icon {
    if (step.stepType == StepType.destination) return Icons.flag_rounded;
    if (step.stepType == StepType.arIndoor) return Icons.stairs_rounded;
    return switch (step.type) {
      TransportType.bus => Icons.directions_bus_rounded,
      TransportType.subway => Icons.train_rounded,
      TransportType.walk => Icons.directions_walk_rounded,
    };
  }

  String get _typeLabel {
    if (step.stepType == StepType.destination) return '도착';
    if (step.stepType == StepType.boarding) return '탑승';
    if (step.stepType == StepType.riding) return '이동 중';
    if (step.stepType == StepType.alight) return '하차';
    if (step.stepType == StepType.arIndoor) return '실내';
    return switch (step.type) {
      TransportType.bus => '버스',
      TransportType.subway => '지하철',
      TransportType.walk => '도보',
    };
  }

  Color get _color {
    if (step.stepType == StepType.destination) return AppColors.success;
    return switch (step.type) {
      TransportType.bus => AppColors.danger,
      TransportType.subway => AppColors.success,
      TransportType.walk => AppColors.primary,
    };
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isCurrentStep ? AppColors.primarySurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isCurrentStep
              ? AppColors.primary.withValues(alpha: 0.4)
              : AppColors.divider,
          width: isCurrentStep ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _color.withValues(alpha: 0.1),
              shape: BoxShape.circle,
              border: Border.all(
                color: _color.withValues(alpha: 0.2),
                width: 1,
              ),
            ),
            child: Icon(_icon, size: 18, color: _color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _typeLabel,
                  style: TextStyle(
                    fontSize: 11,
                    color: _color,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  step.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isCurrentStep
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: isCurrentStep
                        ? const Color(0xFF0F1629)
                        : AppColors.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (isCurrentStep)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                gradient: AppGradients.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                '현재',
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
