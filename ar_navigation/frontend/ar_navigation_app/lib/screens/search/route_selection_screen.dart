import 'package:flutter/material.dart';
import '../../css_style.dart';
import '../../router.dart';

class RouteSelectionScreen extends StatelessWidget {
  const RouteSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("경로 선택", style: AppTextStyles.title16Bold),
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          // 정렬 옵션 칩 (Horizontal Scroll)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                _buildSortChip("최단 시간", isSelected: true),
                _buildSortChip("최소 환승"),
                _buildSortChip("최소 도보"),
                _buildSortChip("맞춤 추천"),
              ],
            ),
          ),
          
          // 경로 리스트
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildRouteCard(
                  context, 
                  time: "15분", 
                  transfer: "0회", 
                  method: "지하철 2호선", 
                  totalWalk: "300m",
                  lineColor: Colors.green
                ),
                _buildRouteCard(
                  context, 
                  time: "22분", 
                  transfer: "1회", 
                  method: "버스 341 + 지하철 2호선", 
                  totalWalk: "150m",
                  lineColor: Colors.blue
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSortChip(String label, {bool isSelected = false}) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (val) {},
        selectedColor: AppColors.locationTint,
        checkmarkColor: AppColors.primary,
        labelStyle: TextStyle(
          color: isSelected ? AppColors.primary : AppColors.muted,
          fontSize: 13
        ),
      ),
    );
  }

  Widget _buildRouteCard(BuildContext context, {
    required String time, 
    required String transfer, 
    required String method, 
    required String totalWalk,
    required Color lineColor
  }) {
    return GestureDetector(
      // 클릭 시 상세 화면으로 이동
      onTap: () => Navigator.pushNamed(context, Routes.routeDetail),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(20),
        decoration: AppDecorations.card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(time, style: AppTextStyles.title20Bold.copyWith(color: AppColors.primaryBlue)),
                Text("환승 $transfer | 도보 $totalWalk", style: AppTextStyles.muted13),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Icon(Icons.directions_subway, size: 18, color: lineColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    method, 
                    style: AppTextStyles.body15Bold,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}