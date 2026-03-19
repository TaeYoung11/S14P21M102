// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../css_style.dart';

enum PlaceSelectionAction { select, route }

enum PlaceCandidateSort { relevance, distance }

class PlaceSelectionResult {
  final Map<String, String?> candidate;
  final PlaceSelectionAction action;

  const PlaceSelectionResult({required this.candidate, required this.action});
}

class _SheetCandidate {
  final Map<String, String?> raw;
  final int originalIndex;
  final double? distanceMeters;

  const _SheetCandidate({
    required this.raw,
    required this.originalIndex,
    required this.distanceMeters,
  });
}

Future<PlaceSelectionResult?> showPlaceSelectionSheet({
  required BuildContext context,
  required String target,
  required List<Map<String, String?>> candidates,
  double? userLatitude,
  double? userLongitude,
}) {
  final title = target == 'start' ? '출발지 선택' : '도착지 선택';
  final prepared = candidates
      .asMap()
      .entries
      .map((entry) {
        final index = entry.key;
        final item = entry.value;

        double? meters;
        final lat = double.tryParse(item['lat'] ?? '');
        final lng = double.tryParse(item['lng'] ?? '');

        if (userLatitude != null &&
            userLongitude != null &&
            lat != null &&
            lng != null) {
          meters = Geolocator.distanceBetween(
            userLatitude,
            userLongitude,
            lat,
            lng,
          );
        } else {
          final rawMeters = double.tryParse(item['distance'] ?? '');
          if (rawMeters != null && rawMeters >= 0) {
            meters = rawMeters;
          }
        }

        return _SheetCandidate(
          raw: item,
          originalIndex: index,
          distanceMeters: meters,
        );
      })
      .toList(growable: false);

  return showModalBottomSheet<PlaceSelectionResult>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: true,
    builder: (sheetContext) {
      return _PlaceSelectionSheetBody(
        title: title,
        target: target,
        candidates: prepared,
      );
    },
  );
}

class _PlaceSelectionSheetBody extends StatefulWidget {
  const _PlaceSelectionSheetBody({
    required this.title,
    required this.target,
    required this.candidates,
  });

  final String title;
  final String target;
  final List<_SheetCandidate> candidates;

  @override
  State<_PlaceSelectionSheetBody> createState() =>
      _PlaceSelectionSheetBodyState();
}

class _PlaceSelectionSheetBodyState extends State<_PlaceSelectionSheetBody> {
  PlaceCandidateSort _sort = PlaceCandidateSort.relevance;
  late List<_SheetCandidate> _sorted;

  @override
  void initState() {
    super.initState();
    _sorted = _buildSorted(widget.candidates, _sort);
  }

  List<_SheetCandidate> _buildSorted(
    List<_SheetCandidate> source,
    PlaceCandidateSort sort,
  ) {
    final next = List<_SheetCandidate>.from(source);
    if (sort == PlaceCandidateSort.relevance) {
      next.sort((a, b) => a.originalIndex.compareTo(b.originalIndex));
      return next;
    }

    next.sort((a, b) {
      final left = a.distanceMeters ?? double.infinity;
      final right = b.distanceMeters ?? double.infinity;
      return left.compareTo(right);
    });
    return next;
  }

  String _formatKm(double? meters) {
    if (meters == null || !meters.isFinite) {
      return '거리 정보 없음';
    }
    final km = meters / 1000;
    if (km < 1) {
      return '${meters.round()}m';
    }
    return '${km.toStringAsFixed(1)}km';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: DraggableScrollableSheet(
        initialChildSize: 0.45,
        minChildSize: 0.28,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) {
          return DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.black12,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Row(
                    children: [
                      Text(widget.title, style: AppTextStyles.title16Bold),
                      const Spacer(),
                      InkWell(
                        onTap: () {
                          showDialog<void>(
                            context: context,
                            builder: (dialogContext) {
                              var tempSort = _sort;
                              return AlertDialog(
                                title: const Text('정렬 기준'),
                                content: StatefulBuilder(
                                  builder: (context, setLocalState) {
                                    return Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        RadioListTile<PlaceCandidateSort>(
                                          value: PlaceCandidateSort.relevance,
                                          groupValue: tempSort,
                                          onChanged: (value) {
                                            if (value == null) return;
                                            setLocalState(
                                              () => tempSort = value,
                                            );
                                          },
                                          title: const Text('관련도순'),
                                        ),
                                        RadioListTile<PlaceCandidateSort>(
                                          value: PlaceCandidateSort.distance,
                                          groupValue: tempSort,
                                          onChanged: (value) {
                                            if (value == null) return;
                                            setLocalState(
                                              () => tempSort = value,
                                            );
                                          },
                                          title: const Text('거리순(내 위치 기준)'),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(dialogContext).pop(),
                                    child: const Text('취소'),
                                  ),
                                  FilledButton(
                                    onPressed: () {
                                      setState(() {
                                        _sort = tempSort;
                                        _sorted = _buildSorted(
                                          widget.candidates,
                                          _sort,
                                        );
                                      });
                                      Navigator.of(dialogContext).pop();
                                    },
                                    child: const Text('확인'),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Text(
                                _sort == PlaceCandidateSort.relevance
                                    ? '관련도순'
                                    : '거리순',
                                style: AppTextStyles.body13Bold,
                              ),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                        tooltip: '닫기',
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    controller: scrollController,
                    itemCount: _sorted.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = _sorted[index];
                      final name = item.raw['name'] ?? '';
                      final detail = item.raw['detail']?.trim() ?? '';

                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.title16Bold.copyWith(
                                color: AppColors.primaryBlue,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(
                                  _formatKm(item.distanceMeters),
                                  style: AppTextStyles.body15Bold,
                                ),
                                if (detail.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      detail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.muted13,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Navigator.of(context).pop(
                                      PlaceSelectionResult(
                                        candidate: item.raw,
                                        action: PlaceSelectionAction.select,
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.check_circle_outline,
                                    size: 16,
                                  ),
                                  label: const Text('선택'),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Navigator.of(context).pop(
                                      PlaceSelectionResult(
                                        candidate: item.raw,
                                        action: PlaceSelectionAction.route,
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.turn_right_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('길찾기'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
