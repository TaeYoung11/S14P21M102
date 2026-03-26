import 'package:flutter/material.dart';
import '../../../css_style.dart';
import '../../ar/models/transport_type.dart';
import '../../search/models/route_ui_models.dart';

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
  final String? finalStation;
  final double progress; // 0.0 ~ 1.0
  final String? statusMessage;
  final String? vehicleId;
  final List<BusArrivalSnapshot>? followingSnapshots;
  /// 탑승 후 버스 위치 API에서 가져온 실시간 정보 (혼잡도, 저상버스 등)
  final BusLocationSnapshot? busLocationInfo;
  /// 탑승 후 지하철 위치 API에서 가져온 실시간 정보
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
                        '${transportType == TransportType.bus ? "차량" : "ID"}: $vehicleId',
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

          // ── 현재 → 다음 → 목적지 (3단계 레이아웃) ──
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 10,
                child: _StationInfo(
                  label: '현재',
                  name: currentStation,
                  isHighlight: true,
                ),
              ),
              const Expanded(
                flex: 3,
                child: Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Icon(Icons.chevron_right_rounded, color: Colors.black12, size: 20),
                ),
              ),
              Expanded(
                flex: 10,
                child: _StationInfo(
                  label: '다음',
                  name: nextStation,
                  isHighlight: false,
                ),
              ),
              if (finalStation != null) ...[
                const Expanded(
                  flex: 3,
                  child: Padding(
                    padding: EdgeInsets.only(top: 24),
                    child: Icon(Icons.chevron_right_rounded, color: Colors.black12, size: 20),
                  ),
                ),
                Expanded(
                  flex: 10,
                  child: _StationInfo(
                    label: '목적지',
                    name: finalStation!,
                    isHighlight: false,
                    isFinal: true,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 30),

          // ── 프로그레스 바 (아이콘 포함) ──
          _ProgressBar(
            progress: progress,
            icon: _icon,
          ),

          if (statusMessage != null ||
              (followingSnapshots != null && followingSnapshots!.isNotEmpty))
            const SizedBox(height: 18),

          if (statusMessage != null) ...[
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

          // ── 탑승 후 버스 위치 정보 (혼잡도 · 저상버스 · 차량번호) ──
          if (busLocationInfo != null) ...[
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                if (busLocationInfo!.congestion != null)
                  _infoChip(
                    icon: Icons.people_alt_rounded,
                    label: busLocationInfo!.congestion!,
                    color: _congestionColor(busLocationInfo!.congestion!),
                  ),
                if (busLocationInfo!.lowBusYn == 'Y')
                  _infoChip(
                    icon: Icons.accessible_rounded,
                    label: '저상버스',
                    color: Colors.teal,
                  ),
                if (busLocationInfo!.busPlateNo.isNotEmpty)
                  _infoChip(
                    icon: Icons.directions_bus_rounded,
                    label: busLocationInfo!.busPlateNo,
                    color: Colors.blueGrey,
                  ),
              ],
            ),
          ] else if (subwayLocationInfo != null) ...[
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                if (subwayLocationInfo!.trainNo.isNotEmpty)
                  _infoChip(
                    icon: Icons.train_rounded,
                    label: '열차 ${subwayLocationInfo!.trainNo}',
                    color: Colors.blueGrey,
                  ),
              ],
            ),
          ],

          if (followingSnapshots != null &&
              followingSnapshots!.isNotEmpty) ...[
            if (statusMessage != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(
                  color: Colors.grey.withValues(alpha: 0.1),
                  height: 1,
                  indent: 40,
                  endIndent: 40,
                ),
              ),
            ...followingSnapshots!.take(3).map((s) => Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.history_rounded,
                          size: 14, color: Colors.blue.withValues(alpha: 0.7)),
                      const SizedBox(width: 6),
                      Text(
                        '${s.plateNo != null ? "${s.plateNo} · " : ""}${s.remainMinutes > 0 ? "${s.remainMinutes}분" : "곧 도착"}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.blue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (s.congestion != null) ...[
                        const SizedBox(width: 4),
                        Text(
                          '(${s.congestion})',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.blue.withValues(alpha: 0.6),
                          ),
                        ),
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

Widget _infoChip({
  required IconData icon,
  required String label,
  required Color color,
}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.2)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    ),
  );
}

Color _congestionColor(String congestion) {
  switch (congestion) {
    case '여유':
      return Colors.green;
    case '보통':
      return Colors.orange;
    case '혼잡':
    case '매우혼잡':
      return Colors.red;
    default:
      return Colors.grey;
  }
}

class _StationInfo extends StatelessWidget {
  final String label;
  final String name;
  final bool isHighlight;
  final bool isFinal;

  const _StationInfo({
    required this.label,
    required this.name,
    this.isHighlight = false,
    this.isFinal = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: isHighlight
                ? AppColors.primary.withValues(alpha: 0.1)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isHighlight ? AppColors.primary : AppColors.muted,
              fontWeight: isHighlight ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          name,
          style: TextStyle(
            fontSize: isHighlight ? 16 : 14,
            fontWeight: isHighlight || isFinal ? FontWeight.w800 : FontWeight.w600,
            color: isHighlight
                ? AppColors.primary
                : (isFinal ? Colors.black87 : Colors.black45),
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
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
