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
    with TickerProviderStateMixin {
  late final AnimationController _tapController;
  late final Animation<double> _tapScale;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseScale;
  late final AnimationController _entryController;
  late final Animation<double> _entryFade;
  late final Animation<Offset> _entrySlide;

  @override
  void initState() {
    super.initState();
    _tapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _tapScale = Tween<double>(begin: 1.0, end: 1.15).animate(
      CurvedAnimation(parent: _tapController, curve: Curves.easeOutBack),
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _pulseScale = Tween<double>(begin: 0.0, end: 8.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _entryFade = CurvedAnimation(parent: _entryController, curve: Curves.easeOut);
    _entrySlide = Tween<Offset>(
      begin: const Offset(0.3, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _entryController, curve: Curves.easeOutCubic));
    _entryController.forward();
  }

  @override
  void dispose() {
    _tapController.dispose();
    _pulseController.dispose();
    _entryController.dispose();
    super.dispose();
  }

  void _handleTap() {
    _tapController.forward().then((_) => _tapController.reverse());
    widget.onToggleMode();
  }

  @override
  Widget build(BuildContext context) {
    final isActive = widget.isFovMode;
    return SlideTransition(
      position: _entrySlide,
      child: FadeTransition(
        opacity: _entryFade,
        child: SizedBox(
          width: 60,
          height: 60,
          child: ScaleTransition(
            scale: _tapScale,
            child: GestureDetector(
              onTap: _handleTap,
              child: ListenableBuilder(
                listenable: _pulseController,
                builder: (context, child) {
                  return Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: (isActive ? AppColors.teal : AppColors.primary)
                              .withValues(alpha: 0.25),
                          blurRadius: 18 + _pulseScale.value,
                          spreadRadius: _pulseScale.value * 0.5,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: child,
                  );
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: isActive
                        ? AppGradients.teal
                        : AppGradients.primary,
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (child, animation) => ScaleTransition(
                      scale: animation,
                      child: child,
                    ),
                    child: Icon(
                      isActive ? Icons.explore_rounded : Icons.my_location_rounded,
                      key: ValueKey(isActive),
                      size: 28,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

