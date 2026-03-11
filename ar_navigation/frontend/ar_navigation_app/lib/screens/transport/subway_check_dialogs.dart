import 'package:flutter/material.dart';
import '../../css_style.dart';

/// 지하철 이용 중 주요 상태 변경을 확인하는 공통 다이얼로그
class SubwayCheckDialog extends StatelessWidget {
  final String title;      // 다이얼로그 제목
  final String content;    // 표시할 내용 메시지
  final VoidCallback onConfirm; // 확인 버튼 클릭 콜백
  final VoidCallback onCancel;  // 취소 버튼 클릭 콜백

  const SubwayCheckDialog({
    super.key,
    required this.title,
    required this.content,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title, style: AppTextStyles.body15Bold),
      content: Text(content, style: AppTextStyles.muted13),
      actions: [
        TextButton(
          onPressed: onCancel,
          child: const Text("아니오", style: TextStyle(color: Colors.red)),
        ),
        ElevatedButton(
          onPressed: onConfirm,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: const Text("확인", style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }
}