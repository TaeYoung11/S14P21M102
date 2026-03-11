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
  // 탭 피드백용 확대 애니메이션(짧게 커졌다가 복귀).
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
    // 시야 표시 모드 전환과 버튼 클릭 피드백을 동시에 처리한다.
    _controller.forward().then((_) => _controller.reverse());
    widget.onToggleMode();
  }

  @override
  Widget build(BuildContext context) {
    // 활성 모드에서는 색/아이콘을 변경해 상태를 즉시 인지하도록 한다.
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
