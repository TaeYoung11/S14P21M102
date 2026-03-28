import 'package:flutter/material.dart';

import '../../../css_style.dart';
import '../models/transit_fare_info.dart';

Future<void> showTransitGuideSheet({
  required BuildContext context,
  TransitFareInfo? fareInfo,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) {
      return DraggableScrollableSheet(
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) {
          return Column(
            children: [
              // 드래그 핸들
              const SizedBox(height: 12),
              Container(width: 48, height: 5, decoration: BoxDecoration(color: AppColors.mutedLight, borderRadius: BorderRadius.circular(99))),
              const SizedBox(height: 16),
              // 헤더
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Container(
                      width: 40, height: 40,
                      decoration: BoxDecoration(gradient: AppGradients.primary, borderRadius: BorderRadius.circular(13)),
                      child: const Icon(Icons.directions_transit_rounded, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('대중교통 요금/환승 가이드', style: AppTextStyles.title20Bold),
                          SizedBox(height: 2),
                          Text('수도권 핵심 규칙 2026', style: AppTextStyles.muted13),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 36, height: 36,
                        decoration: BoxDecoration(color: AppColors.inputBg, borderRadius: BorderRadius.circular(11)),
                        child: const Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: AppColors.divider),
              // 스크롤 콘텐츠
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── 요금 요약 카드 ──
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          gradient: AppGradients.primary,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          children: [
                            const Text('2026 기본요금', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(child: _FareItem(icon: Icons.subway_rounded, label: '지하철', fare: fareInfo?.currentFare != null ? '${fareInfo!.currentFare}원' : '1,550원')),
                                Container(width: 1, height: 36, color: Colors.white.withValues(alpha: 0.2)),
                                Expanded(child: _FareItem(icon: Icons.directions_bus_rounded, label: '시내버스', fare: fareInfo?.totalFare != null ? '${fareInfo!.totalFare}원' : '1,500원')),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                '거리 초과 시 5km마다 100원 추가',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      // 환승 요약
                      Row(
                        children: [
                          Expanded(child: _InfoChip(icon: Icons.swap_horiz_rounded, label: '환승', value: fareInfo?.transferCount != null ? '최대 ${fareInfo!.transferCount}회' : '최대 4회', color: AppColors.primary)),
                          const SizedBox(width: 8),
                          Expanded(child: _InfoChip(icon: Icons.attach_money_rounded, label: '환승 요금', value: '0원', color: AppColors.success)),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // ── 핵심 규칙 3가지 ──
                      const Text('핵심 규칙', style: AppTextStyles.title16Bold),
                      const SizedBox(height: 10),
                      _RuleCard(
                        number: '1',
                        title: '내릴 때 반드시 카드 찍기',
                        gradient: AppGradients.primary,
                        icon: Icons.credit_card_rounded,
                        bullets: const [
                          '안 찍으면 다음 승차 시 최대 추가 요금 부과',
                          '거리비례제 노선(지하철, 경기버스 등)에서 특히 중요',
                          '환승 여부와 관계없이 항상 찍는 습관!',
                        ],
                      ),
                      _RuleCard(
                        number: '2',
                        title: '환승 시간을 지키세요',
                        gradient: AppGradients.teal,
                        icon: Icons.timer_rounded,
                        bullets: const [
                          '낮 시간: 하차 후 30분 이내 승차',
                          '밤 9시~아침 7시: 60분 이내 승차',
                          '심야 배차 간격을 고려한 혜택!',
                        ],
                      ),
                      _RuleCard(
                        number: '3',
                        title: '환승은 최대 4번까지',
                        gradient: AppGradients.violet,
                        icon: Icons.route_rounded,
                        bullets: const [
                          '총 5회 탑승까지 환승 할인 적용',
                          '5회 초과 시 새로운 기본요금 부과',
                        ],
                      ),
                      const SizedBox(height: 16),

                      // ── 주의사항 ──
                      const Text('이런 경우 환승 안 돼요', style: AppTextStyles.title16Bold),
                      const SizedBox(height: 10),
                      _WarningCard(items: const [
                        '같은 번호 버스를 다시 타는 경우 (반대 방향은 가능)',
                        '지하철에서 나갔다가 같은 역으로 재입장',
                        '현금 승차 시 (교통카드만 환승 할인 적용)',
                      ]),
                      const SizedBox(height: 16),

                      // ── 꿀팁 ──
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.primarySurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.lightbulb_rounded, size: 18, color: AppColors.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  style: TextStyle(fontSize: 13, color: AppColors.iconMuted, height: 1.5),
                                  children: [
                                    TextSpan(text: 'K-패스', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
                                    const TextSpan(text: ' 또는 '),
                                    TextSpan(text: '기후동행카드', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
                                    const TextSpan(text: '를 이용하면 월정액으로 교통비를 절약할 수 있어요!'),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

// ── 요금 아이템 ──
class _FareItem extends StatelessWidget {
  const _FareItem({required this.icon, required this.label, required this.fare});
  final IconData icon;
  final String label;
  final String fare;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, color: Colors.white, size: 20),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        Text(fare, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
      ],
    );
  }
}

// ── 정보 칩 ──
class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label, required this.value, required this.color});
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
              Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
            ],
          ),
        ],
      ),
    );
  }
}

// ── 규칙 카드 ──
class _RuleCard extends StatelessWidget {
  const _RuleCard({required this.number, required this.title, required this.gradient, required this.icon, required this.bullets});
  final String number;
  final String title;
  final LinearGradient gradient;
  final IconData icon;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
        boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28, height: 28,
                decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(9)),
                alignment: Alignment.center,
                child: Text(number, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 10),
              Icon(icon, size: 18, color: AppColors.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(title, style: AppTextStyles.body15Bold)),
            ],
          ),
          const SizedBox(height: 8),
          ...bullets.map((text) => Padding(
            padding: const EdgeInsets.only(top: 4, left: 38),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(margin: const EdgeInsets.only(top: 6), width: 5, height: 5, decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.3), shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(child: Text(text, style: AppTextStyles.muted13.copyWith(height: 1.4))),
              ],
            ),
          )),
        ],
      ),
    );
  }
}

// ── 경고 카드 ──
class _WarningCard extends StatelessWidget {
  const _WarningCard({required this.items});
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.danger),
              const SizedBox(width: 6),
              Text('주의', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.danger)),
            ],
          ),
          const SizedBox(height: 8),
          ...items.map((text) => Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold)),
                Expanded(child: Text(text, style: AppTextStyles.muted13.copyWith(height: 1.4))),
              ],
            ),
          )),
        ],
      ),
    );
  }
}
