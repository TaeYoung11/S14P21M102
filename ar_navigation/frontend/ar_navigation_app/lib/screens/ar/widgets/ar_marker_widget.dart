import 'package:flutter/material.dart';
import 'dart:ui';
import 'dart:math' as math;

import '../../../css_style.dart';

class ArMarkerWidget extends StatefulWidget {
  final String title;
  final double distance;
  final double scale;
  final Color color;

  const ArMarkerWidget({
    super.key,
    required this.title,
    required this.distance,
    this.scale = 1.0,
    this.color = const Color(0xFF2650C8),
  });

  @override
  State<ArMarkerWidget> createState() => _ArMarkerWidgetState();
}

class _ArMarkerWidgetState extends State<ArMarkerWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _bounceAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _bounceAnimation = Tween<double>(begin: 0, end: 10).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = (1.0 - (widget.distance / 120).clamp(0.0, 0.4));
    final hasTitle = widget.title.trim().isNotEmpty;

    return Opacity(
      opacity: opacity,
      child: AnimatedBuilder(
        animation: _bounceAnimation,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(0, -_bounceAnimation.value),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── 라벨 카드 ──
                if (hasTitle)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A1028).withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3), width: 1.5),
                          boxShadow: [
                            BoxShadow(color: AppColors.primary.withValues(alpha: 0.2), blurRadius: 12, offset: const Offset(0, 4)),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // 장소 아이콘
                            Container(
                              width: 22, height: 22,
                              decoration: BoxDecoration(
                                gradient: AppGradients.primary,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: const Icon(Icons.place_rounded, color: Colors.white, size: 13),
                            ),
                            const SizedBox(width: 7),
                            // 장소명
                            Flexible(
                              child: Text(
                                widget.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            // 거리 배지
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                widget.distance.isFinite ? '${widget.distance.toStringAsFixed(0)}m' : '...',
                                style: TextStyle(
                                  color: AppColors.primaryLight,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  // 타이틀 없을 때: 거리만 표시
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      gradient: AppGradients.primary,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 3)),
                      ],
                    ),
                    child: Text(
                      widget.distance.isFinite ? '${widget.distance.toStringAsFixed(0)}m' : '...',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                const SizedBox(height: 4),
                // ── 3D 핀 ──
                CustomPaint(
                  size: Size(32 * widget.scale, 48 * widget.scale),
                  painter: PinPainter(color: widget.color),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class PinPainter extends CustomPainter {
  final Color color;

  PinPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final centerX = size.width / 2;

    // 0. 글로우
    final glowPaint = Paint()
      ..color = const Color(0xFF2650C8).withValues(alpha: 0.3)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    canvas.drawCircle(Offset(centerX, radius), radius * 1.2, glowPaint);

    // 1. 바닥 그림자
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.25)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(centerX, size.height), width: size.width * 0.6, height: size.height * 0.1),
      shadowPaint,
    );

    // 2. 핀 바디 (3D 그라데이션)
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.3),
        colors: [
          const Color(0xFF5A7FE6),
          const Color(0xFF2650C8),
          const Color(0xFF1A3FA6),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.width));

    final combinedPath = Path()
      ..moveTo(0, radius)
      ..arcTo(Rect.fromLTWH(0, 0, size.width, size.width), math.pi, math.pi, false)
      ..lineTo(centerX, size.height)
      ..close();

    canvas.drawPath(combinedPath, bodyPaint);

    // 3. 내부 원 (핀 머리)
    canvas.drawCircle(Offset(centerX, radius), radius * 0.38, Paint()..color = Colors.white.withValues(alpha: 0.6));

    // 4. 하이라이트 (빛 반사)
    canvas.drawCircle(
      Offset(centerX - radius * 0.25, radius - radius * 0.25),
      radius * 0.18,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant PinPainter oldDelegate) => oldDelegate.color != color;
}
