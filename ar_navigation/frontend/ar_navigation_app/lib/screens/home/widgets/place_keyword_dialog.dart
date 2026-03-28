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

class _PlaceKeywordSearchPageState extends State<_PlaceKeywordSearchPage>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _controller;
  late List<RecentPlaceSearch> _recentSearches;
  late final AnimationController _animController;
  late final Animation<double> _fadeIn;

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

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _fadeIn = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _animController.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    _animController.dispose();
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
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text(widget.title, style: AppTextStyles.title20Bold),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A), size: 24),
              onPressed: () => Navigator.of(context).pop(),
              padding: EdgeInsets.zero,
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeIn,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Search TextField
                Container(
                  height: 58,
                  decoration: BoxDecoration(
                    color: AppColors.inputBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                    decoration: InputDecoration(
                      hintText: widget.hint,
                      hintStyle: TextStyle(
                        color: AppColors.mutedLight,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                      prefixIcon: Container(
                        margin: const EdgeInsets.all(10),
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          gradient: AppGradients.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.search_rounded, size: 20, color: Colors.white),
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 58, minHeight: 58),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
                    ),
                    onSubmitted: _submit,
                  ),
                ),
                const SizedBox(height: 14),
                // Action Buttons
                Row(
                  children: [
                    if (widget.showMyLocation) ...[
                      Expanded(
                        child: _buildActionButton(
                          icon: Icons.my_location_rounded,
                          label: '내 위치',
                          gradient: AppGradients.teal,
                          onPressed: () => Navigator.of(context).pop(const PlaceSearchDialogResult.myLocation()),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: _buildActionButton(
                        icon: Icons.map_outlined,
                        label: '지도에서 선택',
                        gradient: AppGradients.violet,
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
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppColors.primarySurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.history_rounded, size: 18, color: AppColors.primary),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '최근 검색',
                      style: AppTextStyles.title16Bold,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  gradient: AppGradients.slate,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: const Icon(Icons.search_off_rounded, size: 26, color: Colors.white),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '최근 검색 내역이 없습니다.',
                                style: AppTextStyles.muted14.copyWith(fontSize: 15),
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
                              minVerticalPadding: 16,
                              leading: Icon(
                                Icons.history_rounded,
                                size: 20,
                                color: AppColors.mutedLight,
                              ),
                              title: Text(
                                item.keyword,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.body14.copyWith(fontSize: 15),
                              ),
                              trailing: IconButton(
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 18,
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
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppGradients.primary,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: FilledButton(
                onPressed: () => _submit(_controller.text),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  '검색',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required LinearGradient gradient,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: gradient.colors.last.withValues(alpha: 0.3),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: Colors.white),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
