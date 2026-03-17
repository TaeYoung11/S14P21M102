import 'package:flutter/material.dart';

import '../../../app_settings.dart';

class PlaceSearchDialogResult {
  final String keyword;

  const PlaceSearchDialogResult.keyword(this.keyword);
}

Future<PlaceSearchDialogResult?> showPlaceKeywordDialog({
  required BuildContext context,
  required String title,
  required String hint,
  required String target,
  List<RecentPlaceSearch> recentSearches = const [],
}) async {
  return Navigator.of(context).push<PlaceSearchDialogResult>(
    MaterialPageRoute(
      builder: (_) => _PlaceKeywordSearchPage(
        title: title,
        hint: hint,
        target: target,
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
    required this.recentSearches,
  });

  final String title;
  final String hint;
  final String target;
  final List<RecentPlaceSearch> recentSearches;

  @override
  State<_PlaceKeywordSearchPage> createState() =>
      _PlaceKeywordSearchPageState();
}

class _PlaceKeywordSearchPageState extends State<_PlaceKeywordSearchPage> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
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
    final filtered = widget.recentSearches
        .where((item) => item.target == widget.target)
        .toList(growable: false);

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
              const SizedBox(height: 12),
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
                        separatorBuilder: (_, __) => const Divider(height: 1),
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
