import 'package:flutter/material.dart';
import 'dart:async';
import '../../css_style.dart';

/// 실내/실외 모드 전환 시의 대기 화면
/// 전환 메시지를 표시하고 일정 시간 후 다음 화면으로 이동합니다.
class ModeLoadingScreen extends StatefulWidget {
  final String message;            // 화면에 표시할 주 메시지
  final String nextRoute;          // 전환 완료 후 이동할 라우트 명
  final dynamic nextRouteArguments; // 다음 화면에 전달할 인자
  final bool showGpsRecovery;      // GPS 신호 대기 메시지 표시 여부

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
    _startLoadingSequence();
  }

  /// 단계별 로딩 시뮬레이션 및 화면 전환 로직
  void _startLoadingSequence() async {
    // 기본 로딩 대기
    await Future.delayed(const Duration(milliseconds: 1500));
    
    if (!mounted) return;

    // 실외 전환 시 GPS 신호 복구 단계 추가
    if (widget.showGpsRecovery) {
      setState(() => _currentMessage = "GPS 신호를 복구하고 있습니다...");
      await Future.delayed(const Duration(milliseconds: 1500));
    }

    if (!mounted) return;

    // 대상 화면으로 전환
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