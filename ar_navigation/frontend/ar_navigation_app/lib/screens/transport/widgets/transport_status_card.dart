import 'package:flutter/material.dart';
import '../../../css_style.dart';
import '../../ar/models/transport_type.dart';
import '../../search/models/route_ui_models.dart';

/// 실시간 이동 상태를 표시하는 카드 위젯.
class TransportStatusCard extends StatelessWidget {
  final TransportType transportType;
  final String vehicleName;
  final String currentStation;
  final String nextStation;
  final String? finalStation;
  final double progress;
  final String? statusMessage;
  final String? vehicleId;
  final List<BusArrivalSnapshot>? followingSnapshots;
  final BusLocationSnapshot? busLocationInfo;
  final SubwayLocationSnapshot? subwayLocationInfo;

  const TransportStatusCard({
    super.key,
    required this.transportType,
    required this.vehicleName,
    required this.currentStation,
    required this.nextStation,
    this.finalStation,
    this.progress = 0.0,
    this.statusMessage,
    this.vehicleId,
    this.followingSnapshots,
    this.busLocationInfo,
    this.subwayLocationInfo,
  });

  IconData get _icon => switch (transportType) {
    TransportType.bus => Icons.directions_bus_filled_rounded,
    TransportType.subway => Icons.train_rounded,
    TransportType.walk => Icons.directions_walk_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: AppDecorations.cardElevated(radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 헤더: 수단 + 이름 + 정보 칩 ──
          Row(
            children: [
              Container(
                width: 44, height: 44,
                decoration: BoxDecoration(
                  gradient: transportType == TransportType.subway ? AppGradients.violet : AppGradients.primary,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: (transportType == TransportType.subway ? AppColors.violet : AppColors.primary).withValues(alpha: 0.25),
                      blurRadius: 10, offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(_icon, size: 22, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(vehicleName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                    if (vehicleId != null && vehicleId!.isNotEmpty)
                      Text(
                        vehicleId!,
                        style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500),
                      ),
                  ],
                ),
              ),
              // 버스 정보 칩
              if (busLocationInfo != null) ...[
                if (busLocationInfo!.congestion != null)
                  _MiniChip(label: busLocationInfo!.congestion!, color: _congestionColor(busLocationInfo!.congestion!)),
                if (busLocationInfo!.lowBusYn == 'Y')
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: _MiniChip(label: '저상', color: AppColors.teal),
                  ),
              ],
              if (subwayLocationInfo != null && subwayLocationInfo!.trainNo.isNotEmpty)
                _MiniChip(label: '${subwayLocationInfo!.trainNo}호', color: AppColors.muted),
            ],
          ),
          const SizedBox(height: 16),

          // ── 세로 타임라인: 현재 → 다음 → 목적지 ──
          _StationRow(label: '현재', name: currentStation, isActive: true),
          _TimelineLine(),
          _StationRow(label: '다음', name: nextStation, isActive: false),
          if (finalStation != null && finalStation != nextStation) ...[
            _TimelineLine(),
            _StationRow(label: '도착', name: finalStation!, isActive: false, isFinal: true),
          ],
          const SizedBox(height: 14),

          // ── 프로그레스 바 ──
          _ProgressBar(progress: progress, icon: _icon),

          // ── 상태 메시지 ──
          if (statusMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.primarySurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.primary)),
                  const SizedBox(width: 8),
                  Text(statusMessage!, style: const TextStyle(color: AppColors.primary, fontSize: 14, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],

          // ── 다음 버스 정보 (접근 중일 때) ──
          if (followingSnapshots != null && followingSnapshots!.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...followingSnapshots!.take(2).map((s) => Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 13, color: AppColors.primary.withValues(alpha: 0.6)),
                  const SizedBox(width: 6),
                  Text(
                    '${s.plateNo != null ? "${s.plateNo} · " : ""}${s.remainMinutes > 0 ? "${s.remainMinutes}분" : "곧 도착"}',
                    style: TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w600),
                  ),
                  if (s.congestion != null) ...[
                    const SizedBox(width: 4),
                    _MiniChip(label: s.congestion!, color: _congestionColor(s.congestion!)),
                  ],
                ],
              ),
            )),
          ],
        ],
      ),
    );
  }
}

// ── 세로 타임라인 역 행 ──
class _StationRow extends StatelessWidget {
  const _StationRow({required this.label, required this.name, required this.isActive, this.isFinal = false});
  final String label;
  final String name;
  final bool isActive;
  final bool isFinal;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // 점
        Container(
          width: 10, height: 10,
          decoration: BoxDecoration(
            color: isActive ? AppColors.primary : (isFinal ? AppColors.success : AppColors.mutedLight),
            shape: BoxShape.circle,
            border: isActive ? Border.all(color: AppColors.primaryLight.withValues(alpha: 0.4), width: 2) : null,
          ),
        ),
        const SizedBox(width: 12),
        // 라벨 배지
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: isActive ? AppColors.primary.withValues(alpha: 0.1) : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isActive ? AppColors.primary : AppColors.muted),
          ),
        ),
        const SizedBox(width: 8),
        // 역이름
        Expanded(
          child: Text(
            name,
            style: TextStyle(
              fontSize: isActive ? 17 : 15,
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              color: isActive ? AppColors.primary : (isFinal ? const Color(0xFF0F1629) : AppColors.muted),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

// ── 타임라인 연결선 ──
class _TimelineLine extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Container(width: 2, height: 16, color: AppColors.divider),
    );
  }
}

// ── 미니 칩 ──
class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

// ── 혼잡도 색상 ──
Color _congestionColor(String congestion) {
  switch (congestion) {
    case '여유': return AppColors.success;
    case '보통': return AppColors.amber;
    case '혼잡': case '매우혼잡': return AppColors.danger;
    default: return AppColors.muted;
  }
}

// ── 프로그레스 바 ──
class _ProgressBar extends StatelessWidget {
  final double progress;
  final IconData icon;

  const _ProgressBar({required this.progress, required this.icon});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 20,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final barWidth = constraints.maxWidth;
          final clampedProgress = progress.clamp(0.0, 1.0);
          final iconLeft = (barWidth * clampedProgress - 10).clamp(0.0, barWidth - 20);

          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              // 배경
              Container(
                height: 6,
                decoration: BoxDecoration(
                  color: AppColors.divider,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              // 채워진 부분
              FractionallySizedBox(
                widthFactor: clampedProgress,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    gradient: AppGradients.primary,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              // 아이콘
              Positioned(
                left: iconLeft,
                child: Container(
                  width: 20, height: 20,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 4)],
                  ),
                  child: Icon(icon, size: 10, color: Colors.white),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
