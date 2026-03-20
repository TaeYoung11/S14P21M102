import 'package:flutter/material.dart';
import '../../../css_style.dart';
import '../../ar/models/transport_type.dart';

/// 실시간 이동 상태를 표시하는 카드 위젯.
///
/// - 현재 역/정류장 및 다음 역/정류장 표시
/// - 진행도 표시줄 (아이콘 포함)
/// - 이동 수단 배지
class TransportStatusCard extends StatelessWidget {
  final TransportType transportType;
  final String vehicleName;
  final String currentStation;
  final String nextStation;
  final double progress; // 0.0 ~ 1.0
  final String? statusMessage;
  final String? vehicleId;

  const TransportStatusCard({
    super.key,
    required this.transportType,
    required this.vehicleName,
    required this.currentStation,
    required this.nextStation,
    this.progress = 0.0,
    this.statusMessage,
    this.vehicleId,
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
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        children: [
          // ── 수단 배지 ──
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_icon, size: 14, color: AppColors.primary),
                    const SizedBox(width: 6),
                    Text(
                      vehicleName,
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (vehicleId != null && vehicleId!.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 1,
                        height: 10,
                        color: AppColors.primary.withValues(alpha: 0.3),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'ID: $vehicleId',
                        style: TextStyle(
                          color: AppColors.primary.withValues(alpha: 0.8),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ── 현재 → 다음 역 ──
          Row(
            children: [
              Expanded(
                child: _StationInfo(
                  label: '현재',
                  name: currentStation,
                  isNext: false,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.primary.withValues(alpha: 0.6),
                  size: 24,
                ),
              ),
              Expanded(
                child: _StationInfo(
                  label: '다음',
                  name: nextStation,
                  isNext: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),

          // ── 프로그레스 바 (아이콘 포함) ──
          _ProgressBar(
            progress: progress,
            icon: _icon,
          ),

          if (statusMessage != null) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  statusMessage!,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StationInfo extends StatelessWidget {
  final String label;
  final String name;
  final bool isNext;

  const _StationInfo({
    required this.label,
    required this.name,
    required this.isNext,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: isNext ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: isNext ? AppColors.muted : AppColors.primary,
            fontWeight: isNext ? FontWeight.normal : FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          name,
          style: TextStyle(
            fontSize: isNext ? 20 : 22,
            fontWeight: FontWeight.w800,
            color: isNext ? Colors.black87 : AppColors.primary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: isNext ? TextAlign.end : TextAlign.start,
        ),
      ],
    );
  }
}

class _ProgressBar extends StatelessWidget {
  final double progress;
  final IconData icon;

  const _ProgressBar({
    required this.progress,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        // 아이콘 크기(18) + 패딩(4*2) = 26
        final iconPos = (totalWidth - 26) * progress.clamp(0.0, 1.0);

        return Stack(
          alignment: Alignment.centerLeft,
          clipBehavior: Clip.none,
          children: [
            // 배경
            Container(
              height: 6,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.grey[200],
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            // 진행 영역
            FractionallySizedBox(
              widthFactor: progress.clamp(0.0, 1.0),
              child: Container(
                height: 6,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primary, AppColors.seed],
                  ),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            // 이동 수단 아이콘
            Positioned(
              left: iconPos,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    )
                  ],
                ),
                child: Icon(icon, color: AppColors.primary, size: 18),
              ),
            ),
          ],
        );
      },
    );
  }
}
