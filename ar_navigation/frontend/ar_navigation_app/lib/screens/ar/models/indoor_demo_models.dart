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
      label: "지하철 역 입구",
      coordinate: ArCoordinate(0, 0, 0),
      instruction: "지하철 역 입구로 진입하세요.",
    ),
    ArPathPoint(
      label: "개찰구1",
      coordinate: ArCoordinate(0, 0, 2),
      instruction: "첫 번째 개찰구 방향으로 이동하세요.",
    ),
    ArPathPoint(
      label: "개찰구2",
      coordinate: ArCoordinate(0, 0, 4),
      instruction: "두 번째 개찰구 방향으로 이동하세요.",
    ),
    ArPathPoint(
      label: "개찰구 우",
      coordinate: ArCoordinate(2, 0, 4),
      instruction: "우측 개찰구로 이동하세요.",
    ),
    ArPathPoint(
      label: "개찰구 좌",
      coordinate: ArCoordinate(-2, 0, 4),
      instruction: "좌측 개찰구로 이동하세요.",
    ),
    ArPathPoint(
      label: "지하철 문",
      coordinate: ArCoordinate(0, 0, 10),
      instruction: "지하철 문 앞(도착)으로 가세요.",
    ),
  ];
}
