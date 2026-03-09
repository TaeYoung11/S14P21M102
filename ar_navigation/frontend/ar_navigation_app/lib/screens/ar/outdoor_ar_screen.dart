import 'package:flutter/material.dart';
// AR 및 지도 관련 패키지는 프로젝트 설정(pubspec.yaml)에 따라 임포트 필요
// 예: ar_flutter_plugin, google_maps_flutter 등

class OutdoorArScreen extends StatefulWidget {
  @override
  _OutdoorArScreenState createState() => _OutdoorArScreenState();
}

class _OutdoorArScreenState extends State<OutdoorArScreen> {
  double remainingDistance = 450.5; // 남은 거리 예시
  String directionMessage = "지하철역 입구로 이동하세요";

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // 1. AR 카메라 화면 (바탕)
          Container(
            color: Colors.black, // 실제 구현 시 AR 카메라 위젯 배치
            child: Center(
              child: Text("AR Camera Stream", style: TextStyle(color: Colors.white)),
            ),
          ),

          // 2. AR 오버레이 (화살표 및 마커 렌더링 층)
          _buildArOverlay(),

          // 3. 상단 내비게이션 바 (공통 GNB)
          Positioned(
            top: 50,
            left: 20,
            right: 20,
            child: _buildTopNav(),
          ),

          // 4. 미니 2D 지도 (하단 좌측)
          Positioned(
            bottom: 120,
            left: 20,
            child: _buildMiniMap(),
          ),

          // 5. 하단 거리 및 방향 정보 패널
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _buildInfoPanel(),
          ),
          
          // 6. 이벤트 알림 (조건부 팝업 - 예: 50m 이내 진입 시)
          if (remainingDistance < 50) _buildProximityAlert(),
        ],
      ),
    );
  }

  // 상단 바 위젯
  Widget _buildTopNav() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        CircleAvatar(backgroundColor: Colors.white.withOpacity(0.8), child: Icon(Icons.arrow_back)),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
          child: Text("목적지: 강남역 2번 출구", style: TextStyle(color: Colors.white)),
        ),
        CircleAvatar(backgroundColor: Colors.white.withOpacity(0.8), child: Icon(Icons.settings)),
      ],
    );
  }

  // AR 화살표 레이어 (개념적 구현)
  Widget _buildArOverlay() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.navigation, size: 100, color: Colors.blueAccent.withOpacity(0.7)),
          Text("300m 앞 우회전", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20)),
        ],
      ),
    );
  }

  // 미니맵 위젯
  Widget _buildMiniMap() {
    return Container(
      width: 120,
      height: 120,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white, width: 2),
        borderRadius: BorderRadius.circular(15),
        color: Colors.grey[300],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Center(child: Icon(Icons.map, color: Colors.blue)), // 실제 Google Map 위젯 대체
      ),
    );
  }

  // 정보 패널
  Widget _buildInfoPanel() {
    return Container(
      height: 100,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      padding: EdgeInsets.all(20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          Column(children: [Text("남은 거리"), Text("${remainingDistance}m", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))]),
          VerticalDivider(),
          Column(children: [Text("예상 시간"), Text("약 6분", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))]),
        ],
      ),
    );
  }

  // 50m 이내 근접 알림
  Widget _buildProximityAlert() {
    return Center(
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 40),
        padding: EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.blue[800], borderRadius: BorderRadius.circular(15)),
        child: Text("50m 이내 진입! ○번 출구로 내려가세요.", textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 18)),
      ),
    );
  }
}