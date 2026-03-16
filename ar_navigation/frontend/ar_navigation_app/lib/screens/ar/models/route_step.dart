import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'step_type.dart';
import 'transport_type.dart';

/// 경로(Route)를 "단계" 단위로 표현하는 모델.
///
/// - `RouteManager`가 `steps`/`currentIndex`로 현재 단계를 관리합니다.
/// - 각 단계는 `(type + stepType)` 조합으로 어떤 화면을 보여줄지 결정합니다.
///
/// 예)
/// - `WALK + AR_OUTDOOR` → `OutdoorArScreen`
/// - `SUBWAY + AR_INDOOR` → `IndoorArScreen`
/// - `BUS + BOARDING` → `BoardingConfirmScreen`
class RouteStep {
  final TransportType type;
  final StepType stepType;

  /// UI 표시용 타이틀(목적지/정류장/역/안내 문구 등).
  final String title;

  /// 단계의 기준 좌표(AR 목적지/정류장/역 위치 등).
  final LatLng position;

  const RouteStep({
    required this.type,
    required this.stepType,
    required this.title,
    required this.position,
  });
}
