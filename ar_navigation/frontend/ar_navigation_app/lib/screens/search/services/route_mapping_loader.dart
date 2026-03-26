import 'package:flutter/foundation.dart';
import '../models/route_api_models.dart';
import 'route_api_service.dart';
import 'route_mapping_adapter.dart';

/// 지도에 그릴 폴리라인 세그먼트 데이터.
class MapPolylineSegment {
  const MapPolylineSegment({
    required this.trafficType,
    required this.points,
    required this.color,
  });

  final int trafficType;
  final List<MapPoint> points;
  final String color;
}

/// RouteSegmentDetail 리스트에 대한 실제 이동 경로(좌표) 로딩을 담당한다.
class RouteMappingLoader {
  RouteMappingLoader({RouteApiService? api}) : _api = api ?? RouteApiService();

  final RouteApiService _api;

  /// 전체 경로 상세의 모든 구간에 대해 고정밀 좌표(pathPoints)가 포함된 세그먼트 리스트를 반환한다.
  Future<List<RouteSegmentDetail>> loadDetailedSegments(
    RouteDetailResponse detail, {
    RouteLocation? start,
    RouteLocation? destination,
  }) async {
    final updatedSegments = <RouteSegmentDetail>[];

    for (var i = 0; i < detail.segments.length; i++) {
      final points = await loadSegmentPoints(
        detail,
        i,
        startLocation: start,
        destLocation: destination,
      );
      
      var seg = detail.segments[i].copyWith(pathPoints: points);
      
      // 고정밀 좌표 데이터가 있는 경우, 아직 비어있는 구간 시작/끝 좌표를 보정한다.
      if (points.isNotEmpty) {
        if (seg.startY == null || seg.startX == null || (seg.startY == 0 && seg.startX == 0)) {
          seg = seg.copyWith(startY: points.first.lat, startX: points.first.lng);
        }
        if (seg.endY == null || seg.endX == null || (seg.endY == 0 && seg.endX == 0)) {
          seg = seg.copyWith(endY: points.last.lat, endX: points.last.lng);
        }
      }
      
      updatedSegments.add(seg);
    }

    return updatedSegments;
  }

  /// 전체 경로 상세의 모든 구간에 대해 좌표 데이터를 로드한다. (MapPolylineSegment 형식)
  Future<List<MapPolylineSegment>> loadAll(
    RouteDetailResponse detail, {
    RouteLocation? start,
    RouteLocation? destination,
    required String Function(int trafficType, String? laneName) colorMapper,
  }) async {
    final results = <MapPolylineSegment>[];

    for (var i = 0; i < detail.segments.length; i++) {
      final segment = detail.segments[i];
      final points = await loadSegmentPoints(
        detail,
        i,
        startLocation: start,
        destLocation: destination,
      );

      if (points.isNotEmpty) {
        results.add(MapPolylineSegment(
          trafficType: segment.trafficType,
          points: points,
          color: colorMapper(segment.trafficType, segment.laneName),
        ));
      }
    }

    return results;
  }

  /// 단일 구간에 대해 최적의 좌표 데이터를 로드한다.
  Future<List<MapPoint>> loadSegmentPoints(
    RouteDetailResponse detail,
    int index, {
    RouteLocation? startLocation,
    RouteLocation? destLocation,
  }) async {
    final segment = detail.segments[index];

    // 1. 대중교통(지하철/버스): ODSay Lane Graphic 시도
    final String? rawMapObject = segment.mapObject?.trim();
    if ((segment.trafficType == 1 || segment.trafficType == 2) &&
        rawMapObject != null &&
        rawMapObject.isNotEmpty) {
      
      String mapObject = rawMapObject;
      // mapObject가 여러 이동수단 구간이 합쳐진 형태(@구분)인 경우, 현재 세그먼트에 해당하는 부분만 추출
      if (rawMapObject.contains('@')) {
        final parts = rawMapObject.split('@');
        final isBaseXPresent = parts[0].split(':').length <= 2;
        final String baseX = isBaseXPresent ? parts[0] : '0:0';
        final int startPartIdx = isBaseXPresent ? 1 : 0;

        for (int i = startPartIdx; i < parts.length; i++) {
          final part = parts[i];
          final fields = part.split(':');
          if (fields.length >= 2) {
            final id = int.tryParse(fields[0]);
            final cls = fields[1]; // '1':버스, '2':지하철

            bool isMatched = false;
            if (segment.trafficType == 1 && cls == '2') {
              // 지하철: 호선 번호 매칭 시도 혹은 유일한 지하철 구간인 경우 매칭
              if (id != null && (segment.laneName?.contains(id.toString()) ?? true)) {
                isMatched = true;
              }
            } else if (segment.trafficType == 2 && cls == '1') {
              // 버스: busId 매칭
              if (id != null && id == segment.busId) {
                isMatched = true;
              }
            }

            if (isMatched) {
              mapObject = '$baseX@$part';
              break;
            }
          }
        }
      }

      try {
        if (kDebugMode) {
          debugPrint('[RouteMapping] 구간($index): ODSay Lane Graphic 호출 시작 (mapObject: $mapObject)');
        }
        final laneGraphic = await _api.searchLaneGraphic(mapObject: mapObject);
        final points = RouteMappingAdapter.extractFromLaneGraphic(laneGraphic);
        if (points.isNotEmpty) {
          if (kDebugMode) {
            debugPrint('[RouteMapping] 구간($index): ODSay Lane Graphic 로드 성공 - ${points.length}개 좌표');
          }
          return points;
        } else {
          if (kDebugMode) {
            debugPrint('[RouteMapping] 구간($index): ODSay Lane Graphic 응답에서 좌표 추출 실패');
          }
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[RouteMapping] 구간($index): ODSay Lane Graphic 호출 중 요류 발생: $e');
        }
      }
    }

    // 2. 도보: TMap Walking 시도
    if (segment.trafficType == 3) {
      final endpoints = _resolveSegmentEndpoints(
        detail,
        index,
        startLocation: startLocation,
        destLocation: destLocation,
      );
      if (endpoints != null) {
        try {
          if (kDebugMode) {
            debugPrint('[RouteMapping] 구간($index): TMap Walking 호출 시작 (${endpoints.$1}, ${endpoints.$2} -> ${endpoints.$3}, ${endpoints.$4})');
          }
          final geoJson = await _api.searchWalkingRoute(
            start: RouteLocation(name: '시작', lat: endpoints.$1, lng: endpoints.$2),
            destination: RouteLocation(name: '종료', lat: endpoints.$3, lng: endpoints.$4),
          );
          final points = RouteMappingAdapter.extractFromWalkingGeoJson(geoJson);
          if (points.isNotEmpty) {
            if (kDebugMode) {
              debugPrint('[RouteMapping] 구간($index): TMap Walking 로드 성공 - ${points.length}개 좌표');
            }
            return points;
          } else {
            if (kDebugMode) {
              debugPrint('[RouteMapping] 구간($index): TMap Walking 응답에서 좌표 추출 실패');
            }
          }
        } catch (e) {
          if (kDebugMode) {
            debugPrint('[RouteMapping] 구간($index): TMap Walking 호출 중 오류 발생: $e');
          }
        }
      }
    }

    // 3. 버스 폴백: 장거리 버스인데 Lane Graphic이 없으면 보정 시도 (Walking API 활용)
    if (segment.trafficType == 2 && segment.distance >= 1000) {
      final endpoints = _resolveSegmentEndpoints(
        detail,
        index,
        startLocation: startLocation,
        destLocation: destLocation,
      );
      if (endpoints != null) {
        try {
          if (kDebugMode) {
            debugPrint('[RouteMapping] 구간($index): 버스 경로 폴백(TMap) 호출 시작');
          }
          final geoJson = await _api.searchWalkingRoute(
            start: RouteLocation(name: '버스 시작', lat: endpoints.$1, lng: endpoints.$2),
            destination: RouteLocation(name: '버스 종료', lat: endpoints.$3, lng: endpoints.$4),
          );
          final points = RouteMappingAdapter.extractFromWalkingGeoJson(geoJson);
          if (points.isNotEmpty) {
            if (kDebugMode) {
              debugPrint('[RouteMapping] 구간($index): 버스 경로 폴백 로드 성공');
            }
            return points;
          }
        } catch (_) {}
      }
    }

    // 4. 최종 폴백: 구간 노드(시작, 중간 정류장, 끝) 기반 직선 연결
    if (kDebugMode) {
      debugPrint('[RouteMapping] 구간($index): 최종 폴백 (정류장 노드 기반 직선 연결) 사용');
    }
    return RouteMappingAdapter.extractFromSegmentNodes(segment);
  }

  /// 구간의 시작점과 끝점 좌표를 결정한다.
  (double, double, double, double)? _resolveSegmentEndpoints(
    RouteDetailResponse detail,
    int index, {
    RouteLocation? startLocation,
    RouteLocation? destLocation,
  }) {
    final segment = detail.segments[index];

    double? sy = segment.startY;
    double? sx = segment.startX;
    double? ey = segment.endY;
    double? ex = segment.endX;

    // [보정] 도보 구간인 경우, 인접한 지하철 구간의 출구 좌표가 있으면 이를 최우선으로 사용한다.
    if (segment.trafficType == 3) {
      // 1. 다음 구간이 지하철이고 진입 출구가 있는 경우 -> 목적지를 출구 좌표로 변경
      if (index + 1 < detail.segments.length) {
        final next = detail.segments[index + 1];
        if (next.trafficType == 1 && next.startExitX != null && next.startExitY != null) {
          ex = next.startExitX;
          ey = next.startExitY;
        }
      }
      // 2. 이전 구간이 지하철이고 탈출 출구가 있는 경우 -> 출발지를 출구 좌표로 변경
      if (index > 0) {
        final prev = detail.segments[index - 1];
        if (prev.trafficType == 1 && prev.endExitX != null && prev.endExitY != null) {
          sx = prev.endExitX;
          sy = prev.endExitY;
        }
      }
    }

    // 만약 구간에 좌표가 여전히 없으면 이전/다음 구간에서 보간 (폴백)
    if ((sy == null || sx == null) && index > 0) {
      final prev = detail.segments[index - 1];
      sy = prev.endY ?? sy;
      sx = prev.endX ?? sx;
    }
    if ((ey == null || ex == null) && index + 1 < detail.segments.length) {
      final next = detail.segments[index + 1];
      ey = next.startY ?? ey;
      ex = next.startX ?? ex;
    }

    // 전체 경로의 시작/끝 활용 (최종 폴백)
    if ((sy == null || sx == null) && index == 0 && startLocation != null) {
      sy = startLocation.lat;
      sx = startLocation.lng;
    }
    if ((ey == null || ex == null) &&
        index == detail.segments.length - 1 &&
        destLocation != null) {
      ey = destLocation.lat;
      ex = destLocation.lng;
    }

    if (sy == null || sx == null || ey == null || ex == null) return null;
    return (sy, sx, ey, ex);
  }

}
