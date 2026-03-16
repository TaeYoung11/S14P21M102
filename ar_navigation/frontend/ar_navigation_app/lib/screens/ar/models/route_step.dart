import 'package:geolocator/geolocator.dart';

import 'transport_type.dart';

/// 화면 전환 및 UI 바인딩을 위한 교통 안내 단계 데이터.
///
/// - BUS / SUBWAY / WALK 공통 실외 AR 화면에서 사용
/// - `Navigator.pushNamed(..., arguments: RouteStep)` 형태로 라우팅 가능
/// - 필요한 경우 상위 플로우(탑승/이동/하차 등)로 확장 가능
class RouteStep {
  final TransportType transportType;
  final String destination;
  final Position destinationPosition;

  const RouteStep({
    required this.transportType,
    required this.destination,
    required this.destinationPosition,
  });
}
