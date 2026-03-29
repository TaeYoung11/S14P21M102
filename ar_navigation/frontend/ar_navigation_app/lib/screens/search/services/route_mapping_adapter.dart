import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/route_api_models.dart';
import '../../ar/models/route_step.dart';
import '../../ar/models/step_type.dart';
import '../../ar/models/transport_type.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// 경로 매핑 어댑터: 다양한 API 응답에서 좌표 목록을 추출하고 가공한다.
class RouteMappingAdapter {
  /// TMap Walking GeoJSON 응답에서 좌표 목록을 추출한다.
  static List<MapPoint> extractFromWalkingGeoJson(Map<String, dynamic> geoJson) {
    final features = geoJson['features'];
    if (features is! List) return const [];

    final result = <MapPoint>[];
    for (final feature in features) {
      if (feature is! Map) continue;
      final geometry = feature['geometry'];
      if (geometry is! Map) continue;

      final geometryType = geometry['type'];
      final coordinates = geometry['coordinates'];

      if (geometryType == 'LineString' && coordinates is List) {
        for (final coord in coordinates) {
          final point = _toMapPointFromCoord(coord);
          if (point != null) result.add(point);
        }
      } else if (geometryType == 'MultiLineString' && coordinates is List) {
        for (final line in coordinates) {
          if (line is! List) continue;
          for (final coord in line) {
            final point = _toMapPointFromCoord(coord);
            if (point != null) result.add(point);
          }
        }
      }
    }

    return dedupePoints(result);
  }

  /// ODSay Lane Graphic 응답에서 좌표 목록을 추출한다.
  static List<MapPoint> extractFromLaneGraphic(Map<String, dynamic> laneGraphic) {
    if (kDebugMode) {
      debugPrint('[RouteMapping] extractFromLaneGraphic 시작: Keys=${laneGraphic.keys.join(',')}');
    }
    
    final result = <MapPoint>[];
    dynamic laneRoot = laneGraphic['result'];
    
    if (laneRoot == null && laneGraphic.containsKey('lane')) {
      laneRoot = laneGraphic;
    }

    if (laneGraphic.containsKey('error')) {
      if (kDebugMode) {
        debugPrint('[RouteMapping] ODSay API 에러 발생: ${laneGraphic['error']}');
      }
    }

    if (laneRoot == null) {
      if (kDebugMode) {
        debugPrint('[RouteMapping] laneRoot가 null입니다.');
      }
      return const [];
    }

    // result가 List인 경우 (일부 공공 API나 래퍼에서 발생 가능)
    final List<dynamic> lanesList;
    if (laneRoot is Map) {
      lanesList = _asMapList(laneRoot['lane']);
    } else if (laneRoot is List) {
      lanesList = laneRoot;
    } else {
      if (kDebugMode) {
        debugPrint('[RouteMapping] laneRoot의 형식이 올바르지 않음: ${laneRoot.runtimeType}');
      }
      return const [];
    }

    if (lanesList.isEmpty) {
      if (kDebugMode) {
        debugPrint('[RouteMapping] lane 데이터가 비어있습니다. laneRoot: $laneRoot');
      }
      return const [];
    }

    for (final lane in lanesList) {
      if (lane is! Map) continue;
      final sections = _asMapList(lane['section']);
      for (final section in sections) {
        final graphPos = _asMapList(section['graphPos']);
        for (final pos in graphPos) {
          final lng = _toDouble(pos['x'] ?? pos['lng'] ?? pos['lon']);
          final lat = _toDouble(pos['y'] ?? pos['lat']);
          if (lat != null && lng != null) {
            result.add(MapPoint(lat: lat, lng: lng));
          }
        }
      }
    }

    if (kDebugMode) {
      debugPrint('[RouteMapping] 추출된 총 좌표 개수: ${result.length}');
    }
    return dedupePoints(result);
  }

  /// 구간 정보를 바탕으로 보조 좌표를 생성한다 (직선 연결).
  static List<MapPoint> extractFromSegmentNodes(RouteSegmentDetail segment) {
    final points = <MapPoint>[];

    bool isValidCoord(double lat, double lng) {
      return lat >= 33.0 && lat <= 39.5 && lng >= 124.0 && lng <= 132.5;
    }

    void addPoint(double? lat, double? lng) {
      if (lat != null && lng != null && isValidCoord(lat, lng)) {
        points.add(MapPoint(lat: lat, lng: lng));
      }
    }

    addPoint(segment.startExitY ?? segment.startY, segment.startExitX ?? segment.startX);
    final orderedStations = [...segment.stations]
      ..sort((a, b) => a.index.compareTo(b.index));
    for (final station in orderedStations) {
      addPoint(station.y, station.x);
    }
    addPoint(segment.endExitY ?? segment.endY, segment.endExitX ?? segment.endX);

    return dedupePoints(points);
  }

  /// RouteSegmentDetail 리스트를 RouteStep 리스트로 변환한다.
  static List<RouteStep> buildRouteSteps(List<RouteSegmentDetail> segments, {String? destinationName}) {
    final steps = <RouteStep>[];

    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final isLastSegment = (i == segments.length - 1);
      final transportType = _mapTrafficToTransport(segment.trafficType);
      final startPos = LatLng(
        segment.startExitY ?? segment.startY ?? 0,
        segment.startExitX ?? segment.startX ?? 0,
      );
      final endPos = LatLng(
        segment.endExitY ?? segment.endY ?? 0,
        segment.endExitX ?? segment.endX ?? 0,
      );

      if (segment.trafficType == 3) {
        // 도보 구간
        // 환승 시 같은 정류장(도보 0~30m)이면 도보 스텝을 생략하여
        // 불필요한 AR 도보 화면이 뜨지 않도록 합니다.
        final isTransferWalk = i > 0 && i < segments.length - 1;
        if (isTransferWalk && segment.distance <= 30) {
          continue;
        }

        String title = segment.endName ?? '경유지';

        if (isLastSegment && destinationName != null) {
          title = destinationName;
        } else if (i < segments.length - 1) {
          final nextSeg = segments[i + 1];
          title = nextSeg.startName ?? segment.endName ?? '경유지';
        }

        steps.add(RouteStep(
          type: TransportType.walk,
          stepType: StepType.arOutdoor,
          title: title,
          position: endPos,
          segment: segment,
        ));
      } else {
        // 대중교통 구간: 탑승 -> 이동 -> 하차
        steps.add(RouteStep(
          type: transportType,
          stepType: StepType.boarding,
          title: segment.startName ?? '탑승지',
          position: startPos,
          segment: segment,
        ));
        steps.add(RouteStep(
          type: transportType,
          stepType: StepType.riding,
          title: '${segment.laneName ?? "대중교통"} 이동',
          position: endPos, // 하차지 근처
          segment: segment,
        ));
        steps.add(RouteStep(
          type: transportType,
          stepType: StepType.alight,
          title: segment.endName ?? '하차지',
          position: endPos,
          segment: segment,
        ));
      }
    }

    // 마지막 목적지 단계 추가
    if (steps.isNotEmpty) {
      final lastStep = steps.last;
      steps.add(RouteStep(
        type: TransportType.walk,
        stepType: StepType.destination,
        title: destinationName ?? lastStep.title,
        position: lastStep.position,
        segment: lastStep.segment,
      ));
    }

    return steps;
  }

  static TransportType _mapTrafficToTransport(int trafficType) {
    switch (trafficType) {
      case 1:
        return TransportType.subway;
      case 2:
        return TransportType.bus;
      default:
        return TransportType.walk;
    }
  }

  /// 좌표 중복 제거
  static List<MapPoint> dedupePoints(List<MapPoint> source) {
    final result = <MapPoint>[];
    for (final point in source) {
      if (result.isEmpty) {
        result.add(point);
        continue;
      }
      final last = result.last;
      final isSameLat = (last.lat - point.lat).abs() < 0.000001;
      final isSameLng = (last.lng - point.lng).abs() < 0.000001;
      if (!isSameLat || !isSameLng) {
        result.add(point);
      }
    }
    return result;
  }

  /// 두 지점 사이의 거리(미터) 계산 (Haversine formula)
  static double distanceMeters(MapPoint a, MapPoint b) {
    const earthRadius = 6371000.0;
    final lat1 = a.lat * (pi / 180.0);
    final lat2 = b.lat * (pi / 180.0);
    final dLat = (b.lat - a.lat) * (pi / 180.0);
    final dLng = (b.lng - a.lng) * (pi / 180.0);

    final h = (sin(dLat / 2) * sin(dLat / 2)) +
        cos(lat1) * cos(lat2) * (sin(dLng / 2) * sin(dLng / 2));
    final c = 2 * atan2(sqrt(h), sqrt(1 - h));
    return earthRadius * c;
  }

  /// 구간 정보를 Walking GeoJSON 형식으로 변환 (지도 호환용)
  static Map<String, dynamic> extractGeoJsonFromSegments(List<RouteSegmentDetail> segments) {
    final coordinates = <List<double>>[];
    for (final segment in segments) {
      // 고정밀 좌표(pathPoints)가 있으면 우선적으로 사용하고, 없으면 정류장 노드 기반 직선 연결 사용
      final points = (segment.pathPoints != null && segment.pathPoints!.isNotEmpty)
          ? segment.pathPoints!
          : extractFromSegmentNodes(segment);
          
      for (final p in points) {
        coordinates.add([p.lng, p.lat]);
      }
    }
    return {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'geometry': {
            'type': 'LineString',
            'coordinates': coordinates,
          },
          'properties': {},
        }
      ],
    };
  }

  static MapPoint? _toMapPointFromCoord(dynamic coord) {
    if (coord is! List || coord.length < 2) return null;
    final lng = _toDouble(coord[0]);
    final lat = _toDouble(coord[1]);
    if (lat == null || lng == null) return null;
    return MapPoint(lat: lat, lng: lng);
  }

  static List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is List) {
      return value.whereType<Map>().map((item) => item.cast<String, dynamic>()).toList();
    }
    if (value is Map) {
      return value.values.whereType<Map>().map((item) => item.cast<String, dynamic>()).toList();
    }
    return const [];
  }

  static double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }
}
