import 'package:flutter/material.dart';
import 'dart:async';
import '../../css_style.dart';

class ModeLoadingScreen extends StatefulWidget {
  final String message;
  final String nextRoute;
  final dynamic nextRouteArguments; 
  final bool showGpsRecovery; // GPS 복구 메시지 표시 여부 추가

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

class _ModeLoadingScreenState extends State<ModeLoadingScreen> {
  String? _currentMessage;

  @override
  void initState() {
    super.initState();
    _currentMessage = widget.message;

    // 단계별 로딩 시뮬레이션
    _startLoadingSequence();
  }

  void _startLoadingSequence() async {
    // 1. 기본 메시지 유지 (1.5초)
    await Future.delayed(const Duration(milliseconds: 1500));
    
    if (!mounted) return;

    // 2. GPS 신호 복구 단계 (실외 전환 시에만)
    if (widget.showGpsRecovery) {
      setState(() => _currentMessage = "GPS 신호를 복구하고 있습니다...");
      await Future.delayed(const Duration(milliseconds: 1500));
    }

    if (!mounted) return;

    // 3. 전환 완료 및 이동
    Navigator.pushReplacementNamed(
      context, 
      widget.nextRoute, 
      arguments: widget.nextRouteArguments,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 32),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: Text(
                _currentMessage ?? "", 
                key: ValueKey<String>(_currentMessage ?? ""),
                style: AppTextStyles.title16Bold,
                textAlign: TextAlign.center,
              ),
            ),
            if (widget.showGpsRecovery) ...[
              const SizedBox(height: 12),
              const Text(
                "건물 밖으로 이동해 주세요.", 
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ]
          ],
        ),
      ),
    );
  }
}
