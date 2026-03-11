import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:vibration/vibration.dart';

import 'app_settings.dart';
import 'css_style.dart';
import 'screens/ar/outdoor_ar_screen.dart';
import 'screens/home/home_page.dart';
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
  int _selectedIndex = 2; // 초기값: Home (IndexedStack index 2)
  bool _isVibrationEnabled = true;
  bool _showBottomNav = true; // NAV바 표시 여부 제어

  String _destinationLabel = '';
  Position? _destinationPosition;

  @override
  void initState() {
    super.initState();
    _loadVibrationSetting();
  }

  Future<void> _loadVibrationSetting() async {
    final enabled = await AppSettingsStorage.getVibrationEnabled();
    if (!mounted) return;
    setState(() => _isVibrationEnabled = enabled);
  }

  Future<void> _toggleVibration() async {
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

    if (!mounted) return;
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
      body: SafeArea(
        bottom: true,
        child: IndexedStack(
          index: _selectedIndex,
          children: [
            const _SimplePage(title: 'AR 목적지'),
            const SettingsPage(),
            HomePage(
              onDestinationChanged: _updateDestination,
              onShowBottomNav: _setShowBottomNav,
            ),
            OutdoorArScreen(
              destination: _destinationLabel,
              destinationPosition: _destinationPosition,
              isActive: _selectedIndex == 3,
            ),
          ],
        ),
      ),
      bottomNavigationBar: _showBottomNav && _selectedIndex != 0 && _selectedIndex != 3 ? BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: _selectedIndex,
        onTap: (index) {
          if (index == 4) {
            // 진동 토글 탭
            _toggleVibration();
          } else {
            setState(() => _selectedIndex = index);
          }
        },
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.location_on_rounded),
            label: 'AR 목적지',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.settings_rounded),
            label: '설정',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.home_rounded),
            label: '홈',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.view_in_ar_rounded),
            label: 'AR 탐색',
          ),
          BottomNavigationBarItem(
            icon: Icon(
              _isVibrationEnabled
                  ? Icons.vibration_rounded
                  : Icons.phone_disabled_rounded,
            ),
            label: _isVibrationEnabled ? '진동 ON' : '진동 OFF',
          ),
        ],
      ) : null,
    );
  }
}

// -----------------------------------------------------------------
// 미구현 탭 임시 화면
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