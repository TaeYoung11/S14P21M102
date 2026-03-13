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
}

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

class RouteSegmentSummary {
  const RouteSegmentSummary({
    required this.trafficType,
    required this.sectionTime,
    required this.distance,
    this.startName,
    this.endName,
    this.laneName,
  });

  final int trafficType;
  final int sectionTime;
  final int distance;
  final String? startName;
  final String? endName;
  final String? laneName;

  factory RouteSegmentSummary.fromJson(Map<String, dynamic> json) {
    return RouteSegmentSummary(
      trafficType: _readInt(json['traffic_type']),
      sectionTime: _readInt(json['section_time']),
      distance: _readInt(json['distance']),
      startName: _readString(json['start_name']),
      endName: _readString(json['end_name']),
      laneName: _readString(json['lane_name']),
    );
  }
}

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

class RouteListResponse {
  const RouteListResponse({required this.paths});

  final List<RoutePathSummary> paths;

  factory RouteListResponse.fromJson(Map<String, dynamic> json) {
    final pathsRaw = json['paths'];
    return RouteListResponse(
      paths: pathsRaw is List
          ? pathsRaw
                .whereType<Map>()
                .map(
                  (item) =>
                      RoutePathSummary.fromJson(item.cast<String, dynamic>()),
                )
                .toList()
          : const [],
    );
  }
}

class RouteStation {
  const RouteStation({
    required this.index,
    required this.name,
    required this.x,
    required this.y,
    this.stationId,
  });

  final int index;
  final String name;
  final double x;
  final double y;
  final int? stationId;

  factory RouteStation.fromJson(Map<String, dynamic> json) {
    return RouteStation(
      index: _readInt(json['index']),
      name: _readString(json['name']) ?? '',
      x: _readDouble(json['x']),
      y: _readDouble(json['y']),
      stationId: _tryReadInt(json['station_id']),
    );
  }
}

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
    this.startExitX,
    this.startExitY,
    this.endExitX,
    this.endExitY,
    this.stationId,
    this.busId,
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
  final List<RouteStation> stations;
  final double? startExitX;
  final double? startExitY;
  final double? endExitX;
  final double? endExitY;
  final int? stationId;
  final int? busId;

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
    );
  }
}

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
