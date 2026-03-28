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
    backgroundColor: Colors.transparent,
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
          return Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF64748B).withValues(alpha: 0.10),
                  blurRadius: 24,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: Column(
              children: [
                const SizedBox(height: 12),
                // Drag handle
                Container(
                  width: 52,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.mutedLight,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                  child: Row(
                    children: [
                      Text(
                        widget.title,
                        style: AppTextStyles.title20Bold,
                      ),
                      const Spacer(),
                      // Sort button (pill-shaped)
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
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
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primarySurface,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.sort_rounded,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _sort == PlaceCandidateSort.relevance
                                      ? '관련도순'
                                      : '거리순',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Close button
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.inputBg,
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, size: 20),
                          color: AppColors.muted,
                          tooltip: '닫기',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: AppColors.divider),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    itemCount: _sorted.length,
                    itemBuilder: (context, index) {
                      final item = _sorted[index];
                      final name = item.raw['name'] ?? '';
                      final detail = item.raw['detail']?.trim() ?? '';

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: AppDecorations.card(radius: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  // Distance badge
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: AppColors.primarySurface,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      _formatKm(item.distanceMeters),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                  if (detail.isNotEmpty) ...[
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        detail,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.muted14,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  // "선택" outlined button
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child: OutlinedButton.icon(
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
                                          size: 18,
                                        ),
                                        label: const Text(
                                          '선택',
                                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppColors.primary,
                                          side: BorderSide(color: AppColors.primary),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(14),
                                          ),
                                          padding: const EdgeInsets.symmetric(vertical: 10),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  // "길찾기" gradient button
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: AppGradients.primary,
                                          borderRadius: BorderRadius.circular(14),
                                          boxShadow: [
                                            BoxShadow(
                                              color: AppColors.primary.withValues(alpha: 0.3),
                                              blurRadius: 10,
                                              offset: const Offset(0, 3),
                                            ),
                                          ],
                                        ),
                                        child: ElevatedButton.icon(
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
                                            size: 18,
                                            color: Colors.white,
                                          ),
                                          label: const Text(
                                            '길찾기',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.transparent,
                                            shadowColor: Colors.transparent,
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(14),
                                            ),
                                            padding: const EdgeInsets.symmetric(vertical: 10),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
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
