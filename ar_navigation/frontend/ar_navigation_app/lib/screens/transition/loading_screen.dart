import 'package:flutter/material.dart';
import 'dart:async';
import '../ar/indoor_ar_screen.dart'; // 이동할 화면 임포트
import '../../router.dart';

class ModeLoadingScreen extends StatefulWidget {
  final String message; // 예: "실내 모드로 전환 중..."
  
  const ModeLoadingScreen({super.key, this.message = "실내 모드로 전환 중..."});

  @override
  State<ModeLoadingScreen> createState() => _ModeLoadingScreenState();
}

class _ModeLoadingScreenState extends State<ModeLoadingScreen> {
  @override
  void initState() {
    super.initState();
    // 3초 후 실내 AR 화면으로 자동 이동 (비동기 처리 시뮬레이션)
    Timer(const Duration(seconds: 3), () {
      if (mounted) {
        Navigator.pushReplacementNamed(context, Routes.indoorAr);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0351C1), // 브랜드 컬러 적용
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 30),
            Text(
              widget.message,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            const Text("입구 기준점 좌표를 설정하고 있습니다.", 
              style: TextStyle(color: Colors.white70, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}