import 'package:flutter/material.dart';

class IndoorArScreen extends StatelessWidget {
  const IndoorArScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // 1. AR 카메라 뷰 (바탕)
          Container(color: Colors.black, child: const Center(child: Text("실내 AR 모드 활성", style: TextStyle(color: Colors.white)))),

          // 2. 실내 길찾기 화살표 (중앙)
          const Center(
            child: Icon(Icons.double_arrow_rounded, size: 100, color: Colors.orangeAccent),
          ),

          // 3. 상단 안내 바 (목적지: 승강장 정보)
          Positioned(
            top: 60,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.subway, color: Colors.blue),
                  SizedBox(width: 10),
                  Text("2호선 강남역 승강장 방면", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),

          // 4. 하단 단계 안내 (실내 전용)
          Positioned(
            bottom: 40,
            left: 20,
            right: 20,
            child: ElevatedButton(
              onPressed: () {
                // 테스트용: 탑승 확인 단계로 이동 로직 추가 가능
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text("계단 이용: 20m 앞", style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}