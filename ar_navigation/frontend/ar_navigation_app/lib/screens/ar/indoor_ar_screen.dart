import 'package:flutter/material.dart';
import '../../css_style.dart';
import '../transport/subway_check_dialogs.dart';

class IndoorArScreen extends StatelessWidget {
  const IndoorArScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      body: Stack(
        children: [
          // 배경: 실제로는 AR 카메라 뷰가 위치함
          Container(color: Colors.black26, child: const Center(child: Text("AR Camera Active"))),
          
          // 상단 상태 표시
          Positioned(
            top: 50,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: AppDecorations.notice,
              child: const Text("승강장까지 150m (화살표를 따라가세요)", 
                style: AppTextStyles.white12SemiBold, textAlign: TextAlign.center),
            ),
          ),

          // 중앙 AR 화살표 가상 표시
          const Center(
            child: Icon(Icons.navigation, size: 100, color: AppColors.primary),
          ),

          // 하단 목적지 정보 패널
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
              decoration: AppDecorations.infoPanel,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text("목적지: 2호선 승강장", style: AppTextStyles.title16Bold),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: () {
                      // 도착 시 탑승 확인 팝업
                      _showBoardingCheck(context);
                    },
                    child: const Text("열차 도착 확인"),
                  )
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showBoardingCheck(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => SubwayCheckDialog(
        title: "탑승 확인",
        content: "열차에 탑승하셨나요?",
        onConfirm: () {
          Navigator.pop(context);
          // 이동 화면으로 전환
          Navigator.pushNamed(context, '/subway_status');
        },
        onCancel: () => Navigator.pop(context),
      ),
    );
  }
}