import 'package:flutter/material.dart';
import '../../../css_style.dart';
import '../models/route_ui_models.dart';
import '../utils/route_colors.dart';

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
          border: Border.all(color: const Color(0xFFE8EAF0)),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: Colors.grey.shade400),
            const SizedBox(width: 8),
            Text(
              '노선 정보 없음',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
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
        border: Border.all(color: const Color(0xFFE8EAF0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: segmentColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            routeNo,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 3),
                          const Icon(Icons.chevron_right, size: 14, color: Colors.white),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        statusText,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1A1A2E),
                        ),
                      ),
                    ),
                    if (congestion.isNotEmpty) _buildCongestionBadge(congestion),
                  ],
                ),
              );
            }),
            const Divider(height: 1, color: Color(0xFFF0F2F5)),
            const SizedBox(height: 10),
            InkWell(
              onTap: segmentIndex >= 0 ? () => onToggleExpand?.call(segmentIndex) : null,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    isExpanded ? '닫기' : label,
                    style: const TextStyle(
                      color: Color(0xFF4A90D9),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_right,
                    size: 16,
                    color: const Color(0xFF4A90D9),
                  ),
                ],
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
        ? const Color(0xFFE6F4EA)
        : (isMid ? const Color(0xFFE8F0FE) : (isHigh ? const Color(0xFFFCE8E6) : const Color(0xFFF0F2F5)));
    final textColor = isLow
        ? const Color(0xFF1E8E3E)
        : (isMid ? const Color(0xFF1A73E8) : (isHigh ? const Color(0xFFD93025) : const Color(0xFF6B7280)));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        congestion,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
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
          style: AppTextStyles.body15Bold.copyWith(color: Colors.black87),
          children: [
            if (realtime.minutes != null)
              TextSpan(
                text: '${realtime.minutes}분',
                style: const TextStyle(color: Color(0xFFD64545)),
              ),
            if (realtime.minutes != null && realtime.stops != null)
              const TextSpan(text: ' '),
            if (realtime.stops != null)
              TextSpan(
                text: '${realtime.stops}정거장',
                style: const TextStyle(color: Color(0xFF99A1AD), fontWeight: FontWeight.normal),
              ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(
                text: ' · ${realtime.extraInfo}',
                style: const TextStyle(color: Colors.black87),
              ),
          ],
        ),
      );
    }

    if (realtime.message != null && realtime.message!.isNotEmpty) {
      return RichText(
        text: TextSpan(
          style: AppTextStyles.body15Bold.copyWith(color: Colors.black87),
          children: [
            TextSpan(
              text: realtime.message!,
              style: const TextStyle(color: Color(0xFFD64545)),
            ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(
                text: ' · ${realtime.extraInfo}',
                style: const TextStyle(color: Colors.black87),
              ),
          ],
        ),
      );
    }

    return Text(
      realtime.headline,
      style: AppTextStyles.body15Bold.copyWith(
        color: const Color(0xFFD64545),
      ),
    );
  }
}
