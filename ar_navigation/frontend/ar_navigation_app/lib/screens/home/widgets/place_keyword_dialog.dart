import 'package:flutter/material.dart';

import '../../../app_settings.dart';
import '../../../css_style.dart';

enum PlaceSearchDialogResultType { keyword, myLocation, selectOnMap }

class PlaceSearchDialogResult {
  final String? keyword;
  final PlaceSearchDialogResultType type;

  const PlaceSearchDialogResult.keyword(this.keyword)
    : type = PlaceSearchDialogResultType.keyword;
  const PlaceSearchDialogResult.myLocation()
    : keyword = null,
      type = PlaceSearchDialogResultType.myLocation;
  const PlaceSearchDialogResult.selectOnMap()
    : keyword = null,
      type = PlaceSearchDialogResultType.selectOnMap;
}

Future<PlaceSearchDialogResult?> showPlaceKeywordDialog({
  required BuildContext context,
  required String title,
  required String hint,
  required String target,
  String initialKeyword = '',
  bool showMyLocation = true,
  List<RecentPlaceSearch> recentSearches = const [],
}) async {
  return Navigator.of(context).push<PlaceSearchDialogResult>(
    MaterialPageRoute(
      builder: (_) => _PlaceKeywordSearchPage(
        title: title,
        hint: hint,
        target: target,
        initialKeyword: initialKeyword,
        showMyLocation: showMyLocation,
        recentSearches: recentSearches,
      ),
    ),
  );
}

class _PlaceKeywordSearchPage extends StatefulWidget {
  const _PlaceKeywordSearchPage({
    required this.title,
    required this.hint,
    required this.target,
    required this.initialKeyword,
    required this.showMyLocation,
    required this.recentSearches,
  });

  final String title;
  final String hint;
  final String target;
  final String initialKeyword;
  final bool showMyLocation;
  final List<RecentPlaceSearch> recentSearches;

  @override
  State<_PlaceKeywordSearchPage> createState() =>
      _PlaceKeywordSearchPageState();
}

class _PlaceKeywordSearchPageState extends State<_PlaceKeywordSearchPage> {
  late final TextEditingController _controller;
  late List<RecentPlaceSearch> _recentSearches;

  @override
  void initState() {
    super.initState();
    // 텍스트 필드 초기화 및 자동 텍스트 전체 선택
    _controller = TextEditingController(text: widget.initialKeyword);
    if (widget.initialKeyword.isNotEmpty) {
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.initialKeyword.length,
      );
    }

    _recentSearches = widget.recentSearches
        .where((item) => item.target == widget.target)
        .toList(growable: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(String value) {
    final keyword = value.trim();
    if (keyword.isEmpty) {
      return;
    }
    Navigator.of(context).pop(PlaceSearchDialogResult.keyword(keyword));
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _recentSearches;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      appBar: AppBar(
        title: Text(widget.title, style: AppTextStyles.title16Bold),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Search TextField
              Container(
                decoration: BoxDecoration(
                  color: AppColors.inputBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.inputBorder),
                ),
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: widget.hint,
                    hintStyle: TextStyle(
                      color: AppColors.mutedLight,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                    prefixIcon: Container(
                      margin: const EdgeInsets.all(8),
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.primarySurface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.search_rounded, size: 20, color: AppColors.primary),
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  ),
                  onSubmitted: _submit,
                ),
              ),
              const SizedBox(height: 12),
              // Action Buttons
              Row(
                children: [
                  if (widget.showMyLocation) ...[
                    Expanded(
                      child: _buildActionButton(
                        icon: Icons.my_location_rounded,
                        label: '내 위치',
                        onPressed: () => Navigator.of(context).pop(const PlaceSearchDialogResult.myLocation()),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: _buildActionButton(
                      icon: Icons.map_outlined,
                      label: '지도에서 선택',
                      onPressed: () => Navigator.of(context).pop(const PlaceSearchDialogResult.selectOnMap()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // Recent search header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.primarySurface,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.history_rounded, size: 16, color: AppColors.primary),
                  ),
                  const SizedBox(width: 8),
                  Text('최근 검색', style: AppTextStyles.body15Bold),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.search_off_rounded, size: 40, color: AppColors.mutedLight),
                            const SizedBox(height: 8),
                            Text(
                              '최근 검색 내역이 없습니다.',
                              style: AppTextStyles.muted13,
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (context, index) =>
                            Divider(height: 1, color: AppColors.divider),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                            leading: Icon(
                              Icons.history_rounded,
                              size: 18,
                              color: AppColors.mutedLight,
                            ),
                            title: Text(
                              item.keyword,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.body14,
                            ),
                            trailing: IconButton(
                              icon: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: AppColors.mutedLight,
                              ),
                              tooltip: '기록 삭제',
                              onPressed: () async {
                                await AppSettingsStorage.removeRecentPlaceSearch(
                                  keyword: item.keyword,
                                  target: item.target,
                                );
                                if (!mounted) {
                                  return;
                                }
                                setState(() {
                                  _recentSearches.removeAt(index);
                                });
                              },
                            ),
                            onTap: () => _submit(item.keyword),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 12),
              // Bottom search button with gradient
              SizedBox(
                width: double.infinity,
                height: 52,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: FilledButton(
                    onPressed: () => _submit(_controller.text),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      '검색',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.primarySurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: AppColors.primary),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTextStyles.body14.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
