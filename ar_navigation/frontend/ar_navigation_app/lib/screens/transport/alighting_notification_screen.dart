import 'dart:async';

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
  final String destination;
  final TransportType transportType;
  final RouteStep? routeStep;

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
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _scaleAnimation;
  late AnimationController _glowController;
  late Animation<double> _glowAnimation;
  late AnimationController _entryController;
  bool _isVibrationEnabled = true;
  Timer? _vibrationRepeatTimer;

  @override
  void initState() {
    super.initState();
    ForegroundUtil.dismissAlightingAlarm();
    _checkVibrationAndTrigger();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.12).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _glowAnimation = Tween<double>(begin: 0.15, end: 0.35).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOut),
    );

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();
  }

  Future<void> _checkVibrationAndTrigger() async {
    final rm = RouteManager.instance;
    if (rm.arrivalVibrationFired) {
      rm.clearArrivalVibrationFired();
      _isVibrationEnabled = await AppSettingsStorage.getVibrationEnabled();
      if (_isVibrationEnabled) _startVibrationRepeat();
      return;
    }
    _isVibrationEnabled = await AppSettingsStorage.getVibrationEnabled();
    if (_isVibrationEnabled) {
      await VibrationUtil.notifyArrival();
      _startVibrationRepeat();
    }
  }

  void _startVibrationRepeat() {
    _vibrationRepeatTimer?.cancel();
    _vibrationRepeatTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_isVibrationEnabled) VibrationUtil.notifyArrival();
    });
  }

  Future<void> _stopVibration() async {
    _vibrationRepeatTimer?.cancel();
    _vibrationRepeatTimer = null;
    Vibration.cancel();
    await ForegroundUtil.clearLockScreenFlags();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _glowController.dispose();
    _entryController.dispose();
    _stopVibration();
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
        backgroundColor: const Color(0xFF0A1028),
        body: Stack(
          children: [
            // 배경 동심원 리플
            Center(
              child: AnimatedBuilder(
                animation: _glowAnimation,
                builder: (context, _) {
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      for (var i = 0; i < 3; i++)
                        Container(
                          width: 200 + i * 80 + _glowAnimation.value * 30,
                          height: 200 + i * 80 + _glowAnimation.value * 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.primaryLight.withValues(alpha: 0.06 - i * 0.015),
                              width: 1.5,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // 펄스 아이콘 + 글로우
                      SlideTransition(
                        position: Tween<Offset>(begin: const Offset(0, -0.3), end: Offset.zero).animate(
                          CurvedAnimation(parent: _entryController, curve: Curves.easeOutCubic),
                        ),
                        child: FadeTransition(
                          opacity: _entryController,
                          child: AnimatedBuilder(
                            animation: _glowAnimation,
                            builder: (context, child) => Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(alpha: _glowAnimation.value),
                                    blurRadius: 50,
                                    spreadRadius: 14,
                                  ),
                                ],
                              ),
                              child: child,
                            ),
                            child: ScaleTransition(
                              scale: _scaleAnimation,
                              child: Container(
                                width: 110,
                                height: 110,
                                decoration: BoxDecoration(
                                  gradient: AppGradients.primary,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(color: AppColors.primary.withValues(alpha: 0.4), blurRadius: 28, offset: const Offset(0, 8)),
                                  ],
                                ),
                                child: Icon(iconData, color: Colors.white, size: 50),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                      FadeTransition(
                        opacity: CurvedAnimation(parent: _entryController, curve: const Interval(0.2, 0.8)),
                        child: Column(
                          children: [
                            // 도착역 배지 (남색 그래디언트)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    AppColors.primaryLight.withValues(alpha: 0.2),
                                    AppColors.primary.withValues(alpha: 0.15),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                widget.destination,
                                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                              ),
                            ),
                            const SizedBox(height: 14),
                            // "도착했습니다!" (포인트)
                            const Text(
                              "도착했습니다!",
                              style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -0.5),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              "안전하게 하차 후 아래 버튼을 눌러주세요",
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 48),
                      // 버튼 영역
                      FadeTransition(
                        opacity: CurvedAnimation(parent: _entryController, curve: const Interval(0.4, 1.0)),
                        child: Column(
                          children: [
                            // 하차 완료 (메인 — 크고 눈에 띄게)
                            SizedBox(
                              width: double.infinity,
                              height: 56,
                              child: Container(
                                decoration: BoxDecoration(
                                  gradient: AppGradients.primary,
                                  borderRadius: BorderRadius.circular(18),
                                  boxShadow: [
                                    BoxShadow(color: AppColors.primary.withValues(alpha: 0.4), blurRadius: 18, offset: const Offset(0, 6)),
                                  ],
                                ),
                                child: ElevatedButton(
                                  onPressed: () async {
                                    final navigator = Navigator.of(context);
                                    await _stopVibration();
                                    if (routeManager.isActive) {
                                      routeManager.nextStep();
                                      return;
                                    }
                                    navigator.pushReplacementNamed(
                                      Routes.loadingIndoor,
                                      arguments: {
                                        'message': "출구 및 환승 안내 모드로 전환 중...",
                                        'entranceName': "${widget.destination} 하차 완료",
                                        'mode': 'exit_transfer',
                                      },
                                    );
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                    shadowColor: Colors.transparent,
                                    padding: const EdgeInsets.symmetric(vertical: 16),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                  ),
                                  child: const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.check_circle_rounded, color: Colors.white, size: 22),
                                      SizedBox(width: 8),
                                      Text("하차 완료", style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            // 못 내렸어요 (보조 — 작게)
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: TextButton(
                                onPressed: () async {
                                  final navigator = Navigator.of(context);
                                  await _stopVibration();
                                  if (routeManager.isActive) {
                                    routeManager.recalculateRoute();
                                  } else {
                                    navigator.pop();
                                  }
                                },
                                style: TextButton.styleFrom(
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  backgroundColor: Colors.white.withValues(alpha: 0.06),
                                ),
                                child: Text(
                                  "아직 못 내렸어요",
                                  style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 15, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      FadeTransition(
                        opacity: CurvedAnimation(parent: _entryController, curve: const Interval(0.6, 1.0)),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.info_outline_rounded, size: 13, color: Colors.white.withValues(alpha: 0.25)),
                            const SizedBox(width: 4),
                            Text(
                              "안전한 하차를 위해 발 빠짐에 주의하세요",
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.25), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
