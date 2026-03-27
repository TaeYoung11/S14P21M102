import 'package:flutter/material.dart';
import 'dart:math' as math;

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
    this.color = const Color(0xFF0351C1),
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
    // 거리에 따라 투명도 조절
    final opacity = (1.0 - (widget.distance / 120).clamp(0.0, 0.4));
    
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
                // Floating Label
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: widget.color.withValues(alpha: 0.5), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.location_on, color: widget.color, size: 16),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          widget.title,
                          style: TextStyle(
                            color: widget.color,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.distance.isFinite 
                          ? '${widget.distance.toStringAsFixed(1)}m'
                          : '...',
                        style: TextStyle(
                          color: widget.color.withValues(alpha: 0.7),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                // 3D Pin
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
    
    // 1. 그림자
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.2)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(centerX, size.height),
        width: size.width * 0.6,
        height: size.height * 0.1,
      ),
      shadowPaint,
    );

    // 2. 핀 바디 (그라데이션으로 3D 느낌)
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.3),
        colors: [
          Color.lerp(color, Colors.white, 0.4)!,
          color,
          Color.lerp(color, Colors.black, 0.2)!,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.width));

    final path = Path();
    // 상단 원형
    path.addOval(Rect.fromLTWH(0, 0, size.width, size.width));
    
    // 하단 뾰족한 부분
    final trianglePath = Path();
    trianglePath.moveTo(0, radius * 1.5);
    trianglePath.lineTo(size.width, radius * 1.5);
    trianglePath.lineTo(centerX, size.height);
    trianglePath.close();
    
    // 합치기 (실제로는 부드럽게 연결되도록)
    final combinedPath = Path()
      ..moveTo(0, radius)
      ..arcTo(Rect.fromLTWH(0, 0, size.width, size.width), math.pi, math.pi, false)
      ..lineTo(centerX, size.height)
      ..close();

    canvas.drawPath(combinedPath, bodyPaint);
    
    // 3. 내부 원 (핀 머리 부분 강조)
    final innerCirclePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.5);
    canvas.drawCircle(Offset(centerX, radius), radius * 0.35, innerCirclePaint);
    
    final shinePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.8);
    canvas.drawCircle(Offset(centerX - radius * 0.3, radius - radius * 0.3), radius * 0.15, shinePaint);
  }

  @override
  bool shouldRepaint(covariant PinPainter oldDelegate) => oldDelegate.color != color;
}
