import 'package:flutter/material.dart';
import '../../../css_style.dart';

class LocationCard extends StatefulWidget {
  const LocationCard({
    super.key,
    required this.onToggleMode,
    required this.isFovMode,
  });

  final VoidCallback onToggleMode;
  final bool isFovMode;

  @override
  State<LocationCard> createState() => _LocationCardState();
}

class _LocationCardState extends State<LocationCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _scale = Tween<double>(begin: 1.0, end: 1.16).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTap() {
    _controller.forward().then((_) => _controller.reverse());
    widget.onToggleMode();
  }

  @override
  Widget build(BuildContext context) {
    final isActive = widget.isFovMode;
    return SizedBox(
      width: 54,
      height: 54,
      child: ScaleTransition(
        scale: _scale,
        child: InkWell(
          onTap: _handleTap,
          borderRadius: BorderRadius.circular(27),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              color: isActive ? const Color(0xFF0D5CD7) : AppColors.primary,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: (isActive ? const Color(0xFF0D5CD7) : AppColors.primary)
                      .withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(
              isActive ? Icons.explore_rounded : Icons.my_location_rounded,
              size: 25,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
