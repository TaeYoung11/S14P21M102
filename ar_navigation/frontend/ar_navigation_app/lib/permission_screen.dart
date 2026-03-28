import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'css_style.dart';
import 'main_holder.dart';
// [주석] 다른 앱 위에 표시 기능 현재 미사용
// import 'services/overlay_navigation_service.dart';

class PermissionScreen extends StatefulWidget {
  const PermissionScreen({super.key});

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const String _permissionApprovedKey = 'permission_approved_once';
  bool _isHandlingPermission = false;
  bool _pendingGoMain = false;
  late final AnimationController _entryController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    _syncPermissionState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _entryController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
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
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const MainHolder()));
  }

  Future<void> _handlePermissions() async {
    if (_isHandlingPermission) return;
    _isHandlingPermission = true;

    final statuses = await [Permission.camera, Permission.location, Permission.notification].request();
    var geoPermission = await Geolocator.checkPermission();
    if (geoPermission == LocationPermission.denied) {
      geoPermission = await Geolocator.requestPermission();
    }
    if (geoPermission == LocationPermission.whileInUse) {
      await Permission.locationAlways.request();
      geoPermission = await Geolocator.checkPermission();
    }

    final isCameraGranted = statuses[Permission.camera]?.isGranted ?? false;
    final isLocationGranted = geoPermission == LocationPermission.always || geoPermission == LocationPermission.whileInUse;

    if (!isCameraGranted || !isLocationGranted) {
      _isHandlingPermission = false;
      if (mounted) _showPermissionDeniedDialog(context);
      return;
    }

    // [주석] 다른 앱 위에 표시 기능 현재 미사용
    // final overlayGranted = await OverlayNavigationService.isPermissionGranted();
    // if (!overlayGranted) {
    //   if (!mounted) return;
    //   final userWants = await _showOverlayPermissionDialog(context);
    //   if (userWants && mounted) {
    //     _pendingGoMain = true;
    //     await OverlayNavigationService.requestPermission();
    //     if (_pendingGoMain && mounted) return;
    //   }
    // }

    _isHandlingPermission = false;
    await _markApprovedAndGoMain();
  }

  // [주석] 다른 앱 위에 표시 기능 현재 미사용
  // Future<bool> _showOverlayPermissionDialog(BuildContext context) async {
  //   return await showDialog<bool>(
  //         context: context,
  //         barrierDismissible: false,
  //         builder: (context) => AlertDialog(
  //           title: const Row(
  //             children: [
  //               Icon(Icons.picture_in_picture_alt, color: AppColors.primaryBlue, size: 24),
  //               SizedBox(width: 8),
  //               Text("다른 앱 위에 표시", style: TextStyle(fontSize: 17)),
  //             ],
  //           ),
  //           content: const Text(
  //             "백그라운드에서 미니 네비게이션을 표시하려면\n'다른 앱 위에 표시' 권한이 필요합니다.\n\n설정 화면에서 '나어디가' 앱을 허용해 주세요.",
  //             style: TextStyle(fontSize: 14, height: 1.5),
  //           ),
  //           actions: [
  //             TextButton(onPressed: () => Navigator.pop(context, false), child: const Text("나중에")),
  //             ElevatedButton(
  //               onPressed: () => Navigator.pop(context, true),
  //               style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryBlue, foregroundColor: Colors.white),
  //               child: const Text("설정으로 이동"),
  //             ),
  //           ],
  //         ),
  //       ) ?? false;
  // }

  void _showPermissionDeniedDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("권한 필요"),
        content: const Text("앱 기능을 이용하려면 카메라, 위치, 알림 권한이 필요합니다. 설정에서 허용해 주세요."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("취소")),
          TextButton(onPressed: () => openAppSettings(), child: const Text("설정으로 이동")),
        ],
      ),
    );
  }

  Widget _animatedEntry(int index, Widget child) {
    final delay = (index * 0.07).clamp(0.0, 0.6);
    final end = (delay + 0.45).clamp(0.0, 1.0);
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryController, curve: Interval(delay, end, curve: Curves.easeOutCubic)),
      ),
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _entryController, curve: Interval(delay, end, curve: Curves.easeOut)),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: IgnorePointer(child: MainHolder.preview())),
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0xFF312E81).withValues(alpha: 0.40),
                      const Color(0xFF0F172A).withValues(alpha: 0.30),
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
                  width: MediaQuery.of(context).size.width * 0.90,
                  padding: const EdgeInsets.all(30),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(36),
                    boxShadow: [
                      BoxShadow(color: const Color(0xFF1E293B).withValues(alpha: 0.18), blurRadius: 48, offset: const Offset(0, 16)),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _animatedEntry(0, Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          gradient: AppGradients.primary,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 20, offset: const Offset(0, 8))],
                        ),
                        child: const Icon(Icons.near_me_rounded, color: Colors.white, size: 32),
                      )),
                      const SizedBox(height: 18),
                      _animatedEntry(1, const Text("권한 안내", style: AppTextStyles.title24Bold)),
                      const SizedBox(height: 6),
                      _animatedEntry(2, Text("원활한 서비스를 위해 권한을 허용해 주세요", style: AppTextStyles.muted14, textAlign: TextAlign.center)),
                      const SizedBox(height: 28),
                      // 필수 권한
                      _animatedEntry(3, _buildPermItem(Icons.camera_alt_rounded, AppGradients.primary, "카메라", "AR 길 안내 및 주변 인식", tag: "필수")),
                      _animatedEntry(4, _buildPermItem(Icons.location_on_rounded, AppGradients.emerald, "위치", "현재 위치 실시간 경로 안내", tag: "필수")),
                      _animatedEntry(5, _buildPermItem(Icons.sync_rounded, AppGradients.violet, "백그라운드", "화면이 꺼져도 위치 추적 유지", tag: "필수")),
                      // 선택 권한
                      _animatedEntry(6, _buildPermItem(Icons.notifications_rounded, AppGradients.orange, "알림", "경로 이탈 및 하차 알림 제공", tag: "선택", isLast: true)),
                      // [주석] 다른 앱 위에 표시 기능 현재 미사용
                      // _animatedEntry(7, _buildPermItem(Icons.picture_in_picture_alt_rounded, AppGradients.rose, "다른 앱 위에 표시", "백그라운드에서 미니 네비게이션", isLast: true, tag: "선택")),
                      const SizedBox(height: 24),
                      _animatedEntry(8, SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton(
                          onPressed: () => _handlePermissions(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          child: Ink(
                            decoration: BoxDecoration(
                              gradient: AppGradients.primary,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 12, offset: const Offset(0, 5))],
                            ),
                            child: Container(
                              alignment: Alignment.center,
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                                  SizedBox(width: 8),
                                  Text("확인 및 시작", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )),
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

  Widget _buildPermItem(IconData icon, LinearGradient gradient, String title, String sub, {bool isLast = false, String? tag}) {
    final isRequired = tag == '필수';
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.inputBg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(13)),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(title, style: AppTextStyles.body15Bold),
                      if (tag != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: (isRequired ? AppColors.danger : AppColors.primary).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: isRequired ? AppColors.danger : AppColors.primary),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(sub, style: AppTextStyles.muted13),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
