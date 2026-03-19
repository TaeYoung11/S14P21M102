import 'package:flutter/material.dart';

import '../../app_settings.dart';
import '../../css_style.dart';

class FavoriteDestinationsPage extends StatelessWidget {
  const FavoriteDestinationsPage({
    super.key,
    required this.destinationFavorites,
    required this.routeFavorites,
    required this.recentRoutes,
    required this.onSelectDestination,
    required this.onRemoveDestination,
    required this.onSelectRoute,
    required this.onRemoveRoute,
    required this.onAddRouteFavorite,
  });

  final List<FavoriteDestination> destinationFavorites;
  final List<RouteBookmark> routeFavorites;
  final List<RouteBookmark> recentRoutes;
  final ValueChanged<FavoriteDestination> onSelectDestination;
  final ValueChanged<FavoriteDestination> onRemoveDestination;
  final ValueChanged<RouteBookmark> onSelectRoute;
  final ValueChanged<RouteBookmark> onRemoveRoute;
  final Future<bool> Function(RouteBookmark route) onAddRouteFavorite;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
        child: ListView(
          children: [
            Text('목적지 즐겨찾기', style: AppTextStyles.title16Bold),
            const SizedBox(height: 8),
            Text('탭하면 홈 지도의 목적지로 바로 이동합니다.', style: AppTextStyles.muted13),
            const SizedBox(height: 12),
            if (destinationFavorites.isEmpty)
              const _EmptySection(message: '아직 저장된 목적지가 없습니다.')
            else
              ...destinationFavorites.map((favorite) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _DestinationFavoriteTile(
                    favorite: favorite,
                    onTap: () => onSelectDestination(favorite),
                    onDelete: () => onRemoveDestination(favorite),
                  ),
                );
              }),
            const SizedBox(height: 12),
            Text('경로 즐겨찾기', style: AppTextStyles.title16Bold),
            const SizedBox(height: 8),
            Text(
              '탭하면 길찾기 화면으로 이동하고 출발지/목적지가 자동 입력됩니다.',
              style: AppTextStyles.muted13,
            ),
            const SizedBox(height: 12),
            if (routeFavorites.isEmpty)
              const _EmptySection(message: '아직 저장된 경로가 없습니다.')
            else
              ...routeFavorites.map((route) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _RouteTile(
                    route: route,
                    favorite: true,
                    onTap: () => onSelectRoute(route),
                    onDelete: () => onRemoveRoute(route),
                  ),
                );
              }),
            const SizedBox(height: 12),
            Text('최근 경로', style: AppTextStyles.title16Bold),
            const SizedBox(height: 8),
            Text(
              '최근에 조회한 경로입니다. 별 버튼으로 경로 즐겨찾기에 추가할 수 있습니다.',
              style: AppTextStyles.muted13,
            ),
            const SizedBox(height: 12),
            if (recentRoutes.isEmpty)
              const _EmptySection(message: '최근 경로가 없습니다.')
            else
              ...recentRoutes.map((route) {
                final alreadyFavorite = routeFavorites.any(route.isSameRoute);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _RouteTile(
                    route: route,
                    favorite: alreadyFavorite,
                    onTap: () => onSelectRoute(route),
                    onFavorite: alreadyFavorite
                        ? null
                        : () async {
                            final added = await onAddRouteFavorite(route);
                            if (!context.mounted) {
                              return;
                            }
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  added ? '경로 즐겨찾기에 추가되었습니다.' : '이미 저장된 경로입니다.',
                                ),
                              ),
                            );
                          },
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppDecorations.card(),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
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

class _DestinationFavoriteTile extends StatelessWidget {
  const _DestinationFavoriteTile({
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
              const Icon(
                Icons.star_rounded,
                color: Color(0xFFFFB200),
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  favorite.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body15Bold.copyWith(
                    color: Colors.black87,
                  ),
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

class _RouteTile extends StatelessWidget {
  const _RouteTile({
    required this.route,
    required this.favorite,
    required this.onTap,
    this.onDelete,
    this.onFavorite,
  });

  final RouteBookmark route;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onFavorite;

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
              Icon(
                Icons.route_rounded,
                color: favorite ? const Color(0xFF2D6FDE) : AppColors.muted,
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      route.start.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body15Bold.copyWith(
                        color: Colors.black87,
                      ),
                    ),
                    Text(
                      route.destination.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.muted13,
                    ),
                  ],
                ),
              ),
              if (onFavorite != null)
                IconButton(
                  onPressed: onFavorite,
                  icon: const Icon(Icons.star_border_rounded),
                  tooltip: '경로 즐겨찾기 추가',
                  color: const Color(0xFFE1A900),
                ),
              if (onDelete != null)
                IconButton(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded),
                  color: AppColors.muted,
                  tooltip: '경로 즐겨찾기 삭제',
                ),
            ],
          ),
        ),
      ),
    );
  }
}
