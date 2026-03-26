import 'dart:math';

class ArCoordinate {
  final double x, y, z;
  const ArCoordinate(this.x, this.y, this.z);

  double distanceTo(ArCoordinate other) {
    return sqrt(
      pow(x - other.x, 2) + pow(y - other.y, 2) + pow(z - other.z, 2),
    );
  }
}

class ArPathPoint {
  final String label;
  final ArCoordinate coordinate;
  final String instruction;
  final bool isTriggered;

  const ArPathPoint({
    required this.label,
    required this.coordinate,
    required this.instruction,
    this.isTriggered = false,
  });

  ArPathPoint copyWith({bool? isTriggered}) {
    return ArPathPoint(
      label: label,
      coordinate: coordinate,
      instruction: instruction,
      isTriggered: isTriggered ?? this.isTriggered,
    );
  }
}

class IndoorArDemoData {
  static const List<ArPathPoint> defaultPath = [
    ArPathPoint(
      label: "안내 시작",
      coordinate: ArCoordinate(0, 0, 0),
      instruction: "안내를 시작합니다. 직진하세요.",
    ),
    ArPathPoint(
      label: "좌회전 지점",
      coordinate: ArCoordinate(0, 0, 15),
      instruction: "15m 이동 후 좌회전하세요.",
    ),
    ArPathPoint(
      label: "우회전 지점",
      coordinate: ArCoordinate(-10, 0, 15),
      instruction: "10m 이동 후 우회전하세요.",
    ),
    ArPathPoint(
      label: "두 번째 우회전 지점",
      coordinate: ArCoordinate(-10, 0, 25),
      instruction: "10m 이동 후 우회전하세요.",
    ),
    ArPathPoint(
      label: "좌회전 지점 (장거리)",
      coordinate: ArCoordinate(20, 0, 25),
      instruction: "30m 이동 후 좌회전하세요.",
    ),
    ArPathPoint(
      label: "마지막 좌회전 지점",
      coordinate: ArCoordinate(20, 0, 28),
      instruction: "3m 이동 후 좌회전하세요.",
    ),
    ArPathPoint(
      label: "목적지 (지하철 문)",
      coordinate: ArCoordinate(10, 0, 28),
      instruction: "10m 이동 후 도착입니다. 안내를 종료합니다.",
    ),
  ];
}
