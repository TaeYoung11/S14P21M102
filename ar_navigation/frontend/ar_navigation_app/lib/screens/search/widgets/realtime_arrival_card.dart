import 'package:flutter/material.dart';
import '../../../css_style.dart';
import '../models/route_ui_models.dart';

/// 실시간 도착 정보를 표시하는 확장형 카드 위젯.
class RealtimeArrivalCard extends StatelessWidget {
  final RealtimePanelData realtime;
  final Color segmentColor;
  final int trafficType;
  final int segmentIndex;
  final bool isExpanded;
  final ValueChanged<int>? onToggleExpand;

  const RealtimeArrivalCard({
    super.key,
    required this.realtime,
    required this.segmentColor,
    this.trafficType = 2,
    this.segmentIndex = -1,
    this.isExpanded = false,
    this.onToggleExpand,
  });

  @override
  Widget build(BuildContext context) {
    final isBus = trafficType == 2;
    final isEmptyBus = isBus && realtime.details.isEmpty;
    final isEmptySubway = !isBus && realtime.headline.isEmpty && realtime.message == null;

    // 정보 없음 플레이스홀더 카드
    if (isEmptyBus || isEmptySubway) {
      return Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.divider),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: AppColors.mutedLight),
            const SizedBox(width: 8),
            Text(
              '노선 정보 없음',
              style: AppTextStyles.muted13,
            ),
          ],
        ),
      );
    }

    final hasDetails = realtime.details.isNotEmpty;
    final label = isBus ? '버스 도착 정보 더보기' : '지하철 도착 정보 더보기';

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 실시간 LIVE 헤더
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: AppColors.danger,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.danger.withValues(alpha: 0.4),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '실시간',
                  style: AppTextStyles.muted13.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (isBus && hasDetails) ...[
            // 버스 상세 목록
            ...(isExpanded ? realtime.details : realtime.details.take(2)).map((rawDetail) {
              final parts = rawDetail.split('@@');
              final routeNo = parts.isNotEmpty ? parts[0] : rawDetail;
              final statusText = parts.length > 1 ? parts[1] : '';
              final congestion = parts.length > 2 ? parts[2] : '';

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            segmentColor,
                            Color.lerp(segmentColor, Colors.black, 0.15)!,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: [
                          BoxShadow(
                            color: segmentColor.withValues(alpha: 0.3),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            routeNo,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 3),
                          const Icon(Icons.chevron_right, size: 14, color: Colors.white70),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        statusText,
                        style: AppTextStyles.body14.copyWith(
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0F1629),
                        ),
                      ),
                    ),
                    if (congestion.isNotEmpty) _buildCongestionBadge(congestion),
                  ],
                ),
              );
            }),
            Divider(height: 1, color: AppColors.divider),
            const SizedBox(height: 10),
            InkWell(
              onTap: segmentIndex >= 0 ? () => onToggleExpand?.call(segmentIndex) : null,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      isExpanded ? '닫기' : label,
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    AnimatedRotation(
                      turns: isExpanded ? 0.25 : 0.0,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeInOut,
                      child: Icon(
                        Icons.keyboard_arrow_right,
                        size: 16,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            // 지하철 또는 상세 없을 때
            _RealtimeHeadline(realtime: realtime),
            if ((realtime.extraInfo ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                realtime.extraInfo!,
                style: AppTextStyles.muted13.copyWith(fontSize: 12),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildCongestionBadge(String congestion) {
    final isLow = congestion.contains('여유');
    final isMid = congestion.contains('보통');
    final isHigh = congestion.contains('혼잡');

    final bgColor = isLow
        ? AppColors.success.withValues(alpha: 0.1)
        : (isMid ? AppColors.primary.withValues(alpha: 0.08) : (isHigh ? AppColors.danger.withValues(alpha: 0.1) : AppColors.inputBg));
    final textColor = isLow
        ? AppColors.success
        : (isMid ? AppColors.primary : (isHigh ? AppColors.danger : AppColors.muted));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        congestion,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}

class _RealtimeHeadline extends StatelessWidget {
  final RealtimePanelData realtime;

  const _RealtimeHeadline({required this.realtime});

  @override
  Widget build(BuildContext context) {
    if (realtime.minutes != null || realtime.stops != null) {
      return RichText(
        text: TextSpan(
          style: AppTextStyles.body15Bold.copyWith(color: const Color(0xFF0F1629)),
          children: [
            if (realtime.minutes != null)
              TextSpan(
                text: '${realtime.minutes}분',
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            if (realtime.minutes != null && realtime.stops != null)
              const TextSpan(text: ' '),
            if (realtime.stops != null)
              TextSpan(
                text: '${realtime.stops}정거장',
                style: TextStyle(color: AppColors.mutedLight, fontWeight: FontWeight.normal),
              ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(
                text: ' · ${realtime.extraInfo}',
                style: TextStyle(color: AppColors.muted),
              ),
          ],
        ),
      );
    }

    if (realtime.message != null && realtime.message!.isNotEmpty) {
      return RichText(
        text: TextSpan(
          style: AppTextStyles.body15Bold.copyWith(color: const Color(0xFF0F1629)),
          children: [
            TextSpan(
              text: realtime.message!,
              style: TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(
                text: ' · ${realtime.extraInfo}',
                style: TextStyle(color: AppColors.muted),
              ),
          ],
        ),
      );
    }

    return Text(
      realtime.headline,
      style: AppTextStyles.body15Bold.copyWith(
        color: AppColors.primary,
        fontWeight: FontWeight.w800,
      ),
    );
  }
}
