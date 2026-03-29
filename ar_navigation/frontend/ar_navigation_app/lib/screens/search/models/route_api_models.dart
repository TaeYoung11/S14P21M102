/// 지도상에 표시할 위경도 점 모델.
class MapPoint {
  const MapPoint({required this.lat, required this.lng});

  final double lat;
  final double lng;

  Map<String, double> toJson() => {'lat': lat, 'lng': lng};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapPoint &&
          runtimeType == other.runtimeType &&
          (lat - other.lat).abs() < 1e-7 &&
          (lng - other.lng).abs() < 1e-7;

  @override
  int get hashCode => lat.hashCode ^ lng.hashCode;
}

/// 출발지/도착지 텍스트와 좌표를 함께 보관하는 공통 모델.
class RouteLocation {
  const RouteLocation({required this.name, this.detail, this.lat, this.lng});

  final String name;
  final String? detail;
  final double? lat;
  final double? lng;

  bool get hasCoordinates => lat != null && lng != null;

  factory RouteLocation.fromPlaceCandidate(Map<String, String?> candidate) {
    return RouteLocation(
      name: (candidate['name'] ?? '').trim(),
      detail: candidate['detail']?.trim(),
      lat: double.tryParse(candidate['lat'] ?? ''),
      lng: double.tryParse(candidate['lng'] ?? ''),
    );
  }

  RouteLocation copyWith({
    String? name,
    String? detail,
    double? lat,
    double? lng,
  }) {
    return RouteLocation(
      name: name ?? this.name,
      detail: detail ?? this.detail,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
    );
  }
}

/// 홈 화면에서 경로 선택 화면으로 진입할 때 사용하는 인자.
class RouteSelectionArguments {
  const RouteSelectionArguments({
    this.initialStart = '',
    this.initialDestination = '',
    this.initialStartLocation,
    this.initialDestinationLocation,
  });

  final String initialStart;
  final String initialDestination;
  final RouteLocation? initialStartLocation;
  final RouteLocation? initialDestinationLocation;
}

/// 경로 목록에서 선택한 항목을 상세 화면으로 전달할 때 사용하는 인자.
class RouteDetailArguments {
  const RouteDetailArguments({
    required this.start,
    required this.destination,
    required this.selectedRoute,
  });

  final RouteLocation start;
  final RouteLocation destination;
  final RoutePathSummary selectedRoute;
}

/// 경로 목록 응답의 요약 구간 정보.
class RouteSegmentSummary {
  const RouteSegmentSummary({
    required this.trafficType,
    required this.sectionTime,
    required this.distance,
    this.startName,
    this.endName,
    this.laneName,
    this.startX,
    this.startY,
    this.endX,
    this.endY,
    this.startExitNo,
    this.endExitNo,
  });

  final int trafficType;
  final int sectionTime;
  final int distance;
  final String? startName;
  final String? endName;
  final String? laneName;
  final double? startX;
  final double? startY;
  final double? endX;
  final double? endY;
  final String? startExitNo;
  final String? endExitNo;

  factory RouteSegmentSummary.fromJson(Map<String, dynamic> json) {
    return RouteSegmentSummary(
      trafficType: _readInt(json['traffic_type']),
      sectionTime: _readInt(json['section_time']),
      distance: _readInt(json['distance']),
      startName: _readString(json['start_name']),
      endName: _readString(json['end_name']),
      laneName: _readString(json['lane_name']),
      startX: _tryReadDouble(json['start_x']),
      startY: _tryReadDouble(json['start_y']),
      endX: _tryReadDouble(json['end_x']),
      endY: _tryReadDouble(json['end_y']),
      startExitNo: _readString(json['start_exit_no'] ?? json['startExitNo'] ?? json['start_exit_name']),
      endExitNo: _readString(json['end_exit_no'] ?? json['endExitNo'] ?? json['end_exit_name']),
    );
  }
}

/// 경로 목록 카드 렌더링에 필요한 핵심 요약 정보.
class RoutePathSummary {
  const RoutePathSummary({
    required this.pathIndex,
    required this.pathType,
    required this.totalTime,
    required this.totalDistance,
    required this.totalFare,
    required this.totalWalk,
    required this.busCount,
    required this.subwayCount,
    required this.firstStart,
    required this.lastEnd,
    required this.segments,
  });

  final int pathIndex;
  final int pathType;
  final int totalTime;
  final double totalDistance;
  final int totalFare;
  final int totalWalk;
  final int busCount;
  final int subwayCount;
  final String firstStart;
  final String lastEnd;
  final List<RouteSegmentSummary> segments;

  /// 카드 표시에 필요한 환승 횟수를 버스/지하철 구간 수로 계산한다.
  int get transferCount {
    final vehicleSegments = busCount + subwayCount;
    return vehicleSegments > 0 ? vehicleSegments - 1 : 0;
  }

  factory RoutePathSummary.fromJson(Map<String, dynamic> json) {
    final segmentsRaw = json['segments'];
    return RoutePathSummary(
      pathIndex: _readInt(json['path_index']),
      pathType: _readInt(json['path_type']),
      totalTime: _readInt(json['total_time']),
      totalDistance: _readDouble(json['total_distance']),
      totalFare: _readInt(json['total_fare']),
      totalWalk: _readInt(json['total_walk']),
      busCount: _readInt(json['bus_count']),
      subwayCount: _readInt(json['subway_count']),
      firstStart: _readString(json['first_start']) ?? '',
      lastEnd: _readString(json['last_end']) ?? '',
      segments: segmentsRaw is List
          ? segmentsRaw
                .whereType<Map>()
                .map(
                  (item) => RouteSegmentSummary.fromJson(
                    item.cast<String, dynamic>(),
                  ),
                )
                .toList()
          : const [],
    );
  }
}

/// /route 목록 API 최상위 응답.
class RouteListResponse {
  const RouteListResponse({required this.paths});

  final List<RoutePathSummary> paths;

  factory RouteListResponse.fromJson(Map<String, dynamic> json) {
    // 백엔드 응답이 {paths:[...]} 또는 {transit:{paths:[...]}} 둘 다 올 수 있어 호환 처리한다.
    dynamic pathsRaw = json['paths'];
    if (pathsRaw is! List) {
      final transit = json['transit'];
      if (transit is Map) {
        pathsRaw = transit['paths'];
      }
    }

    final parsedPaths = pathsRaw is List
        ? pathsRaw
              .whereType<Map>()
              .map(
                (item) => RoutePathSummary.fromJson(item.cast<String, dynamic>()),
              )
              .toList()
        : <RoutePathSummary>[];

    if (parsedPaths.isNotEmpty) {
      return RouteListResponse(paths: parsedPaths);
    }

    final walkingOnly = _buildWalkingOnlyPath(json['walking']);
    if (walkingOnly != null) {
      return RouteListResponse(paths: [walkingOnly]);
    }

    return RouteListResponse(
      paths: const [],
    );
  }
}

RoutePathSummary? _buildWalkingOnlyPath(dynamic walking) {
  if (walking is! Map) {
    return null;
  }

  final features = walking['features'];
  if (features is! List || features.isEmpty) {
    return null;
  }

  Map<String, dynamic>? summaryProps;
  for (final feature in features) {
    if (feature is! Map) {
      continue;
    }
    final props = feature['properties'];
    if (props is! Map) {
      continue;
    }

    final propsMap = props.cast<String, dynamic>();
    if (propsMap.containsKey('totalTime') || propsMap.containsKey('totalDistance')) {
      summaryProps = propsMap;
      break;
    }
  }

  if (summaryProps == null) {
    return null;
  }

  final totalDistance = _readInt(summaryProps['totalDistance']);
  final totalTimeSec = _readInt(summaryProps['totalTime']);
  final totalMinutes = totalTimeSec > 0 ? (totalTimeSec + 59) ~/ 60 : 0;

  return RoutePathSummary(
    pathIndex: -1,
    pathType: 3,
    totalTime: totalMinutes,
    totalDistance: totalDistance.toDouble(),
    totalFare: 0,
    totalWalk: totalDistance,
    busCount: 0,
    subwayCount: 0,
    firstStart: '출발지',
    lastEnd: '목적지',
    segments: [
      RouteSegmentSummary(
        trafficType: 3,
        sectionTime: totalMinutes,
        distance: totalDistance,
        startName: '출발지',
        endName: '목적지',
        laneName: null,
      ),
    ],
  );
}

/// 상세 API에서 제공하는 정류장/역 waypoint 정보.
class RouteStation {
  const RouteStation({
    required this.index,
    required this.name,
    required this.x,
    required this.y,
    this.stationId,
    this.localStationId,
    this.arsId,
  });

  final int index;
  final String name;
  final double x;
  final double y;
  final int? stationId;
  final String? localStationId;
  final String? arsId;

  factory RouteStation.fromJson(Map<String, dynamic> json) {
    return RouteStation(
      index: _readInt(json['index']),
      name: _readString(json['name']) ?? '',
      x: _readDouble(json['x']),
      y: _readDouble(json['y']),
      stationId: _tryReadInt(json['station_id']),
      localStationId: _readString(json['local_station_id']),
      arsId: _readString(json['ars_id']),
    );
  }
}

/// 상세 API의 구간 데이터.
class RouteSegmentDetail {
  const RouteSegmentDetail({
    required this.trafficType,
    required this.sectionTime,
    required this.distance,
    required this.stations,
    this.startName,
    this.endName,
    this.laneName,
    this.startX,
    this.startY,
    this.endX,
    this.endY,
    this.startExitNo,
    this.endExitNo,
    this.startExitX,
    this.startExitY,
    this.endExitX,
    this.endExitY,
    this.stationId,
    this.busId,
    this.busLocalId,
    this.localStationId,
    this.arsId,
    this.mapObject,
    this.pathPoints,
  });

  final int trafficType;
  final int sectionTime;
  final int distance;
  final String? startName;
  final String? endName;
  final String? laneName;
  final double? startX;
  final double? startY;
  final double? endX;
  final double? endY;
  final String? startExitNo;
  final String? endExitNo;
  final List<RouteStation> stations;
  final double? startExitX;
  final double? startExitY;
  final double? endExitX;
  final double? endExitY;
  final int? stationId;
  final int? busId;
  final String? busLocalId;
  final String? localStationId;
  final String? arsId;
  final String? mapObject;
  final List<MapPoint>? pathPoints;

  RouteSegmentDetail copyWith({
    List<MapPoint>? pathPoints,
    double? startX,
    double? startY,
    double? endX,
    double? endY,
    String? startExitNo,
    String? endExitNo,
    double? startExitX,
    double? startExitY,
    double? endExitX,
    double? endExitY,
  }) {
    return RouteSegmentDetail(
      trafficType: trafficType,
      sectionTime: sectionTime,
      distance: distance,
      stations: stations,
      startName: startName,
      endName: endName,
      laneName: laneName,
      startX: startX ?? this.startX,
      startY: startY ?? this.startY,
      endX: endX ?? this.endX,
      endY: endY ?? this.endY,
      startExitNo: startExitNo ?? this.startExitNo,
      endExitNo: endExitNo ?? this.endExitNo,
      startExitX: startExitX ?? this.startExitX,
      startExitY: startExitY ?? this.startExitY,
      endExitX: endExitX ?? this.endExitX,
      endExitY: endExitY ?? this.endExitY,
      stationId: stationId,
      busId: busId,
      busLocalId: busLocalId,
      localStationId: localStationId,
      arsId: arsId,
      mapObject: mapObject,
      pathPoints: pathPoints ?? this.pathPoints,
    );
  }


  factory RouteSegmentDetail.fromJson(Map<String, dynamic> json) {
    final stationsRaw = json['stations'];
    return RouteSegmentDetail(
      trafficType: _readInt(json['traffic_type']),
      sectionTime: _readInt(json['section_time']),
      distance: _readInt(json['distance']),
      startName: _readString(json['start_name']),
      endName: _readString(json['end_name']),
      laneName: _readString(json['lane_name']),
      startX: _tryReadDouble(json['start_x']),
      startY: _tryReadDouble(json['start_y']),
      endX: _tryReadDouble(json['end_x']),
      endY: _tryReadDouble(json['end_y']),
      startExitNo: _readString(json['start_exit_no'] ?? json['startExitNo'] ?? json['start_exit_name']),
      endExitNo: _readString(json['end_exit_no'] ?? json['endExitNo'] ?? json['end_exit_name']),
      stations: stationsRaw is List
          ? stationsRaw
                .whereType<Map>()
                .map(
                  (item) => RouteStation.fromJson(item.cast<String, dynamic>()),
                )
                .toList()
          : const [],
      startExitX: _tryReadDouble(json['start_exit_x']),
      startExitY: _tryReadDouble(json['start_exit_y']),
      endExitX: _tryReadDouble(json['end_exit_x']),
      endExitY: _tryReadDouble(json['end_exit_y']),
      stationId: _tryReadInt(json['station_id']),
      busId: _tryReadInt(json['bus_id']),
      busLocalId: _readString(json['bus_local_id']),
      localStationId: _readString(json['local_station_id']),
      arsId: _readString(json['ars_id']),
      mapObject: _readString(json['map_object']),
    );
  }
}

/// /route/detail API 최상위 응답.
class RouteDetailResponse {
  const RouteDetailResponse({
    required this.pathIndex,
    required this.pathType,
    required this.totalTime,
    required this.totalFare,
    required this.totalWalk,
    required this.segments,
  });

  final int pathIndex;
  final int pathType;
  final int totalTime;
  final int totalFare;
  final int totalWalk;
  final List<RouteSegmentDetail> segments;
  
  RouteDetailResponse copyWith({
    List<RouteSegmentDetail>? segments,
  }) {
    return RouteDetailResponse(
      pathIndex: pathIndex,
      pathType: pathType,
      totalTime: totalTime,
      totalFare: totalFare,
      totalWalk: totalWalk,
      segments: segments ?? this.segments,
    );
  }

  factory RouteDetailResponse.fromJson(Map<String, dynamic> json) {
    final segmentsRaw = json['segments'];
    return RouteDetailResponse(
      pathIndex: _readInt(json['path_index']),
      pathType: _readInt(json['path_type']),
      totalTime: _readInt(json['total_time']),
      totalFare: _readInt(json['total_fare']),
      totalWalk: _readInt(json['total_walk']),
      segments: segmentsRaw is List
          ? segmentsRaw
                .whereType<Map>()
                .map(
                  (item) =>
                      RouteSegmentDetail.fromJson(item.cast<String, dynamic>()),
                )
                .toList()
          : const [],
    );
  }
}

// 백엔드 응답 타입이 int/double/string으로 섞여 들어와도 안전하게 파싱한다.
int _readInt(dynamic value) {
  if (value is int) {
    return value;
  }
  if (value is double) {
    return value.round();
  }
  if (value is String) {
    return int.tryParse(value) ?? 0;
  }
  return 0;
}

int? _tryReadInt(dynamic value) {
  if (value == null) {
    return null;
  }
  if (value is int) {
    return value;
  }
  if (value is double) {
    return value.round();
  }
  if (value is String) {
    return int.tryParse(value);
  }
  return null;
}

double _readDouble(dynamic value) {
  if (value is double) {
    return value;
  }
  if (value is int) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value) ?? 0;
  }
  return 0;
}

double? _tryReadDouble(dynamic value) {
  if (value == null) {
    return null;
  }
  if (value is double) {
    return value;
  }
  if (value is int) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value);
  }
  return null;
}

String? _readString(dynamic value) {
  if (value == null) {
    return null;
  }
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}
