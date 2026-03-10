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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.inputBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.inputBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTextStyles.body13Bold.copyWith(color: AppColors.muted)),
          const SizedBox(height: 4),
          Text(value, style: AppTextStyles.body15Bold),
        ],
      ),
    );
  }

  Widget sectionTitle(String text) {
    return Text(text, style: AppTextStyles.title16Bold);
  }

  Widget bodyText(String text) {
    return Text(
      text,
      style: AppTextStyles.body13Bold.copyWith(
        fontWeight: FontWeight.w500,
        height: 1.45,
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
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.9,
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
                const SizedBox(height: 16),
                sectionTitle('요금 규칙'),
                const SizedBox(height: 6),
                bodyText('지하철은 10km 초과 시 5km마다 100원이 추가되는 거리비례제가 적용됩니다.'),
                const SizedBox(height: 14),
                sectionTitle('통합환승 할인 규칙'),
                const SizedBox(height: 6),
                bodyText('환승 할인은 총 5회 탑승(최대 4회 환승)까지 적용됩니다.'),
                const SizedBox(height: 6),
                bodyText('주간(07:00~21:00): 하차 태그 후 30분 이내 재승차 시 환승 할인 적용'),
                const SizedBox(height: 6),
                bodyText('야간(21:00~익일 07:00): 하차 태그 후 60분 이내 재승차 시 환승 할인 적용'),
                const SizedBox(height: 6),
                bodyText('동일 버스 노선 재탑승 또는 동일 역 지하철 재입장은 환승 할인이 적용되지 않습니다.'),
                const SizedBox(height: 14),
                sectionTitle('버스 이용 안내'),
                const SizedBox(height: 6),
                bodyText('하차 태그는 필수입니다. 미태그 시 다음 이용에서 추가 요금이 부과될 수 있습니다.'),
                const SizedBox(height: 6),
                bodyText('다인승은 승차 전에 기사님께 미리 말씀 후 태그하세요. (지하철 환승은 1인 1카드만 가능)'),
                const SizedBox(height: 14),
                sectionTitle('지하철 이용 안내'),
                const SizedBox(height: 6),
                bodyText('같은 역 15분 이내 재입장 시 추가 요금이 부과되지 않는 구간이 있습니다.'),
                const SizedBox(height: 6),
                bodyText('65세 이상은 우대용 교통카드 사용 시 무임 적용이 가능합니다.'),
              ],
            ),
          ),
        ),
      );
    },
  );
}
