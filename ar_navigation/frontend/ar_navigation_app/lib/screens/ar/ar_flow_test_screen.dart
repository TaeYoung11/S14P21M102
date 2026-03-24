import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import 'models/route_step.dart';
import 'models/step_type.dart';
import 'models/transport_type.dart';

/// 개발/QA용 AR 기능 테스트 화면.
///
/// 핵심 기능
/// - `TransportType`(BUS/SUBWAY/WALK) 드롭다운으로 즉시 전환
/// - 샘플 목적지/좌표로 `RouteStep`을 생성해 `/outdoor_ar`로 진입
/// - `/destination_arrived`(도착 화면) 미리보기 제공
class ArFlowTestScreen extends StatefulWidget {
  const ArFlowTestScreen({super.key});

  @override
  State<ArFlowTestScreen> createState() => _ArFlowTestScreenState();
}

class _ArFlowTestScreenState extends State<ArFlowTestScreen> {
  // 테스트용 샘플 목적지(이름/좌표). 실제 서비스에서는 API/검색 결과로 대체.
  static const _busName = "강남역 버스정류장 1번";
  static const _busLat = 37.4979;
  static const _busLng = 127.0276;

  static const _subwayName = "역삼역 2번 출구";
  static const _subwayLat = 37.5013;
  static const _subwayLng = 127.0396;

  static const _walkName = "강남역 11번 출구";
  static const _walkLat = 37.4983;
  static const _walkLng = 127.0280;

  TransportType _selectedType = TransportType.walk;

  /// 선택된 이동 수단에 해당하는 `RouteStep` 생성.
  ///
  /// - 실외 AR 공통 화면은 `RouteStep`만으로도 UI/바인딩이 가능하도록 설계.
  RouteStep _stepFor(TransportType type) {
    switch (type) {
      case TransportType.bus:
        return RouteStep(
          type: TransportType.bus,
          stepType: StepType.arOutdoor,
          title: _busName,
          position: const LatLng(_busLat, _busLng),
        );
      case TransportType.subway:
        return RouteStep(
          type: TransportType.subway,
          stepType: StepType.arOutdoor,
          title: _subwayName,
          position: const LatLng(_subwayLat, _subwayLng),
        );
      case TransportType.walk:
        return RouteStep(
          type: TransportType.walk,
          stepType: StepType.arOutdoor,
          title: _walkName,
          position: const LatLng(_walkLat, _walkLng),
        );
    }
  }

  IconData _iconFor(TransportType type) {
    switch (type) {
      case TransportType.bus:
        return Icons.directions_bus_filled_rounded;
      case TransportType.subway:
        return Icons.subway_rounded;
      case TransportType.walk:
        return Icons.directions_walk_rounded;
    }
  }

  String _labelFor(TransportType type) {
    switch (type) {
      case TransportType.bus:
        return "버스";
      case TransportType.subway:
        return "지하철";
      case TransportType.walk:
        return "도보";
    }
  }

  void _startOutdoorAr() {
    // RouteStep을 arguments로 전달 → router.dart에서 OutdoorArScreen으로 매핑.
    final step = _stepFor(_selectedType);
    Navigator.pushNamed(context, '/outdoor_ar', arguments: step);
  }

  void _openArrived() {
    // 도착 화면 단독 테스트(AR 없이 UI/저장 로직 확인).
    final step = _stepFor(_selectedType);
    Navigator.pushNamed(
      context,
      '/destination_arrived',
      arguments: {
        'destination': step.title,
        'destinationPosition': step.position,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final step = _stepFor(_selectedType);
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      appBar: AppBar(
        title: const Text("AR 기능 테스트", style: AppTextStyles.title16Bold),
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: AppDecorations.card(radius: 18),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: AppColors.locationTint,
                      child: Icon(
                        _iconFor(_selectedType),
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "TransportType",
                            style: AppTextStyles.body12Muted,
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonHideUnderline(
                            child: DropdownButton<TransportType>(
                              value: _selectedType,
                              items: TransportType.values
                                  .map(
                                    (type) => DropdownMenuItem(
                                      value: type,
                                      child: Text(
                                        "${type.name} (${_labelFor(type)})",
                                      ),
                                    ),
                                  )
                                  .toList(growable: false),
                              onChanged: (value) {
                                if (value == null) return;
                                setState(() => _selectedType = value);
                              },
                            ),
                          ),
                        ],
                      ),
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
                    Text("목적지", style: AppTextStyles.body12Muted),
                    const SizedBox(height: 6),
                    Text(step.title, style: AppTextStyles.title16Bold),
                    const SizedBox(height: 14),
                    Text("좌표", style: AppTextStyles.body12Muted),
                    const SizedBox(height: 6),
                    Text(
                      "${step.position.latitude.toStringAsFixed(4)}, ${step.position.longitude.toStringAsFixed(4)}",
                      style: AppTextStyles.body13Bold.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _startOutdoorAr,
                icon: const Icon(Icons.view_in_ar, color: Colors.white),
                label: const Text(
                  "실외 AR 시작",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size(double.infinity, 54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _openArrived,
                icon: const Icon(Icons.check_circle_rounded),
                label: const Text("도착 화면 미리보기"),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  minimumSize: const Size(double.infinity, 54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  side: BorderSide(
                    color: AppColors.primary.withValues(alpha: 0.3),
                    width: 2,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () {
                  RouteManager.instance.startRoute(
                    RouteManager.buildSampleRoute(),
                  );
                },
                icon: const Icon(Icons.alt_route_rounded, color: Colors.white),
                label: const Text(
                  "샘플 경로 실행",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.black87,
                  minimumSize: const Size(double.infinity, 54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/indoor_ar_demo'),
                icon: const Icon(Icons.rocket_launch_rounded, color: Colors.white),
                label: const Text(
                  "실내 AR 시범 시연 (하드코딩)",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD64545),
                  minimumSize: const Size(double.infinity, 54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                "TIP: OutdoorArScreen 우측 상단 메뉴에서 TransportType을 바꾸면 UI가 즉시 변경됩니다.",
                style: AppTextStyles.muted13,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
