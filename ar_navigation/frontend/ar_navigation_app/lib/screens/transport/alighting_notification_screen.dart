import 'package:flutter/material.dart';
import 'package:vibration/vibration.dart';
import '../../app_settings.dart';
import '../../css_style.dart';
import '../../router.dart';
import '../../route_flow/route_manager.dart';
import '../../utils/foreground_util.dart';
import '../../utils/vibration_util.dart';
import '../ar/models/route_step.dart';
import '../ar/models/transport_type.dart';

/// 하차 알림 화면
/// 목적지 도착 시 진동 알림과 함께 하차 여부를 확인합니다.
class AlightingNotificationScreen extends StatefulWidget {
  final String destination; // 목적지 역 이름
  final TransportType transportType;
  final RouteStep? routeStep; // 이동 수단(버스/지하철)

  const AlightingNotificationScreen({
    super.key,
    this.destination = "잠실역",
    this.transportType = TransportType.subway,
    this.routeStep,
  });

  @override
  State<AlightingNotificationScreen> createState() =>
      _AlightingNotificationScreenState();
}

class _AlightingNotificationScreenState
    extends State<AlightingNotificationScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  bool _isVibrationEnabled = true;

  @override
  void initState() {
    super.initState();
    ForegroundUtil.dismissAlightingAlarm(); // 알람 알림 해제
    _checkVibrationAndTrigger(); // 설정 확인 후 진동 시작

    // 알림 아이콘 애니메이션 설정
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(
      begin: 1.0,
      end: 1.1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  /// 설정된 진동 여부를 확인하고 진동을 발생시킵니다.
  /// RidingScreen에서 이미 진동이 발생한 경우(백그라운드 대응) 중복 실행하지 않습니다.
  Future<void> _checkVibrationAndTrigger() async {
    final rm = RouteManager.instance;
    if (rm.arrivalVibrationFired) {
      rm.clearArrivalVibrationFired();
      _isVibrationEnabled = await AppSettingsStorage.getVibrationEnabled();
      return;
    }
    _isVibrationEnabled = await AppSettingsStorage.getVibrationEnabled();
    if (_isVibrationEnabled) {
      // 하차 알림 (강한 진동)
      await VibrationUtil.notifyArrival();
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
    final routeManager = RouteManager.instance;

    final iconData = switch (widget.transportType) {
      TransportType.bus => Icons.directions_bus_filled_rounded,
      TransportType.subway => Icons.directions_subway_filled_rounded,
      TransportType.walk => Icons.directions_walk_rounded,
    };

    return PopScope(
      canPop: !routeManager.isActive,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (routeManager.isActive) {
          await routeManager.previousStep();
        }
      },
      child: Scaffold(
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
                        color: AppColors.primary.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(iconData, color: AppColors.primary, size: 70),
                    ),
                  ),
                  const SizedBox(height: 40),
                  Text(
                    "'${widget.destination}'에 도착했습니다",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "안전하게 하차 후 버튼을 눌러주세요.",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 60),
                  Row(
                    children: [
                      // 취소 버튼: 이전 단계(이동)로 복귀
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            Vibration.cancel();
                            if (routeManager.isActive) {
                              routeManager.recalculateRoute();
                            } else {
                              Navigator.pop(context);
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(
                              color: Colors.white24,
                              width: 2,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            "아직 못 내렸어요",
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      // 확인 버튼: 다음 단계로 전환
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () {
                            Vibration.cancel();

                            if (routeManager.isActive) {
                              routeManager.nextStep();
                              return;
                            }

                            Navigator.pushReplacementNamed(
                              context,
                              Routes.loadingIndoor,
                              arguments: {
                                'message': "출구 및 환승 안내 모드로 전환 중...",
                                'entranceName': "${widget.destination} 하차 완료",
                                'mode': 'exit_transfer',
                              },
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            "하차 완료",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                  const Text(
                    "안전한 하차를 위해 발 빠짐에 주의하세요.",
                    style: TextStyle(color: Colors.white38, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
