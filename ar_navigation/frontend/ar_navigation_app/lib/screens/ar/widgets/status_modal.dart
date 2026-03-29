import 'package:flutter/material.dart';
import '../../../css_style.dart';

/// AR 안내 중 발생하는 상태 변경 및 확인을 위한 모달 클래스
class StatusModal {
  /// 사용자가 특정 입구(출구)에 도달했을 때 실내 모드 전환을 확인하는 다이얼로그
  static void showEntranceConfirm({
    required BuildContext context,
    required String entranceName,
    required VoidCallback onConfirm,
    required VoidCallback onChange,
  }) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
        title: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: AppGradients.primary,
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(Icons.door_front_door_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(entranceName, style: AppTextStyles.title16Bold.copyWith(fontSize: 18)),
            ),
          ],
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            "해당 입구로 진입하시겠습니까?\n진입 시 실내 모드로 전환됩니다.",
            style: AppTextStyles.muted14.copyWith(height: 1.5),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () { Navigator.pop(context); onChange(); },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.muted,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: BorderSide(color: AppColors.inputBorder),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text("변경하기", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: AppGradients.primary,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(color: AppColors.primary.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 3)),
                    ],
                  ),
                  child: ElevatedButton(
                    onPressed: () { Navigator.pop(context); onConfirm(); },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text("진입하기", style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 사용자가 현재 위치한 입구 번호를 직접 입력할 수 있는 바텀시트
  static void showEntranceInputPicker({
    required BuildContext context,
    required Function(String) onSubmitted,
  }) {
    final TextEditingController controller = TextEditingController();

    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.viewPaddingOf(context).bottom,
          left: 24, right: 24, top: 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 48, height: 5,
                decoration: BoxDecoration(color: AppColors.mutedLight, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Container(
                  width: 42, height: 42,
                  decoration: BoxDecoration(gradient: AppGradients.violet, borderRadius: BorderRadius.circular(13)),
                  child: const Icon(Icons.edit_location_alt_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                const Text("진입 입구 번호 입력", style: AppTextStyles.title20Bold),
              ],
            ),
            const SizedBox(height: 18),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: "예: 2",
                hintStyle: TextStyle(color: AppColors.mutedLight, fontSize: 17),
                suffixText: "번 출구",
                suffixStyle: AppTextStyles.muted14,
                filled: true,
                fillColor: AppColors.inputBg,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: AppColors.primary, width: 2),
                  borderRadius: BorderRadius.circular(16),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: Container(
                decoration: BoxDecoration(
                  gradient: AppGradients.primary,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4)),
                  ],
                ),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () {
                    if (controller.text.isNotEmpty) {
                      onSubmitted("${controller.text}번 출구");
                      Navigator.pop(context);
                    }
                  },
                  child: const Text("변경 완료", style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
