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

  /// 단계별 로딩 시뮬레이션 및 데이터 재동기화 로직
  void _startLoadingSequence() async {
    // 1. 초기화 및 환경 점검
    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    setState(() => _currentMessage = "네비게이션 엔진 초기화 중...");

    // 2. 실시간 데이터 재동기화 (Resync)
    await Future.delayed(const Duration(milliseconds: 1000));
    if (!mounted) return;
    setState(() => _currentMessage = "실시간 경로 정보를 동기화하고 있습니다...");
    
    // 3. 위치 및 경로 상태 초기화
    await Future.delayed(const Duration(milliseconds: 1000));
    if (!mounted) return;
    setState(() => _currentMessage = "현재 위치 기반 AR 앵커를 설정 중...");

    // 실외 전환 시 GPS 신호 복구 단계 추가
    if (widget.showGpsRecovery) {
      await Future.delayed(const Duration(milliseconds: 1200));
      if (!mounted) return;
      setState(() => _currentMessage = "GPS 신호를 보정하고 있습니다...");
    }

    await Future.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;

    // 최종 전환
    Navigator.pushReplacementNamed(
      context, 
      widget.nextRoute, 
      arguments: widget.nextRouteArguments,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black, // AR 테마에 맞춰 어두운 배경
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black,
              AppColors.primary.withValues(alpha: 0.1),
              Colors.black,
            ],
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 프리미엄 느낌의 로딩 인디케이터
              Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 80,
                    height: 80,
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary.withValues(alpha: 0.3)),
                      strokeWidth: 2,
                    ),
                  ),
                  const SizedBox(
                    width: 60,
                    height: 60,
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                      strokeWidth: 4,
                    ),
                  ),
                  const Icon(Icons.navigation_rounded, color: Colors.white, size: 30),
                ],
              ),
              const SizedBox(height: 48),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                child: Text(
                  _currentMessage ?? "", 
                  key: ValueKey<String>(_currentMessage ?? ""),
                  style: AppTextStyles.white16Bold.copyWith(letterSpacing: -0.5),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 16),
              if (widget.showGpsRecovery)
                const Text(
                  "정확한 안내를 위해 탁 트인 장소로 이동해 주세요.", 
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                )
              else
                const Text(
                  "잠시만 기다려주세요.", 
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
            ],
          ),
        ),
      ),
    );
  }
}