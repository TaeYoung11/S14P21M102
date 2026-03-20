import 'package:flutter/material.dart';

import '../../../css_style.dart';
import '../models/transit_fare_info.dart';

Future<void> showTransitGuideSheet({
  required BuildContext context,
  TransitFareInfo? fareInfo,
}) {
  String wonText(int? value) {
    if (value == null) {
      return '-';
    }
    return '${value.toString()}원';
  }

  String countText(int? value) {
    if (value == null) {
      return '-';
    }
    return '${value.toString()}회';
  }

  Widget summaryItem({required String label, required String value}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: AppDecorations.guideSummaryCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: AppTextStyles.guideSummaryLabel),
          const SizedBox(height: 1),
          Text(value, style: AppTextStyles.guideSummaryValue),
        ],
      ),
    );
  }

  Widget bulletText(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 6),
            width: 7,
            height: 7,
            decoration: AppDecorations.guideBulletMarker,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.guideBullet,
            ),
          ),
        ],
      ),
    );
  }

  Widget sectionCard({
    required String number,
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: AppDecorations.guideSectionCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: AppDecorations.guideNumberBadge,
                alignment: Alignment.center,
                child: Text(
                  number,
                  style: AppTextStyles.white12SemiBold,
                ),
              ),
              const SizedBox(width: 8),
              Text(title, style: AppTextStyles.title16Bold),
            ],
          ),
          const SizedBox(height: 2),
          ...children,
        ],
      ),
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (context) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('대중교통 요금/환승 가이드', style: AppTextStyles.title20Bold),
                const SizedBox(height: 4),
                Text(
                  '아래 3가지 핵심 규칙만 기억하세요.',
                  style: AppTextStyles.guideHeaderSubtitle,
                ),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 3.0,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    summaryItem(
                      label: '현재 요금',
                      value: wonText(fareInfo?.currentFare),
                    ),
                    summaryItem(
                      label: '총 요금',
                      value: wonText(fareInfo?.totalFare),
                    ),
                    summaryItem(
                      label: '총 환승 횟수',
                      value: countText(fareInfo?.transferCount),
                    ),
                    summaryItem(
                      label: '지하철/버스 환승',
                      value:
                          '${countText(fareInfo?.subwayTransferCount)} / ${countText(fareInfo?.busTransferCount)}',
                    ),
                  ],
                ),
                sectionCard(
                  number: '1',
                  title: '꼭! 내릴 때 카드 찍기',
                  children: [
                    bulletText('안 찍으면 요금이 더 나와요'),
                  ],
                ),
                sectionCard(
                  number: '2',
                  title: '30분 안에 갈아타기',
                  children: [
                    bulletText('밤 9시 이후엔 60분까지!'),
                  ],
                ),
                sectionCard(
                  number: '3',
                  title: '환승은 4번까지 가능!',
                  children: [
                    bulletText('총 5회 탑승까지 할인'),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
