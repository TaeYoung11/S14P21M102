import 'package:flutter/material.dart';

import '../../../app_settings.dart';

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
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _controller,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: widget.hint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: _submit,
              ),
              Row(
                children: [
                  if (widget.showMyLocation) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).pop(const PlaceSearchDialogResult.myLocation()),
                        icon: const Icon(Icons.my_location_rounded, size: 18),
                        label: const Text('내 위치'),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).pop(const PlaceSearchDialogResult.selectOnMap()),
                      icon: const Icon(Icons.map_outlined, size: 18),
                      label: const Text('지도에서 선택'),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: const [
                  Icon(Icons.history_rounded, size: 18),
                  SizedBox(width: 6),
                  Text('최근 검색', style: TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: filtered.isEmpty
                    ? const Center(
                        child: Text(
                          '최근 검색 내역이 없습니다.',
                          style: TextStyle(color: Colors.black54),
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (context, index) =>
                            const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.history_rounded,
                              size: 18,
                            ),
                            title: Text(
                              item.keyword,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: IconButton(
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: Colors.black45,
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
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _submit(_controller.text),
                  child: const Text('검색'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
