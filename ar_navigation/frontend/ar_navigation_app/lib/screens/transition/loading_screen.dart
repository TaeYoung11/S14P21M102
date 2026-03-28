import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:math' as math;
import '../../css_style.dart';

/// 실내/실외 모드 전환 시의 대기 화면
class ModeLoadingScreen extends StatefulWidget {
  final String message;
  final String nextRoute;
  final dynamic nextRouteArguments;
  final bool showGpsRecovery;

  const ModeLoadingScreen({
    super.key,
    required this.message,
    required this.nextRoute,
    this.nextRouteArguments,
    this.showGpsRecovery = false,
  });

  @override
  State<ModeLoadingScreen> createState() => _ModeLoadingScreenState();
}

class _ModeLoadingScreenState extends State<ModeLoadingScreen>
    with TickerProviderStateMixin {
  String? _currentMessage;
  IconData _stepIcon = Icons.rocket_launch_rounded;
  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;
  late final AnimationController _walkController;
  late final Animation<double> _walkBounce;
  late final AnimationController _ringController; // 나침반 회전 링
  late final AnimationController _glowController;
  late final Animation<double> _glowAnim;
  late final AnimationController _dotsController;
  double _progress = 0.0;
  int _step = 0;

  static const _stepIcons = [
    Icons.rocket_launch_rounded,
    Icons.settings_rounded,
    Icons.sync_rounded,
    Icons.gps_fixed_rounded,
    Icons.satellite_alt_rounded,
  ];

  @override
  void initState() {
    super.initState();
    _currentMessage = widget.message;

    _fadeController = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..forward();
    _fadeAnimation = CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);

    _walkController = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);
    _walkBounce = Tween<double>(begin: -5.0, end: 5.0).animate(CurvedAnimation(parent: _walkController, curve: Curves.easeInOut));

    _ringController = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000))..repeat();

    _glowController = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat(reverse: true);
    _glowAnim = Tween<double>(begin: 0.15, end: 0.5).animate(CurvedAnimation(parent: _glowController, curve: Curves.easeInOut));

    _dotsController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();

    _startLoadingSequence();
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _walkController.dispose();
    _ringController.dispose();
    _glowController.dispose();
    _dotsController.dispose();
    super.dispose();
  }

  void _startLoadingSequence() async {
    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    setState(() { _currentMessage = "네비게이션 엔진 초기화 중..."; _step = 1; _progress = 0.25; _stepIcon = _stepIcons[1]; });

    await Future.delayed(const Duration(milliseconds: 1000));
    if (!mounted) return;
    setState(() { _currentMessage = "실시간 경로 정보를 동기화하고 있습니다..."; _step = 2; _progress = 0.5; _stepIcon = _stepIcons[2]; });

    await Future.delayed(const Duration(milliseconds: 1000));
    if (!mounted) return;
    setState(() { _currentMessage = "현재 위치 기반 AR 앵커를 설정 중..."; _step = 3; _progress = 0.75; _stepIcon = _stepIcons[3]; });

    if (widget.showGpsRecovery) {
      await Future.delayed(const Duration(milliseconds: 1200));
      if (!mounted) return;
      setState(() { _currentMessage = "GPS 신호를 보정하고 있습니다..."; _progress = 0.9; _stepIcon = _stepIcons[4]; });
    }

    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    setState(() => _progress = 1.0);

    Navigator.pushReplacementNamed(context, widget.nextRoute, arguments: widget.nextRouteArguments);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A1028),
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.3),
            radius: 1.2,
            colors: [Color(0xFF152252), Color(0xFF0A1028)],
          ),
        ),
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // ── 메인 아이콘 + 회전 링 + 글로우 ──
                  SizedBox(
                    width: 140,
                    height: 140,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // 글로우
                        AnimatedBuilder(
                          animation: _glowAnim,
                          builder: (context, _) => Container(
                            width: 140, height: 140,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primaryLight.withValues(alpha: _glowAnim.value),
                                  blurRadius: 40,
                                  spreadRadius: 10,
                                ),
                              ],
                            ),
                          ),
                        ),
                        // 회전하는 나침반 링
                        AnimatedBuilder(
                          animation: _ringController,
                          builder: (context, child) => Transform.rotate(
                            angle: _ringController.value * 2 * math.pi,
                            child: child,
                          ),
                          child: CustomPaint(
                            size: const Size(120, 120),
                            painter: _CompassRingPainter(color: AppColors.primaryLight),
                          ),
                        ),
                        // 메인 원
                        Container(
                          width: 80, height: 80,
                          decoration: BoxDecoration(
                            gradient: AppGradients.primary,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(color: AppColors.primary.withValues(alpha: 0.4), blurRadius: 20, offset: const Offset(0, 6)),
                            ],
                          ),
                        ),
                        // 단계별 아이콘 (바운스 + 전환)
                        AnimatedBuilder(
                          animation: _walkBounce,
                          builder: (context, child) => Transform.translate(
                            offset: Offset(0, _walkBounce.value),
                            child: child,
                          ),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 400),
                            transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                            child: Icon(_stepIcon, key: ValueKey(_stepIcon), color: Colors.white, size: 36),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // ── 경로 점 웨이브 ──
                  AnimatedBuilder(
                    animation: _dotsController,
                    builder: (context, _) {
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(7, (i) {
                          final wave = math.sin((_dotsController.value * 2 * math.pi) - (i * 0.6));
                          final size = 4.0 + wave.abs() * 3;
                          final alpha = 0.2 + wave.abs() * 0.6;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 100),
                            width: size,
                            height: size,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: AppColors.primaryLight.withValues(alpha: alpha),
                              shape: BoxShape.circle,
                            ),
                          );
                        }),
                      );
                    },
                  ),
                  const SizedBox(height: 36),
                  // ── 메시지 (슬라이드+페이드) ──
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 500),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Text(
                      _currentMessage ?? "",
                      key: ValueKey<String>(_currentMessage ?? ""),
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.3, height: 1.4),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 28),
                  // ── 프로그레스 바 (그래디언트) ──
                  SizedBox(
                    width: 220,
                    height: 6,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Stack(
                        children: [
                          Container(color: Colors.white.withValues(alpha: 0.08)),
                          AnimatedFractionallySizedBox(
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeOutCubic,
                            widthFactor: _progress,
                            alignment: Alignment.centerLeft,
                            child: Container(
                              decoration: const BoxDecoration(
                                gradient: AppGradients.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // ── % 텍스트 ──
                  Text(
                    '${(_progress * 100).toInt()}%',
                    style: TextStyle(
                      color: AppColors.primaryLight,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 20),
                  // ── 단계 인디케이터 ──
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(4, (i) {
                      final isActive = i <= _step;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        width: isActive ? 20 : 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: isActive ? AppColors.primaryLight : Colors.white.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    widget.showGpsRecovery ? "탁 트인 장소로 이동해 주세요" : "잠시만 기다려주세요",
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.35), fontSize: 13),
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

/// 나침반 회전 링 (점선 원)
class _CompassRingPainter extends CustomPainter {
  final Color color;
  _CompassRingPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    const count = 24;

    for (var i = 0; i < count; i++) {
      final angle = (2 * math.pi / count) * i;
      final isCardinal = i % 6 == 0;
      final dotRadius = isCardinal ? 3.0 : 1.5;
      final alpha = isCardinal ? 0.7 : 0.3;
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      canvas.drawCircle(
        Offset(x, y),
        dotRadius,
        Paint()..color = color.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CompassRingPainter old) => old.color != color;
}

/// 그래디언트 프로그레스용 FractionallySizedBox with animation
class AnimatedFractionallySizedBox extends ImplicitlyAnimatedWidget {
  final double widthFactor;
  final Alignment alignment;
  final Widget? child;

  const AnimatedFractionallySizedBox({
    super.key,
    required this.widthFactor,
    required super.duration,
    super.curve,
    this.alignment = Alignment.centerLeft,
    this.child,
  });

  @override
  AnimatedWidgetBaseState<AnimatedFractionallySizedBox> createState() => _AnimatedFractionState();
}

class _AnimatedFractionState extends AnimatedWidgetBaseState<AnimatedFractionallySizedBox> {
  Tween<double>? _widthFactor;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) {
    _widthFactor = visitor(_widthFactor, widget.widthFactor, (v) => Tween<double>(begin: v as double)) as Tween<double>?;
  }

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      widthFactor: _widthFactor!.evaluate(animation),
      alignment: widget.alignment,
      child: widget.child,
    );
  }
}
