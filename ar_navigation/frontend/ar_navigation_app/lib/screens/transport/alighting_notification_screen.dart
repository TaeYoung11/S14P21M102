import 'package:flutter/material.dart';
import 'package:vibration/vibration.dart';
import '../../css_style.dart';
import '../../router.dart';

class AlightingNotificationScreen extends StatefulWidget {
  final String destination;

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

  @override
  void initState() {
    super.initState();
    _triggerVibration();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
    
    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  Future<void> _triggerVibration() async {
    if (await Vibration.hasVibrator() ?? false) {
      Vibration.vibrate(pattern: [500, 1000, 500, 1000]);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    Vibration.cancel();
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
                
                // 버튼 영역
                Row(
                  children: [
                    // 아니오 버튼: 다시 열차 상태 화면으로 (다음 역 안내 모드)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Vibration.cancel();
                          Navigator.pop(context); // 이전 상태 화면으로 복귀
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
                    // 하차 버튼: 실내 AR (출구/환승 안내)로 이동
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          Vibration.cancel();
                          // 실내 AR 화면으로 이동하되, '출구 안내' 모드로 설정
                          Navigator.pushReplacementNamed(
                            context, 
                            Routes.loadingIndoor,
                            arguments: {
                              'message': "출구 및 환승 안내 모드로 전환 중...",
                              'entranceName': "${widget.destination} 하차 완료",
                              'mode': 'exit_transfer', // 특별 모드 전달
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
