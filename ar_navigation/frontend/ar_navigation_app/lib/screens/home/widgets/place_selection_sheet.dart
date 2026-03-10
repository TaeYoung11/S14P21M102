import 'package:flutter/material.dart';

import '../../../css_style.dart';

Future<Map<String, String?>?> showPlaceSelectionSheet({
  required BuildContext context,
  required String target,
  required List<Map<String, String?>> candidates,
}) {
  final title = target == 'start' ? '출발지 선택' : '도착지 선택';

  return showModalBottomSheet<Map<String, String?>>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [Text(title, style: AppTextStyles.title16Bold)],
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: candidates.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = candidates[index];
                  final name = item['name'] ?? '';
                  final detail = item['detail'];
                  final distance = item['distance'];
                  final subtitleParts = [
                    if (detail != null && detail.trim().isNotEmpty)
                      detail.trim(),
                    if (distance != null && distance.trim().isNotEmpty)
                      '약 ${distance.trim()}m',
                  ];

                  return ListTile(
                    title: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: subtitleParts.isEmpty
                        ? null
                        : Text(
                            subtitleParts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    onTap: () {
                      Navigator.of(sheetContext).pop(item);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
