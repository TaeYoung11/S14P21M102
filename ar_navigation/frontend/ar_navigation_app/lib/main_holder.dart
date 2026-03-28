import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:vibration/vibration.dart';

import 'app_settings.dart';
import 'css_style.dart';
import 'router.dart';
import 'screens/home/favorite_destinations_page.dart';
import 'screens/home/home_page.dart';
import 'screens/search/models/route_api_models.dart';
import 'screens/settings/settings_page.dart';

// -----------------------------------------------------------------
// 메인 화면 틀 (하단 탭바 및 화면 전환)
// -----------------------------------------------------------------
class MainHolder extends StatefulWidget {
  final bool isPreview;

  const MainHolder({super.key}) : isPreview = false;

  const MainHolder.preview({super.key}) : isPreview = true;

  @override
  State<MainHolder> createState() => _MainHolderState();
}

class _MainHolderState extends State<MainHolder> {
  int _selectedIndex = 1; // 초기값: Home
  bool _isVibrationEnabled = true;
  bool _showBottomNav = true; // NAV바 표시 여부 제어

  // Home과 즐겨찾기 탭이 공유하는 현재 목적지 상태.
  String _destinationLabel = '';
  Position? _destinationPosition;
  // 목적지 즐겨찾기 목록(SharedPreferences와 동기화).
  List<RouteBookmark> _recentRoutes = const [];
  List<RouteBookmark> _favoriteRoutes = const [];

  @override
  void initState() {
    super.initState();
    _loadVibrationSetting();
    _loadRouteBookmarks();
  }

  Future<void> _loadVibrationSetting() async {
    final enabled = await AppSettingsStorage.getVibrationEnabled();
    if (!mounted) return;
    setState(() => _isVibrationEnabled = enabled);
  }

  Future<void> _toggleVibration() async {
    if (_isVibrationEnabled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => const _VibrationOffDialog(),
      );

      if (confirmed != true) return;
    }

    final nextValue = !_isVibrationEnabled;
    setState(() => _isVibrationEnabled = nextValue);
    await AppSettingsStorage.setVibrationEnabled(nextValue);

    if (nextValue) {
      try {
        final hasVibrator = await Vibration.hasVibrator();
        if (hasVibrator == true) {
          await Vibration.vibrate(duration: 100);
        }
      } catch (_) {}
    }
  }

  Future<void> _loadRouteBookmarks() async {
    final recentRoutes = await AppSettingsStorage.getRecentRoutes();
    final favoriteRoutes = await AppSettingsStorage.getFavoriteRoutes();
    if (!mounted) return;
    setState(() {
      _recentRoutes = recentRoutes;
      _favoriteRoutes = favoriteRoutes;
    });
  }

  Future<bool> _addFavoriteRoute(RouteBookmark route) async {
    final exists = _favoriteRoutes.any(route.isSameRoute);
    if (exists) return false;

    final next = <RouteBookmark>[route, ..._favoriteRoutes]
        .take(kMaxFavoriteRoutes)
        .toList(growable: false);
    await AppSettingsStorage.setFavoriteRoutes(next);
    if (!mounted) return true;
    setState(() => _favoriteRoutes = next);
    return true;
  }

  Future<void> _removeFavoriteRoute(RouteBookmark route) async {
    final next = _favoriteRoutes
        .where((item) => !item.isSameRoute(route))
        .toList(growable: false);
    await AppSettingsStorage.setFavoriteRoutes(next);
    if (!mounted) return;
    setState(() => _favoriteRoutes = next);
  }

  Future<void> _removeRecentRoute(RouteBookmark route) async {
    final next = _recentRoutes
        .where((item) => !item.isSameRoute(route))
        .toList(growable: false);
    await AppSettingsStorage.setRecentRoutes(next);
    if (!mounted) return;
    setState(() => _recentRoutes = next);
  }

  Future<void> _clearRecentRoutes() async {
    await AppSettingsStorage.clearRecentRoutes();
    if (!mounted) return;
    setState(() => _recentRoutes = const []);
  }

  void _applyFavoriteRoute(RouteBookmark route) {
    setState(() {
      _selectedIndex = 1;
      _showBottomNav = false;
    });

    Navigator.pushNamed(
      context,
      Routes.routeSelection,
      arguments: RouteSelectionArguments(
        initialStart: route.start.name,
        initialDestination: route.destination.name,
        initialStartLocation: RouteLocation(
          name: route.start.name,
          lat: route.start.lat,
          lng: route.start.lng,
        ),
        initialDestinationLocation: RouteLocation(
          name: route.destination.name,
          lat: route.destination.lat,
          lng: route.destination.lng,
        ),
      ),
    ).then((_) {
      if (!mounted) return;
      setState(() => _showBottomNav = true);
      _loadRouteBookmarks();
    });
  }

  void _updateDestination(String label, Position? position) {
    setState(() {
      _destinationLabel = label;
      _destinationPosition = position;
    });
  }

  void _setShowBottomNav(bool show) {
    setState(() => _showBottomNav = show);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          const SettingsPage(),
          HomePage(
            onDestinationChanged: _updateDestination,
            onShowBottomNav: _setShowBottomNav,
            externalDestinationLabel: _destinationLabel,
            externalDestinationPosition: _destinationPosition,
            isPreview: widget.isPreview,
          ),
          FavoriteDestinationsPage(
            routeFavorites: _favoriteRoutes,
            recentRoutes: _recentRoutes,
            onSelectRoute: _applyFavoriteRoute,
            onRemoveRoute: _removeFavoriteRoute,
            onAddRouteFavorite: _addFavoriteRoute,
            onRemoveRecentRoute: _removeRecentRoute,
            onClearRecentRoutes: _clearRecentRoutes,
          ),
        ],
      ),
      bottomNavigationBar: _showBottomNav
          ? _AnimatedBottomNav(
              selectedIndex: _selectedIndex,
              isVibrationEnabled: _isVibrationEnabled,
              onTap: (index) {
                if (index == 3) {
                  _toggleVibration();
                } else {
                  if (index == 2) _loadRouteBookmarks();
                  setState(() => _selectedIndex = index);
                }
              },
            )
          : null,
    );
  }
}

class _AnimatedBottomNav extends StatelessWidget {
  const _AnimatedBottomNav({
    required this.selectedIndex,
    required this.isVibrationEnabled,
    required this.onTap,
  });

  final int selectedIndex;
  final bool isVibrationEnabled;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFF),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.10), width: 1),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 6,
            vertical: bottomPadding > 0 ? 6 : 10,
          ),
          child: Row(
            children: [
              _NavItem(
                icon: Icons.tune_rounded,
                label: '설정',
                isSelected: selectedIndex == 0,
                onTap: () => onTap(0),
              ),
              _NavItem(
                icon: Icons.near_me_rounded,
                label: '홈',
                isSelected: selectedIndex == 1,
                onTap: () => onTap(1),
                isCenter: true,
              ),
              _NavItem(
                icon: Icons.star_rounded,
                label: '즐겨찾기',
                isSelected: selectedIndex == 2,
                onTap: () => onTap(2),
              ),
              _NavItem(
                icon: isVibrationEnabled
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_off_rounded,
                label: isVibrationEnabled ? '진동' : '무음',
                isSelected: false,
                onTap: () => onTap(3),
                activeColor: isVibrationEnabled
                    ? AppColors.success
                    : AppColors.mutedLight,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.isCenter = false,
    this.activeColor,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final bool isCenter;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final selectedColor = activeColor ?? AppColors.primary;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 8),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: isSelected
              ? BoxDecoration(
                  color: selectedColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(20),
                )
              : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: isSelected ? 1.15 : 1.0,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutBack,
                child: Icon(
                  icon,
                  size: isCenter ? 26 : 24,
                  color: isSelected ? selectedColor : AppColors.mutedLight,
                ),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 200),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                  color: isSelected ? selectedColor : AppColors.mutedLight,
                ),
                child: Text(label),
              ),
              // 선택 인디케이터 점
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.only(top: 3),
                width: isSelected ? 5 : 0,
                height: isSelected ? 5 : 0,
                decoration: BoxDecoration(
                  color: selectedColor,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 진동 알림 끄기 다이얼로그 (흔들림 애니메이션 포함) ──
class _VibrationOffDialog extends StatefulWidget {
  const _VibrationOffDialog();

  @override
  State<_VibrationOffDialog> createState() => _VibrationOffDialogState();
}

class _VibrationOffDialogState extends State<_VibrationOffDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnim;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _shakeAnim = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: -8), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -8, end: 8), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 8, end: -6), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -6, end: 4), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 4, end: 0), weight: 1),
    ]).animate(CurvedAnimation(parent: _shakeController, curve: Curves.easeOut));
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted) _shakeController.forward();
    });
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 흔들리는 아이콘
            AnimatedBuilder(
              animation: _shakeAnim,
              builder: (context, child) => Transform.translate(
                offset: Offset(_shakeAnim.value, 0),
                child: child,
              ),
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  gradient: AppGradients.orange,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: AppColors.orange.withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 6)),
                  ],
                ),
                child: const Icon(Icons.vibration_rounded, color: Colors.white, size: 32),
              ),
            ),
            const SizedBox(height: 18),
            const Text('진동 알림을 끌까요?', style: AppTextStyles.title20Bold, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            RichText(
              textAlign: TextAlign.center,
              text: TextSpan(
                style: AppTextStyles.muted13.copyWith(height: 1.5),
                children: [
                  const TextSpan(text: '진동이 꺼지면 '),
                  TextSpan(text: '하차 알림이 울리지 않습니다', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700)),
                  const TextSpan(text: '\n(팝업 알림은 정상 작동합니다)'),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.muted,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: AppColors.inputBorder),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('취소', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: AppGradients.rose,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [BoxShadow(color: AppColors.rose.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 3))],
                    ),
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent, shadowColor: Colors.transparent,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('끄기', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
