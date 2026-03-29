import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../app_settings.dart';
import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../../utils/vibration_util.dart';

/// 목적지 도착 화면(AR 화면과 독립).
class DestinationArrivedScreen extends StatefulWidget {
  final String destination;
  final Position? destinationPosition;

  const DestinationArrivedScreen({
    super.key,
    this.destination = "목적지",
    this.destinationPosition,
  });

  @override
  State<DestinationArrivedScreen> createState() =>
      _DestinationArrivedScreenState();
}

class _DestinationArrivedScreenState extends State<DestinationArrivedScreen>
    with TickerProviderStateMixin {
  bool _isSavingFavorite = false;

  // 진입 애니메이션
  late final AnimationController _entryController;
  // 체크 아이콘 바운스
  late final AnimationController _checkBounce;
  late final Animation<double> _checkScale;
  // 글로우 펄스
  late final AnimationController _glowController;
  late final Animation<double> _glowAnim;
  // 파티클 회전
  late final AnimationController _particleController;

  @override
  void initState() {
    super.initState();
    VibrationUtil.notifyArrival();

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();

    _checkBounce = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _checkScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.2), weight: 50),
      TweenSequenceItem(tween: Tween(begin: 1.2, end: 0.9), weight: 20),
      TweenSequenceItem(tween: Tween(begin: 0.9, end: 1.0), weight: 30),
    ]).animate(CurvedAnimation(parent: _checkBounce, curve: Curves.easeOut));
    // 딜레이 후 바운스 시작
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _checkBounce.forward();
    });

    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _glowAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOut),
    );

    _particleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6000),
    )..repeat();
  }

  @override
  void dispose() {
    _entryController.dispose();
    _checkBounce.dispose();
    _glowController.dispose();
    _particleController.dispose();
    super.dispose();
  }

  Future<void> _addFavorite() async {
    final position = widget.destinationPosition;
    if (position == null) {
      _showSnackBar("목적지 좌표가 없어 즐겨찾기에 추가할 수 없어요.");
      return;
    }

    final label = widget.destination.trim().isEmpty ? "목적지" : widget.destination.trim();

    setState(() => _isSavingFavorite = true);
    try {
      final favorites = await AppSettingsStorage.getFavoriteDestinations();
      final candidate = FavoriteDestination(label: label, latitude: position.latitude, longitude: position.longitude);
      final alreadyExists = favorites.any(candidate.isSamePlace);
      if (alreadyExists) {
        _showSnackBar("이미 즐겨찾기에 있어요.");
        return;
      }
      final next = List<FavoriteDestination>.from(favorites)..add(candidate);
      await AppSettingsStorage.setFavoriteDestinations(next);
      _showSnackBar("즐겨찾기에 추가했어요.");
    } finally {
      if (mounted) setState(() => _isSavingFavorite = false);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Container(
              width: 24, height: 24,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(7)),
              child: const Icon(Icons.info_outline_rounded, color: Colors.white, size: 14),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(message, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF0F1629),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    );
  }

  void _endRoute() {
    final routeManager = RouteManager.instance;
    if (routeManager.isActive) { routeManager.endRoute(); return; }
    Navigator.pushNamedAndRemoveUntil(context, '/main', (route) => false);
  }

  void _searchAgain() {
    final routeManager = RouteManager.instance;
    if (routeManager.isActive) { routeManager.searchAgain(); return; }
    Navigator.pushNamedAndRemoveUntil(context, '/route_selection', (route) => false);
  }

  Widget _animEntry(int index, Widget child) {
    final d = (index * 0.1).clamp(0.0, 0.6);
    final e = (d + 0.5).clamp(0.0, 1.0);
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryController, curve: Interval(d, e, curve: Curves.easeOutCubic)),
      ),
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _entryController, curve: Interval(d, e)),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final routeManager = RouteManager.instance;

    return PopScope(
      canPop: !routeManager.isActive,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (routeManager.isActive) await routeManager.previousStep();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A1028),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 14),
            child: Column(
              children: [
                // 상단 바
                if (routeManager.isActive)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: GestureDetector(
                      onTap: routeManager.previousStep,
                      child: Container(
                        width: 42, height: 42,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                      ),
                    ),
                  ),
                const Spacer(),
                // ── 메인 영역 ──
                _animEntry(0, Column(
                  children: [
                    // 체크 아이콘 + 글로우 + 파티클
                    SizedBox(
                      width: 110,
                      height: 110,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                            // 글로우 링
                            AnimatedBuilder(
                              animation: _glowAnim,
                              builder: (context, child) {
                                return Container(
                                  width: 110,
                                  height: 110,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppColors.success.withValues(alpha: 0.15 + _glowAnim.value * 0.15),
                                        blurRadius: 24 + _glowAnim.value * 12,
                                        spreadRadius: _glowAnim.value * 6,
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            // 돌아가는 파티클 점들
                            AnimatedBuilder(
                              animation: _particleController,
                              builder: (context, _) {
                                return CustomPaint(
                                  size: const Size(110, 110),
                                  painter: _CelebrationPainter(
                                    progress: _particleController.value,
                                    color: AppColors.success,
                                  ),
                                );
                              },
                            ),
                            // 체크 아이콘 (바운스)
                            ScaleTransition(
                              scale: _checkScale,
                              child: Container(
                                width: 68,
                                height: 68,
                                decoration: BoxDecoration(
                                  gradient: AppGradients.emerald,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(color: AppColors.success.withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 6)),
                                  ],
                                ),
                                child: const Icon(Icons.check_rounded, color: Colors.white, size: 34),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      "도착했습니다!",
                      style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -0.5),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        widget.destination.trim().isEmpty ? "목적지" : widget.destination.trim(),
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                )),
                const Spacer(),
                // ── 경로 종료 ──
                _animEntry(1, SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: AppGradients.primary,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 12, offset: const Offset(0, 5)),
                      ],
                    ),
                    child: ElevatedButton(
                      onPressed: _endRoute,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        minimumSize: const Size(double.infinity, 52),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text("경로 종료", style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                )),
                const SizedBox(height: 10),
                // ── 즐겨찾기 ──
                _animEntry(2, SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _isSavingFavorite ? null : _addFavorite,
                    icon: _isSavingFavorite
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70))
                        : const Icon(Icons.star_border_rounded, size: 20),
                    label: Text(_isSavingFavorite ? "저장 중..." : "즐겨찾기 추가"),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.15), width: 1.5),
                      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                )),
                const SizedBox(height: 8),
                _animEntry(3, TextButton.icon(
                  onPressed: _searchAgain,
                  icon: const Icon(Icons.search_rounded, size: 18),
                  label: const Text("다시 검색"),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white.withValues(alpha: 0.5),
                    textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                )),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// 축하 파티클 (체크 아이콘 주위를 도는 작은 점들)
class _CelebrationPainter extends CustomPainter {
  final double progress;
  final Color color;

  _CelebrationPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const particleCount = 8;
    final radius = size.width / 2 + 4;

    for (var i = 0; i < particleCount; i++) {
      final angle = (2 * math.pi / particleCount) * i + (progress * 2 * math.pi);
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      final opacity = (0.3 + 0.4 * math.sin(progress * math.pi * 2 + i)).clamp(0.1, 0.7);
      final dotSize = 2.5 + 1.5 * math.sin(progress * math.pi * 4 + i * 0.8);

      canvas.drawCircle(
        Offset(x, y),
        dotSize,
        Paint()..color = color.withValues(alpha: opacity),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CelebrationPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
