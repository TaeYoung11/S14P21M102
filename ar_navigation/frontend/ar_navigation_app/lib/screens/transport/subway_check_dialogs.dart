import 'package:flutter/material.dart';
import '../../css_style.dart';

class SubwayCheckDialog extends StatelessWidget {
  final String title;
  final String content;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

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