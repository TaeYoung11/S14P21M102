import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'css_style.dart';
import 'main_holder.dart'; // 메인 화면 임포트
import 'services/overlay_navigation_service.dart';

class PermissionScreen extends StatefulWidget {
  const PermissionScreen({super.key});

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen>
    with WidgetsBindingObserver {
  static const String _permissionApprovedKey = 'permission_approved_once';
  bool _isHandlingPermission = false;
  // 오버레이 설정 화면에서 돌아온 후 메인으로 진행해야 하는지 여부
  bool _pendingGoMain = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncPermissionState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 오버레이 설정 화면에서 돌아온 경우 메인으로 이동
      if (_pendingGoMain) {
        _pendingGoMain = false;
        _isHandlingPermission = false;
        _markApprovedAndGoMain();
        return;
      }
      _syncPermissionState();
    }
  }

  Future<void> _syncPermissionState() async {
    if (_isHandlingPermission) return;
    final granted = await _areRequiredPermissionsGranted();
    if (!granted || !mounted) return;
    await _markApprovedAndGoMain();
  }

  Future<bool> _areRequiredPermissionsGranted() async {
    final cameraGranted = await Permission.camera.isGranted;
    final geoPermission = await Geolocator.checkPermission();
    final locationGranted = geoPermission == LocationPermission.always ||
        geoPermission == LocationPermission.whileInUse;
    // 알림 권한과 백그라운드 위치 권한은 권장 사항이지만,
    // 최소한 카메라와 일반 위치 권한이 있어야 메인으로 진입하게 한다.
    return cameraGranted && locationGranted;
  }

  Future<void> _markApprovedAndGoMain() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_permissionApprovedKey, true);

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const MainHolder()),
    );
  }

  // 권한 요청 및 화면 전환 로직
  Future<void> _handlePermissions() async {
    if (_isHandlingPermission) {
      return;
    }
    _isHandlingPermission = true;

    // 카메라, 위치, 알림 권한 요청
    final statuses = await [
      Permission.camera,
      Permission.location,
      Permission.notification,
    ].request();

    // Android 기기마다 Permission.location 결과가 다르게 보고될 수 있어
    // geolocator의 실제 위치 권한 상태를 함께 확인한다.
    var geoPermission = await Geolocator.checkPermission();
    if (geoPermission == LocationPermission.denied) {
      geoPermission = await Geolocator.requestPermission();
    }

    // 백그라운드 위치 권한 요청 (선택 사항)
    if (geoPermission == LocationPermission.whileInUse) {
      await Permission.locationAlways.request();
      geoPermission = await Geolocator.checkPermission();
    }

    final isCameraGranted = statuses[Permission.camera]?.isGranted ?? false;
    final isLocationGranted = geoPermission == LocationPermission.always ||
        geoPermission == LocationPermission.whileInUse;

    if (!isCameraGranted || !isLocationGranted) {
      _isHandlingPermission = false;
      if (mounted) {
        _showPermissionDeniedDialog(context);
      }
      return;
    }

    // 필수 권한 통과 → 오버레이 권한 확인 후 처리
    final overlayGranted = await OverlayNavigationService.isPermissionGranted();
    if (!overlayGranted) {
      if (!mounted) return;
      // 오버레이 권한 안내 다이얼로그 표시
      final userWants = await _showOverlayPermissionDialog(context);
      if (userWants && mounted) {
        // 시스템 설정으로 이동 → 돌아오면 메인으로 진행
        _pendingGoMain = true;
        await OverlayNavigationService.requestPermission();
        // requestPermission이 즉시 리턴하는 기기도 있으므로 대비
        if (_pendingGoMain && mounted) {
          // 아직 resumed 콜백이 안 왔으면 여기서 대기 (resumed에서 처리)
          return;
        }
      }
    }

    // 오버레이 권한은 선택사항이므로 메인으로 진행
    _isHandlingPermission = false;
    await _markApprovedAndGoMain();
  }

  /// 오버레이 권한 안내 다이얼로그 — 허용/건너뛰기 선택
  Future<bool> _showOverlayPermissionDialog(BuildContext context) async {
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.picture_in_picture_alt,
                    color: AppColors.primaryBlue, size: 24),
                SizedBox(width: 8),
                Text("다른 앱 위에 표시", style: TextStyle(fontSize: 17)),
              ],
            ),
            content: const Text(
              "백그라운드에서 미니 네비게이션을 표시하려면\n"
              "'다른 앱 위에 표시' 권한이 필요합니다.\n\n"
              "설정 화면에서 '나어디가' 앱을 허용해 주세요.",
              style: TextStyle(fontSize: 14, height: 1.5),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text("나중에"),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryBlue,
                  foregroundColor: Colors.white,
                ),
                child: const Text("설정으로 이동"),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _showPermissionDeniedDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("권한 필요"),
        content: const Text("앱 기능을 이용하려면 카메라, 위치, 알림 권한이 필요합니다. 설정에서 허용해 주세요."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("취소"),
          ),
          TextButton(
            onPressed: () => openAppSettings(), // 시스템 설정창 열기
            child: const Text("설정으로 이동"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: MainHolder.preview(),
            ),
          ),
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
              child: Container(color: Colors.black.withValues(alpha: 0.2)),
            ),
          ),
          SafeArea(
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.85,
                  padding: const EdgeInsets.all(24),
                  decoration: AppDecorations.permissionCard,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text("권한 안내", style: AppTextStyles.title20Bold),
                      const SizedBox(height: 20),
                      _buildIconTile(
                        Icons.camera_alt_outlined,
                        "카메라",
                        "AR 길 안내 및 주변 인식",
                      ),
                      const SizedBox(height: 12),
                      _buildIconTile(
                        Icons.location_on_outlined,
                        "위치",
                        "현재 위치 실시간 경로 안내",
                      ),
                      const SizedBox(height: 12),
                      _buildIconTile(
                        Icons.notifications_none_outlined,
                        "알림",
                        "경로 이탈 및 하차 알림 제공",
                      ),
                      const SizedBox(height: 12),
                      _buildIconTile(
                        Icons.history_toggle_off_outlined,
                        "백그라운드",
                        "화면이 꺼져도 위치 추적 유지",
                      ),
                      const SizedBox(height: 12),
                      _buildIconTile(
                        Icons.picture_in_picture_alt_outlined,
                        "다른 앱 위에 표시",
                        "백그라운드에서 미니 네비게이션 표시",
                      ),
                      const SizedBox(height: 32),
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton(
                          onPressed: () => _handlePermissions(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryBlue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            "확인 및 시작",
                            style: AppTextStyles.white16,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIconTile(IconData icon, String title, String sub) {
    return Row(
      children: [
        Icon(icon, color: AppColors.primaryBlue, size: 28),
        const SizedBox(width: 16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTextStyles.body15Bold),
            Text(sub, style: AppTextStyles.muted13),
          ],
        ),
      ],
    );
  }
}
