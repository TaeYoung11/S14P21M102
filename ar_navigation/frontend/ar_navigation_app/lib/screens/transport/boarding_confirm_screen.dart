import 'package:flutter/material.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/transport_type.dart';

/// 탑승 확인 화면(버스/지하철 공통).
///
/// - RouteManager 기반 흐름에서는 `탑승` → `routeManager.nextStep()`
/// - `미탑승`은 "다음 차량 안내"를 실제 연동 대신 스낵바로 대체(테스트)
class BoardingConfirmScreen extends StatelessWidget {
  final TransportType transportType;
  final String title;

  const BoardingConfirmScreen({
    super.key,
    this.transportType = TransportType.SUBWAY,
    this.title = '',
  });

  IconData get _icon => switch (transportType) {
    TransportType.BUS => Icons.directions_bus_filled_rounded,
    TransportType.SUBWAY => Icons.directions_subway_filled_rounded,
    TransportType.WALK => Icons.directions_walk_rounded,
  };

  String get _vehicleLabel => switch (transportType) {
    TransportType.BUS => "버스",
    TransportType.SUBWAY => "지하철",
    TransportType.WALK => "이동",
  };

  String get _displayTitle =>
      title.trim().isEmpty ? _vehicleLabel : title.trim();

  @override
  Widget build(BuildContext context) {
    final routeManager = RouteManager.instance;

    return PopScope(
      canPop: !routeManager.isActive,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (routeManager.isActive) {
          await routeManager.previousStep();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF1A1A1A),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(
              children: [
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    onPressed: () {
                      if (routeManager.isActive) {
                        routeManager.previousStep();
                      } else {
                        Navigator.pop(context);
                      }
                    },
                    icon: const CircleAvatar(
                      backgroundColor: Colors.white24,
                      child: Icon(Icons.arrow_back, color: Colors.white),
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(_icon, color: AppColors.primary, size: 54),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        "$_vehicleLabel 도착",
                        style: AppTextStyles.title20Bold,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        "'$_displayTitle'가 도착했습니다.\n탑승하셨나요?",
                        style: AppTextStyles.muted13,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: const Text(
                                      "미탑승 처리(테스트): 다음 차량을 안내합니다.",
                                    ),
                                    behavior: SnackBarBehavior.floating,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                );
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                side: const BorderSide(
                                  color: Color(0x22000000),
                                  width: 2,
                                ),
                              ),
                              child: const Text(
                                "미탑승",
                                style: TextStyle(
                                  color: Colors.black54,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                if (routeManager.isActive) {
                                  routeManager.nextStep();
                                } else {
                                  Navigator.pop(context);
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: const Text(
                                "탑승",
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
