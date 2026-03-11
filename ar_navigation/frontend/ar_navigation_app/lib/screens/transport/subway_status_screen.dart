import 'package:flutter/material.dart';
import 'dart:async';
import '../../css_style.dart';

class SubwayStatusScreen extends StatefulWidget {
  const SubwayStatusScreen({super.key});

  @override
  State<SubwayStatusScreen> createState() => _SubwayStatusScreenState();
}

class _SubwayStatusScreenState extends State<SubwayStatusScreen> {
  int _tipIndex = 0;
  final List<String> _tips = [
    "임산부 배려석은 비워두는 에티켓!",
    "이번 열차는 강남역 방면 열차입니다.",
    "무리한 승차는 위험하니 다음 열차를 이용하세요."
  ];
  late Timer _tipTimer;

  @override
  void initState() {
    super.initState();
    // 20초마다 팁 변경
    _tipTimer = Timer.periodic(const Duration(seconds: 20), (timer) {
      setState(() {
        _tipIndex = (_tipIndex + 1) % _tips.length;
      });
    });

  }

  @override
  void dispose() {
    _tipTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("열차 이동 중"), backgroundColor: Colors.white),
      body: Column(
        children: [
          const SizedBox(height: 40),
          // 열차 위치 표시 영역
          Container(
            padding: const EdgeInsets.all(20),
            margin: const EdgeInsets.symmetric(horizontal: 20),
            decoration: AppDecorations.card(),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text("교대역", style: AppTextStyles.body15Bold),
                const Icon(Icons.arrow_forward, color: AppColors.primary),
                const Text("강남역", style: AppTextStyles.title16Bold),
              ],
            ),
          ),
          const Spacer(),
          // Tip 배너
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: AppColors.primaryBlue.withValues(alpha: 0.1),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: AppColors.primaryBlue),
                const SizedBox(width: 12),
                Expanded(child: Text(_tips[_tipIndex], style: AppTextStyles.body13Bold)),
              ],
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}