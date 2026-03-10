import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'css_style.dart';
import 'router.dart'; 
import 'main_holder.dart'; // 메인 화면 임포트

class PermissionScreen extends StatelessWidget {
  const PermissionScreen({super.key});

  // 권한 요청 및 화면 전환 로직
  Future<void> _handlePermissions(BuildContext context) async {
    // 1. 카메라 및 위치 권한 요청
    Map<Permission, PermissionStatus> statuses = await [
      Permission.camera,
      Permission.location,
    ].request();

    // 2. 모든 권한이 허용되었는지 확인
    bool isCameraGranted = statuses[Permission.camera]!.isGranted;
    bool isLocationGranted = statuses[Permission.location]!.isGranted;

    if (isCameraGranted && isLocationGranted) {
      // 3. 승인 완료 시 메인 화면(MainHolder)으로 이동
      // pushReplacement를 사용하여 이전 권한 화면을 스택에서 제거합니다.
      if (context.mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const MainHolder()),
        );
      }
    } else {
      // 4. 거부 시 안내 팝업 (설정창 유도 가능)
      if (context.mounted) {
        _showPermissionDeniedDialog(context);
      }
    }
  }

  void _showPermissionDeniedDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("권한 필요"),
        content: const Text("앱 기능을 이용하려면 카메라와 위치 권한이 필요합니다. 설정에서 허용해 주세요."),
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
      body: Stack(
        children: [
          // 배경: 블러 처리된 가상 지도 레이아웃
          Positioned.fill(
            child: Image.network(
              'https://images.unsplash.com/photo-1526778548025-fa2f459cd5c1?q=80&w=2000',
              fit: BoxFit.cover,
            ),
          ),
          BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(color: Colors.black.withOpacity(0.2)),
          ),
          // 중앙 권한 카드
          Center(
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
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton(
                      onPressed: () => _handlePermissions(context),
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
