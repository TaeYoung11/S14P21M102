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
      // 진동을 끌 때만 경고 다이얼로그를 보여줍니다.
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('진동 알림 끄기'),
          content: const Text(
            '진동이 꺼질 시 하차 진동 알림이 울리지 않습니다.\n(팝업 알림은 나옵니다)',
            style: TextStyle(height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(
                '알림 끄기',
                style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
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
      } catch (_) {
        // 미지원 기기: 무시
      }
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
    if (exists) {
      return false;
    }

    final next = <RouteBookmark>[route, ..._favoriteRoutes]
        .take(kMaxFavoriteRoutes)
        .toList(growable: false);
    await AppSettingsStorage.setFavoriteRoutes(next);

    if (!mounted) {
      return true;
    }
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
      resizeToAvoidBottomInset: false, // 키보드 등장 시 지도가 밀리는 현상 방지
      body: IndexedStack(
        // 탭 전환 시 각 화면 상태 유지(WebView 재생성 방지).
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
          ? _FloatingBottomNav(
              selectedIndex: _selectedIndex,
              isVibrationEnabled: _isVibrationEnabled,
              onTap: (index) {
                if (index == 3) {
                  _toggleVibration();
                } else {
                  if (index == 2) {
                    _loadRouteBookmarks();
                  }
                  setState(() => _selectedIndex = index);
                }
              },
            )
          : null,
    );
  }
}

class _FloatingBottomNav extends StatelessWidget {
  const _FloatingBottomNav({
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
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF64748B).withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            top: 6,
            bottom: bottomPadding > 0 ? 0 : 8,
          ),
          child: Row(
            children: [
              _NavItem(
                icon: Icons.settings_rounded,
                label: '설정',
                isSelected: selectedIndex == 0,
                onTap: () => onTap(0),
              ),
              _NavItem(
                icon: Icons.explore_rounded,
                label: '홈',
                isSelected: selectedIndex == 1,
                onTap: () => onTap(1),
                isCenter: true,
              ),
              _NavItem(
                icon: Icons.bookmark_rounded,
                label: '즐겨찾기',
                isSelected: selectedIndex == 2,
                onTap: () => onTap(2),
              ),
              _NavItem(
                icon: isVibrationEnabled
                    ? Icons.vibration_rounded
                    : Icons.phone_disabled_rounded,
                label: isVibrationEnabled ? '진동 ON' : '진동 OFF',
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
    final color = isSelected
        ? (activeColor ?? AppColors.primary)
        : (activeColor ?? AppColors.mutedLight);

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: isSelected
                  ? BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                    )
                  : null,
              child: Icon(
                icon,
                size: isCenter ? 26 : 24,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: color,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
