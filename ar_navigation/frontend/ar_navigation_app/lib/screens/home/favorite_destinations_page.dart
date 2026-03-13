import 'package:flutter/material.dart';

import '../../app_settings.dart';
import '../../css_style.dart';

class FavoriteDestinationsPage extends StatelessWidget {
  const FavoriteDestinationsPage({
    super.key,
    required this.favorites,
    required this.onSelect,
    required this.onRemove,
  });

  final List<FavoriteDestination> favorites;
  final ValueChanged<FavoriteDestination> onSelect;
  final ValueChanged<FavoriteDestination> onRemove;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('목적지 즐겨찾기', style: AppTextStyles.title16Bold),
            const SizedBox(height: 8),
            Text(
              '탭하면 홈 화면 목적지로 바로 적용됩니다.',
              style: AppTextStyles.muted13,
            ),
            const SizedBox(height: 14),
            Expanded(
              child: favorites.isEmpty
                  ? _EmptyFavorites()
                  : ListView.separated(
                      itemCount: favorites.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final favorite = favorites[index];
                        return _FavoriteTile(
                          favorite: favorite,
                          onTap: () => onSelect(favorite),
                          onDelete: () => onRemove(favorite),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyFavorites extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppDecorations.card(),
      child: const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            '아직 저장된 목적지가 없습니다.\n홈 화면에서 목적지를 검색한 뒤 별 아이콘으로 저장해 보세요.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.muted,
              height: 1.45,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _FavoriteTile extends StatelessWidget {
  const _FavoriteTile({
    required this.favorite,
    required this.onTap,
    required this.onDelete,
  });

  final FavoriteDestination favorite;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.inputBorder),
          ),
          child: Row(
            children: [
              const Icon(Icons.star_rounded, color: Color(0xFFFFB200), size: 21),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  favorite.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body15Bold.copyWith(color: Colors.black87),
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded),
                color: AppColors.muted,
                tooltip: '즐겨찾기 삭제',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
