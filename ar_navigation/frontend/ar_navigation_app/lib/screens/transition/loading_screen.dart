import 'package:flutter/material.dart';
import 'dart:async';
import '../../css_style.dart';

class ModeLoadingScreen extends StatefulWidget {
  final String message;
  final String nextRoute;

  const ModeLoadingScreen({
    super.key, 
    required this.message, 
    required this.nextRoute,
  });

  @override
  State<ModeLoadingScreen> createState() => _ModeLoadingScreenState();
}

class _ModeLoadingScreenState extends State<ModeLoadingScreen> {
  @override
  void initState() {
    super.initState();
    // 2초 후 다음 화면으로 자동 전환 (비동기 처리 시뮬레이션)
    Timer(const Duration(seconds: 2), () {
      if (mounted) {
        Navigator.pushReplacementNamed(context, widget.nextRoute);
      }
    });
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
            const SizedBox(height: 24),
            Text(widget.message, style: AppTextStyles.title16Bold),
          ],
        ),
      ),
    );
  }
}