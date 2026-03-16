import 'package:flutter/material.dart';
import 'package:vibration/vibration.dart';
import '../../app_settings.dart';
import '../../css_style.dart';
import '../../router.dart';

/// 하차 알림 화면
/// 목적지 도착 시 진동 알림과 함께 하차 여부를 확인합니다.
class AlightingNotificationScreen extends StatefulWidget {
  final String destination; // 목적지 역 이름

  const AlightingNotificationScreen({
    super.key, 
    this.destination = "잠실역",
  });

  @override
  State<AlightingNotificationScreen> createState() => _AlightingNotificationScreenState();
}

class _AlightingNotificationScreenState extends State<AlightingNotificationScreen> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  bool _isVibrationEnabled = true;

  @override
  void initState() {
    super.initState();
    _checkVibrationAndTrigger(); // 설정 확인 후 진동 시작
    
    // 알림 아이콘 애니메이션 설정
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
    
    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  /// 설정된 진동 여부를 확인하고 진동을 발생시킵니다.
  Future<void> _checkVibrationAndTrigger() async {
    _isVibrationEnabled = await AppSettingsStorage.getVibrationEnabled();
    if (_isVibrationEnabled) {
      await _triggerVibration();
    }
  }

  /// 기기 진동 발생 로직
  Future<void> _triggerVibration() async {
    if (await Vibration.hasVibrator() ?? false) {
      Vibration.vibrate(pattern: [500, 1000, 500, 1000]);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    if (_isVibrationEnabled) {
      Vibration.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A1A),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ScaleTransition(
                  scale: _scaleAnimation,
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.directions_subway_filled_rounded, color: AppColors.primary, size: 70),
                  ),
                ),
                const SizedBox(height: 40),
                Text(
                  "'${widget.destination}'에 도착했습니다.",
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                const Text(
                  "지금 하차하셨나요?",
                  style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 60),
                
                Row(
                  children: [
                    // 취소 버튼: 이전 상태(열차 위치 추적) 화면으로 복귀
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Vibration.cancel();
                          Navigator.pop(context);
                        },
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.white24, width: 2),
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: const Text("아니오", style: TextStyle(color: Colors.white70, fontSize: 18, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 16),
                    // 확인 버튼: 실내 모드(출구 안내)로 전환
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          Vibration.cancel();
                          Navigator.pushReplacementNamed(
                            context, 
                            Routes.loadingIndoor,
                            arguments: {
                              'message': "출구 및 환승 안내 모드로 전환 중...",
                              'entranceName': "${widget.destination} 하차 완료",
                              'mode': 'exit_transfer',
                            }
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: const Text("하차", style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 30),
                const Text("안전한 하차를 위해 발 빠짐에 주의하세요.", style: TextStyle(color: Colors.white38, fontSize: 13)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}