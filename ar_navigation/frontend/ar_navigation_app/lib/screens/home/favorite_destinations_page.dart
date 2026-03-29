import 'package:flutter/material.dart';

import '../../app_settings.dart';
import '../../css_style.dart';

class FavoriteDestinationsPage extends StatefulWidget {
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
  State<FavoriteDestinationsPage> createState() => _FavoriteDestinationsPageState();
}

class _FavoriteDestinationsPageState extends State<FavoriteDestinationsPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entry;

  @override
  void initState() {
    super.initState();
    _entry = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..forward();
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  Widget _anim(int i, Widget child) {
    final d = (i * 0.08).clamp(0.0, 0.7);
    final e = (d + 0.4).clamp(0.0, 1.0);
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.1), end: Offset.zero)
          .animate(CurvedAnimation(parent: _entry, curve: Interval(d, e, curve: Curves.easeOutCubic))),
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _entry, curve: Interval(d, e)),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final favCount = widget.routeFavorites.length;
    final recentCount = widget.recentRoutes.length;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            // ── 상단 배너 ──
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: _anim(0, Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: AppGradients.primary,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(color: AppColors.primary.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6)),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48, height: 48,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(Icons.star_rounded, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '즐겨찾기',
                              style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '저장 $favCount개 · 최근 $recentCount개',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )),
              ),
            ),

            // ── 저장된 경로 섹션 ──
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                child: _anim(1, Row(
                  children: [
                    Icon(Icons.bookmark_rounded, size: 18, color: AppColors.amber),
                    const SizedBox(width: 6),
                    Text('저장된 경로', style: AppTextStyles.title16Bold),
                    if (favCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(8)),
                        child: Text('$favCount', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary)),
                      ),
                    ],
                  ],
                )),
              ),
            ),
            if (widget.routeFavorites.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _anim(2, _EmptyCard(
                    icon: Icons.bookmark_add_outlined,
                    message: '경로를 즐겨찾기에 추가해보세요',
                    hint: '경로 검색 후 별 아이콘을 탭하세요',
                  )),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _anim(
                      index + 2,
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _RouteTile(
                          route: widget.routeFavorites[index],
                          favorite: true,
                          onTap: () => widget.onSelectRoute(widget.routeFavorites[index]),
                          onDelete: () => widget.onRemoveRoute(widget.routeFavorites[index]),
                        ),
                      ),
                    ),
                    childCount: widget.routeFavorites.length,
                  ),
                ),
              ),

            // ── 최근 경로 섹션 ──
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                child: Row(
                  children: [
                    Icon(Icons.schedule_rounded, size: 18, color: AppColors.violet),
                    const SizedBox(width: 6),
                    Text('최근 경로', style: AppTextStyles.title16Bold),
                    if (recentCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: const Color(0xFFEDE9FE), borderRadius: BorderRadius.circular(8)),
                        child: Text('$recentCount', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.violet)),
                      ),
                    ],
                    const Spacer(),
                    if (widget.recentRoutes.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          showDialog(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('최근 경로 삭제'),
                              content: const Text('모든 최근 경로를 삭제하시겠습니까?'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
                                TextButton(
                                  onPressed: () { widget.onClearRecentRoutes(); Navigator.pop(context); },
                                  child: const Text('삭제', style: TextStyle(color: AppColors.danger)),
                                ),
                              ],
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.danger.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('전체 삭제', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.danger)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.recentRoutes.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _EmptyCard(
                    icon: Icons.explore_outlined,
                    message: '최근 경로가 없습니다',
                    hint: '길찾기를 사용하면 여기에 표시됩니다',
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final route = widget.recentRoutes[index];
                      final alreadyFav = widget.routeFavorites.any(route.isSameRoute);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _RouteTile(
                          route: route,
                          favorite: alreadyFav,
                          onTap: () => widget.onSelectRoute(route),
                          onDelete: () => widget.onRemoveRecentRoute(route),
                          onFavorite: alreadyFav
                              ? null
                              : () async {
                                  final added = await widget.onAddRouteFavorite(route);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(added ? '즐겨찾기에 추가했습니다' : '이미 저장된 경로입니다')),
                                  );
                                },
                        ),
                      );
                    },
                    childCount: widget.recentRoutes.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── 빈 상태 카드 ──
class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.message, required this.hint});
  final IconData icon;
  final String message;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: [
          Icon(icon, size: 40, color: AppColors.mutedLight),
          const SizedBox(height: 12),
          Text(message, style: AppTextStyles.body15Bold.copyWith(color: AppColors.muted)),
          const SizedBox(height: 4),
          Text(hint, style: AppTextStyles.muted13),
        ],
      ),
    );
  }
}

// ── 경로 타일 ──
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
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
        boxShadow: [
          BoxShadow(color: AppColors.primary.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                // 아이콘
                Container(
                  width: 42, height: 42,
                  decoration: BoxDecoration(
                    color: favorite ? AppColors.primarySurface : AppColors.inputBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    favorite ? Icons.star_rounded : Icons.route_rounded,
                    color: favorite ? AppColors.primary : AppColors.mutedLight,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                // 출발/도착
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
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(Icons.south_rounded, size: 12, color: AppColors.primary),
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
                // 액션 버튼
                if (onFavorite != null)
                  IconButton(
                    onPressed: onFavorite,
                    icon: const Icon(Icons.star_border_rounded, size: 22),
                    color: AppColors.amber,
                    tooltip: '즐겨찾기 추가',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  ),
                if (onDelete != null)
                  IconButton(
                    onPressed: onDelete,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    color: AppColors.mutedLight,
                    tooltip: '삭제',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
