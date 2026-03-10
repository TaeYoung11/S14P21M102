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
  const MainHolder({super.key});

  @override
  State<MainHolder> createState() => _MainHolderState();
}

class _MainHolderState extends State<MainHolder> {
  int _selectedIndex = 2; // 초기값 Home

  String _destinationLabel = '';
  Position? _destinationPosition;

  void _updateDestination(String label, Position? position) {
    setState(() {
      _destinationLabel = label;
      _destinationPosition = position;
    });
  }

  // 탭바 index와 매핑되는 화면 목록 - build에서 생성
  List<Widget> get _screens => [
        const _SimplePage(title: 'AR 목적지'),
        const _SimplePage(title: '설정'),
        HomePage(onDestinationChanged: _updateDestination),
        OutdoorArScreen(
            destination: _destinationLabel,
            destinationPosition: _destinationPosition),
      ];

  @override
  Widget build(BuildContext context) {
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
