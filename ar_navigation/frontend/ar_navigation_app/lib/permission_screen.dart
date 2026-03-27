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
      final userWants = await _showOverlayPermissionDialog(context);
      if (userWants && mounted) {
        _pendingGoMain = true;
        await OverlayNavigationService.requestPermission();
        if (_pendingGoMain && mounted) {
          return;
        }
      }
    }

    // 오버레이 권한은 선택사항이므로 메인으로 진행
    _isHandlingPermission = false;
    await _markApprovedAndGoMain();
  }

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
            onPressed: () => openAppSettings(),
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
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0xFF1E3A5F).withValues(alpha: 0.35),
                      const Color(0xFF0F172A).withValues(alpha: 0.25),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.88,
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(32),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E293B).withValues(alpha: 0.16),
                        blurRadius: 40,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 앱 아이콘
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.3),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: const Icon(Icons.near_me_rounded, color: Colors.white, size: 28),
                      ),
                      const SizedBox(height: 16),
                      const Text("권한 안내", style: AppTextStyles.title20Bold),
                      const SizedBox(height: 4),
                      Text(
                        "원활한 서비스를 위해 권한을 허용해 주세요",
                        style: AppTextStyles.muted13,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      _buildPermissionItem(
                        Icons.camera_alt_rounded,
                        const [Color(0xFF3B82F6), Color(0xFF2563EB)],
                        "카메라",
                        "AR 길 안내 및 주변 인식",
                      ),
                      _buildPermissionItem(
                        Icons.location_on_rounded,
                        const [Color(0xFF10B981), Color(0xFF059669)],
                        "위치",
                        "현재 위치 실시간 경로 안내",
                      ),
                      _buildPermissionItem(
                        Icons.notifications_rounded,
                        const [Color(0xFFF59E0B), Color(0xFFD97706)],
                        "알림",
                        "경로 이탈 및 하차 알림 제공",
                      ),
                      _buildPermissionItem(
                        Icons.sync_rounded,
                        const [Color(0xFF8B5CF6), Color(0xFF7C3AED)],
                        "백그라운드",
                        "화면이 꺼져도 위치 추적 유지",
                      ),
                      _buildPermissionItem(
                        Icons.picture_in_picture_alt_rounded,
                        const [Color(0xFFEC4899), Color(0xFFDB2777)],
                        "다른 앱 위에 표시",
                        "백그라운드에서 미니 네비게이션",
                        isLast: true,
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton(
                          onPressed: () => _handlePermissions(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: Ink(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                              ),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.3),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Container(
                              alignment: Alignment.center,
                              child: const Text(
                                "확인 및 시작",
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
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

  Widget _buildPermissionItem(
    IconData icon,
    List<Color> gradient,
    String title,
    String sub, {
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: gradient),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.body15Bold),
                const SizedBox(height: 1),
                Text(sub, style: AppTextStyles.muted13),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
