import 'package:flutter/material.dart';
import '../../css_style.dart';
import '../../router.dart';

/// 경로 상세 정보 화면
/// 선택한 경로의 세부 타임라인과 이동 수단을 시각적으로 표시합니다.
class RouteDetailScreen extends StatelessWidget {
  const RouteDetailScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        title: const Text("경로 상세", style: AppTextStyles.title16Bold),
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("추천 경로", style: AppTextStyles.muted13), 
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text("15분", style: AppTextStyles.title20Bold.copyWith(color: AppColors.primaryBlue, fontSize: 28)),
                    const SizedBox(width: 12),
                    const Text("오후 2:45 도착 예정", style: AppTextStyles.body15Bold),
                  ],
                ),
                const SizedBox(height: 20),
                
                // 이동 경로 타임라인
                _buildTimelineStep(
                  icon: Icons.my_location,
                  iconColor: Colors.grey,
                  title: "현재 위치",
                  description: "서울특별시 강남구 역삼동",
                  isFirst: true,
                ),
                _buildTimelineStep(
                  icon: Icons.directions_walk,
                  iconColor: AppColors.primary,
                  title: "도보 5분",
                  description: "강남역 2번 출구까지 이동",
                ),
                _buildTimelineStep(
                  icon: Icons.directions_subway,
                  iconColor: Colors.green,
                  title: "지하철 2호선 (내선순환)",
                  description: "강남역 승차 -> 교대역 하차 (1개 역)",
                ),
                _buildTimelineStep(
                  icon: Icons.location_on,
                  iconColor: Colors.red,
                  title: "도착",
                  description: "교대역",
                  isLast: true,
                ),
                SizedBox(height: 120 + bottomInset), 
              ],
            ),
          ),

          // 하단 AR 안내 시작 버튼
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, -5))
                  ],
                ),
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pushNamed(
                      context, 
                      Routes.outdoorAr, 
                      arguments: "교대역"
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    minimumSize: const Size(double.infinity, 56),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.view_in_ar, color: Colors.white),
                      const SizedBox(width: 10),
                      const Text(
                        "AR 안내 시작", 
                        style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 타임라인의 각 단계를 구성하는 위젯
  Widget _buildTimelineStep({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String description,
    bool isFirst = false,
    bool isLast = false,
  }) {
    return IntrinsicHeight(
      child: Row(
        children: [
          Column(
            children: [
              Container(
                width: 2,
                height: 10,
                color: isFirst ? Colors.transparent : Colors.grey.shade300,
              ),
              Icon(icon, color: iconColor, size: 24),
              Expanded(
                child: Container(
                  width: 2,
                  color: isLast ? Colors.transparent : Colors.grey.shade300,
                ),
              ),
            ],
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                Text(title, style: AppTextStyles.body15Bold),
                Text(description, style: AppTextStyles.muted13),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}