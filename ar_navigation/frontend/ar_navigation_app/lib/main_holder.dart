import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'css_style.dart';
import 'screens/ar/outdoor_ar_screen.dart';
import 'screens/home/home_page.dart';
import 'screens/settings/settings_page.dart';

// -----------------------------------------------------------------
// 1. 메인 화면 틀 (하단 탭바 및 화면 전환)
// -----------------------------------------------------------------
class MainHolder extends StatefulWidget {
  final bool isPreview;

  const MainHolder({super.key}) : isPreview = false;

  const MainHolder.preview({super.key}) : isPreview = true;

  @override
  State<MainHolder> createState() => _MainHolderState();
}

class _MainHolderState extends State<MainHolder> {
  int _selectedIndex = 2; // 초기값 Home

  String _destinationLabel = '';
  Position? _destinationPosition;
  final Map<int, Widget> _screenCache = {};

  void _updateDestination(String label, Position? position) {
    setState(() {
      _destinationLabel = label;
      _destinationPosition = position;
    });
  }

  Widget _buildScreen(int index) {
    if (widget.isPreview) {
      switch (index) {
        case 0:
          return const _SimplePage(title: 'AR 목적지');
        case 1:
          return const _SimplePage(title: '설정');
        case 2:
          return const _SimplePage(title: 'Home');
        case 3:
          return const _SimplePage(title: 'AR 둘러보기');
        default:
          return const SizedBox.shrink();
      }
    }

    switch (index) {
      case 0:
        return const _SimplePage(title: 'AR 목적지');
      case 1:
        return const SettingsPage();
      case 2:
        return HomePage(onDestinationChanged: _updateDestination);
      case 3:
        return OutdoorArScreen(
          destination: _destinationLabel,
          destinationPosition: _destinationPosition,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  List<Widget> get _screens => List<Widget>.generate(
        4,
        (index) => _screenCache[index] ?? const SizedBox.shrink(),
      );

  @override
  Widget build(BuildContext context) {
    _screenCache[_selectedIndex] ??= _buildScreen(_selectedIndex);

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: _screens),
      bottomNavigationBar: Container(
        decoration: AppDecorations.topRoundedNav,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: BottomNavigationBar(
            currentIndex: _selectedIndex,
            onTap: (index) => setState(() => _selectedIndex = index),
            type: BottomNavigationBarType.fixed,
            backgroundColor: Colors.white,
            selectedItemColor: AppColors.primary,
            unselectedItemColor: AppColors.muted,
            selectedLabelStyle: AppTextStyles.navSelected,
            unselectedLabelStyle: AppTextStyles.navUnselected,
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.place_outlined),
                activeIcon: Icon(Icons.place),
                label: 'AR 목적지',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.settings_outlined),
                activeIcon: Icon(Icons.settings),
                label: '설정',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.home_outlined),
                activeIcon: Icon(Icons.home),
                label: 'Home',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.view_in_ar_outlined),
                activeIcon: Icon(Icons.view_in_ar),
                label: 'AR 둘러보기',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------
// 2. 미구현 탭 임시 화면
// -----------------------------------------------------------------
class _SimplePage extends StatelessWidget {
  const _SimplePage({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.scaffoldBg,
      child: Center(
        child: Text(
          title,
          style: AppTextStyles.body15Bold.copyWith(color: AppColors.primary),
        ),
      ),
    );
  }
}
