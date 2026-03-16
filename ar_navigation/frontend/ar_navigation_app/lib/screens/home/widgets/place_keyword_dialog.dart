import 'package:flutter/material.dart';

Future<String?> showPlaceKeywordDialog({
  required BuildContext context,
  required String title,
  required String hint,
}) async {
  String draft = '';

  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(title),
        content: TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(hintText: hint),
          onChanged: (value) {
            draft = value;
          },
          onSubmitted: (value) {
            Navigator.of(dialogContext).pop(value.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(draft.trim()),
            child: const Text('검색'),
          ),
        ],
      );
    },
  );

  return result;
}
