import 'package:flutter/material.dart';

import '../../app_settings.dart';
import '../../css_style.dart';

class FavoriteDestinationsPage extends StatelessWidget {
  const FavoriteDestinationsPage({
    super.key,
    required this.routeFavorites,
    required this.recentRoutes,
    required this.onSelectRoute,
    required this.onRemoveRoute,
    required this.onAddRouteFavorite,
    required this.onRemoveRecentRoute,
    required this.onClearRecentRoutes,
  });

  final List<RouteBookmark> routeFavorites;
  final List<RouteBookmark> recentRoutes;
  final ValueChanged<RouteBookmark> onSelectRoute;
  final ValueChanged<RouteBookmark> onRemoveRoute;
  final Future<bool> Function(RouteBookmark route) onAddRouteFavorite;
  final ValueChanged<RouteBookmark> onRemoveRecentRoute;
  final VoidCallback onClearRecentRoutes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF3B82F6), Color(0xFF2563EB)],
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.bookmark_rounded, color: Colors.white, size: 20),
                        ),
                        const SizedBox(width: 12),
                        const Text('즐겨찾기', style: AppTextStyles.title24Bold),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _SectionHeader(
                      icon: Icons.star_rounded,
                      iconColor: AppColors.amber,
                      title: '저장된 경로',
                      subtitle: '탭하면 길찾기 화면으로 이동합니다',
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            if (routeFavorites.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _EmptySection(
                    icon: Icons.bookmark_border_rounded,
                    message: '아직 저장된 경로가 없습니다',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _RouteTile(
                        route: routeFavorites[index],
                        favorite: true,
                        onTap: () => onSelectRoute(routeFavorites[index]),
                        onDelete: () => onRemoveRoute(routeFavorites[index]),
                        deleteTooltip: '경로 즐겨찾기 삭제',
                      ),
                    ),
                    childCount: routeFavorites.length,
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _SectionHeader(
                          icon: Icons.history_rounded,
                          iconColor: AppColors.muted,
                          title: '최근 경로',
                        ),
                        if (recentRoutes.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: const Text('최근 경로 삭제'),
                                  content: const Text('모든 최근 경로를 삭제하시겠습니까?'),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text('취소'),
                                    ),
                                    TextButton(
                                      onPressed: () {
                                        onClearRecentRoutes();
                                        Navigator.pop(context);
                                      },
                                      child: const Text('삭제', style: TextStyle(color: AppColors.danger)),
                                    ),
                                  ],
                                ),
                              );
                            },
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            child: Text(
                              '전체 삭제',
                              style: AppTextStyles.muted13.copyWith(
                                color: AppColors.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            if (recentRoutes.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _EmptySection(
                    icon: Icons.history_rounded,
                    message: '최근 경로가 없습니다',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final route = recentRoutes[index];
                      final alreadyFavorite = routeFavorites.any(route.isSameRoute);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _RouteTile(
                          route: route,
                          favorite: alreadyFavorite,
                          onTap: () => onSelectRoute(route),
                          onDelete: () => onRemoveRecentRoute(route),
                          deleteTooltip: '최근 경로 삭제',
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
                                      behavior: SnackBarBehavior.floating,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                  );
                                },
                        ),
                      );
                    },
                    childCount: recentRoutes.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: 6),
            Text(title, style: AppTextStyles.title16Bold),
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Text(subtitle!, style: AppTextStyles.muted13),
          ),
        ],
      ],
    );
  }
}

class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.message, required this.icon});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: AppDecorations.card(),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AppColors.mutedLight, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTextStyles.muted13.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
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
    this.deleteTooltip,
  });

  final RouteBookmark route;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onFavorite;
  final String? deleteTooltip;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppDecorations.card(),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: favorite
                        ? AppColors.primary.withValues(alpha: 0.08)
                        : AppColors.inputBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.route_rounded,
                    color: favorite ? AppColors.primary : AppColors.mutedLight,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        route.start.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body15Bold,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(Icons.arrow_forward_rounded, size: 12, color: AppColors.mutedLight),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              route.destination.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.muted13,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (onFavorite != null)
                  _ActionButton(
                    icon: Icons.star_border_rounded,
                    color: AppColors.amber,
                    tooltip: '경로 즐겨찾기 추가',
                    onTap: onFavorite!,
                  ),
                if (onDelete != null)
                  _ActionButton(
                    icon: Icons.close_rounded,
                    color: AppColors.mutedLight,
                    tooltip: deleteTooltip ?? '경로 즐겨찾기 삭제',
                    onTap: onDelete!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 36,
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 20),
        color: color,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        splashRadius: 18,
      ),
    );
  }
}
