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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(entranceName, style: AppTextStyles.title16Bold),
        content: const Text("해당 입구로 진입하시겠습니까?\n진입 시 실내 모드로 전환됩니다."),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              onChange();
            },
            child: const Text("변경하기", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              Navigator.pop(context);
              onConfirm();
            },
            child: const Text("진입하기", style: TextStyle(color: Colors.white)),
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
      isScrollControlled: true, // 키보드 노출 시 시트 높이 조절
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(25))),
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.viewPaddingOf(context).bottom,
          left: 20, right: 20, top: 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("진입 입구 번호 입력", style: AppTextStyles.title20Bold),
            const SizedBox(height: 15),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                hintText: "예: 2",
                suffixText: "번 출구",
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                focusedBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: AppColors.primary),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  if (controller.text.isNotEmpty) {
                    onSubmitted("${controller.text}번 출구");
                    Navigator.pop(context);
                  }
                },
                child: const Text("변경 완료", style: TextStyle(color: Colors.white, fontSize: 16)),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}