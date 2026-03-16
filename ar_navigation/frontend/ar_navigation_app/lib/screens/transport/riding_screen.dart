import 'dart:async';

import 'package:flutter/material.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/transport_type.dart';

/// 이동(탑승 중) 화면(버스/지하철 공통).
///
/// - 실제 서비스에서는 실시간 차량 위치/현재 정류장 등을 API로 연동
/// - 본 구현은 RouteStep 기반 화면 전환/뒤로가기 검증을 위해 UI + nextStep 버튼 제공
class RidingScreen extends StatefulWidget {
  final TransportType transportType;
  final String title;

  const RidingScreen({
    super.key,
    this.transportType = TransportType.SUBWAY,
    this.title = '',
  });

  @override
  State<RidingScreen> createState() => _RidingScreenState();
}

class _RidingScreenState extends State<RidingScreen> {
  late final Timer _tipTimer;
  int _tipIndex = 0;

  List<String> get _tips => switch (widget.transportType) {
    TransportType.BUS => const [
      "버스에서는 하차벨을 미리 눌러 주세요.",
      "문이 완전히 열린 뒤 천천히 승/하차하세요.",
      "안전을 위해 이동 중 통로 이동을 자제해 주세요.",
    ],
    TransportType.SUBWAY => const [
      "승강장 안전선 안쪽에서 대기하세요.",
      "문이 닫힐 때 무리하게 탑승하지 마세요.",
      "비상 상황 시 비상통화장치로 승무원에게 알려 주세요.",
    ],
    TransportType.WALK => const ["안전을 위해 횡단보도에서 주위를 살펴 주세요."],
  };

  IconData get _icon => switch (widget.transportType) {
    TransportType.BUS => Icons.directions_bus_filled_rounded,
    TransportType.SUBWAY => Icons.train_rounded,
    TransportType.WALK => Icons.directions_walk_rounded,
  };

  String get _label => switch (widget.transportType) {
    TransportType.BUS => "버스 이동",
    TransportType.SUBWAY => "지하철 이동",
    TransportType.WALK => "이동",
  };

  @override
  void initState() {
    super.initState();
    _tipTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      setState(() => _tipIndex = (_tipIndex + 1) % _tips.length);
    });
  }

  @override
  void dispose() {
    _tipTimer.cancel();
    super.dispose();
  }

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
        backgroundColor: AppColors.scaffoldBg,
        appBar: AppBar(
          title: Text(_label, style: AppTextStyles.title16Bold),
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            onPressed: () {
              if (routeManager.isActive) {
                routeManager.previousStep();
              } else {
                Navigator.pop(context);
              }
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: AppDecorations.card(radius: 18),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.locationTint,
                        child: Icon(_icon, color: AppColors.primary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("현재 단계", style: AppTextStyles.body12Muted),
                            const SizedBox(height: 6),
                            Text(
                              widget.title.trim().isEmpty
                                  ? "이동 중"
                                  : widget.title.trim(),
                              style: AppTextStyles.body15Bold,
                            ),
                          ],
                        ),
                      ),
                      if (routeManager.isActive)
                        Text(
                          "${routeManager.currentIndex + 1}/${routeManager.steps.length}",
                          style: AppTextStyles.muted13,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: AppDecorations.card(radius: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("TIP", style: AppTextStyles.body12Muted),
                      const SizedBox(height: 8),
                      Text(
                        _tips[_tipIndex],
                        style: AppTextStyles.body13Bold.copyWith(
                          color: AppColors.iconMuted,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text("20초마다 팁이 변경됩니다.", style: AppTextStyles.muted13),
                    ],
                  ),
                ),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: routeManager.isActive
                      ? routeManager.nextStep
                      : null,
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text("다음 단계로 이동(테스트)"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
