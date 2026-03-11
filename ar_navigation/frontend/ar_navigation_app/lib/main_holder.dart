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
  int _selectedIndex = 2; // 초기값 Home (세 번째 탭)
  bool _isVibrationEnabled = true;

  String _destinationLabel = '';
  Position? _destinationPosition;

  @override
  void initState() {
    super.initState();
    _loadVibrationSetting();
  }

  Future<void> _loadVibrationSetting() async {
    final enabled = await AppSettingsStorage.getVibrationEnabled();
    if (!mounted) {
      return;
    }
    setState(() => _isVibrationEnabled = enabled);
  }

  Future<void> _toggleVibrationFromNav() async {
    final nextValue = !_isVibrationEnabled;
    setState(() => _isVibrationEnabled = nextValue);
    await AppSettingsStorage.setVibrationEnabled(nextValue);

    // ON 전환 시 테스트 진동을 한 번 울려 사용자 체감을 즉시 제공.
    if (nextValue) {
      try {
        final hasVibrator = await Vibration.hasVibrator();
        if (hasVibrator) {
          await Vibration.vibrate(duration: 100);
        }
      } catch (_) {
        // Unsupported device/platform: skip test vibration silently.
      }
    }

    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(nextValue ? '진동이 켜졌습니다.' : '진동이 꺼졌습니다.')),
    );
  }

  // 목적지 정보 업데이트 함수
  void _updateDestination(String label, Position? position) {
    setState(() {
      _destinationLabel = label;
      _destinationPosition = position;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack은 모든 자식 위젯을 유지하지만, 
      // 현재 index에 해당하는 위젯만 보여줍니다.
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          const _SimplePage(title: 'AR 목적지'),
          const SettingsPage(),
          HomePage(onDestinationChanged: _updateDestination),
          // 핵심: 현재 선택된 인덱스가 3일 때만 isActive를 true로 보냅니다.
          OutdoorArScreen(
            destination: _destinationLabel,
            destinationPosition: _destinationPosition,
            isActive: _selectedIndex == 3, 
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: AppDecorations.topRoundedNav,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: BottomNavigationBar(
            currentIndex: _selectedIndex,
            onTap: (index) {
              if (index == 4) {
                _toggleVibrationFromNav();
                return;
              }
              setState(() {
                _selectedIndex = index;
              });
            },
            type: BottomNavigationBarType.fixed,
            backgroundColor: Colors.white,
            selectedItemColor: AppColors.primary,
            unselectedItemColor: AppColors.muted,
            selectedLabelStyle: AppTextStyles.navSelected,
            unselectedLabelStyle: AppTextStyles.navUnselected,
            items: [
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
              BottomNavigationBarItem(
                icon: Icon(
                  _isVibrationEnabled
                      ? Icons.vibration_rounded
                      : Icons.do_not_disturb_on_rounded,
                ),
                activeIcon: Icon(
                  _isVibrationEnabled
                      ? Icons.vibration_rounded
                      : Icons.do_not_disturb_on_rounded,
                ),
                label: _isVibrationEnabled ? '진동 ON' : '진동 OFF',
              ),
            ],
          ),
        ),
      ),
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