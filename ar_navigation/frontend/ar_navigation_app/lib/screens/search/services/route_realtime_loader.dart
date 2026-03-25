import 'package:flutter/foundation.dart';
import '../models/route_api_models.dart';
import '../models/route_ui_models.dart';
import 'route_api_service.dart';
import 'route_realtime_adapter.dart';

/// RouteSegmentDetail 기반 실시간 도착 정보를 로드하는 헬퍼.
class RouteRealtimeLoader {
  RouteRealtimeLoader({RouteApiService? api}) : _api = api ?? RouteApiService();

  final RouteApiService _api;

  Future<RealtimePanelData> load(
    RouteSegmentDetail segment, {
    bool isRiding = false,
  }) async {
    if (segment.trafficType == 1) {
      return _loadSubway(segment, isRiding: isRiding);
    }
    if (segment.trafficType == 2) {
      return _loadBus(segment, isRiding: isRiding);
    }
    return const RealtimePanelData.empty();
  }

  Future<RealtimePanelData> _loadSubway(
    RouteSegmentDetail segment, {
    bool isRiding = false,
  }) async {
    final stationCandidates = isRiding
        ? _buildSubwayEndStationCandidates(segment)
        : RouteRealtimeAdapter.buildSubwayStationCandidates(segment);
    if (stationCandidates.isEmpty) {
      return const RealtimePanelData.empty();
    }

    // 경로 상세(segment) 정보를 기반으로 사용자 이동 방향의 역 목록을 추출한다.
    for (final station in stationCandidates) {
      try {
        final arrivals = await _api.searchSubwayArrival(station: station);
        if (arrivals.isNotEmpty) {
          final panel = RouteRealtimeAdapter.buildSubwayFromArrival(
            arrivals,
            targetStationNames: RouteRealtimeAdapter.buildFutureStationNames(
              segment,
              station,
            ),
            laneName: segment.laneName,
          );
          if (panel.headline.isNotEmpty || panel.message != null) {
            return panel;
          }
        }
      } catch (_) {}
    }

    final lineCandidates = RouteRealtimeAdapter.buildSubwayLineCandidates(
      segment.laneName,
    );
    if (lineCandidates.isEmpty) {
      return const RealtimePanelData.empty();
    }

    for (final line in lineCandidates) {
      try {
        final locations = await _api.searchSubwayLocation(line: line);
        if (locations.isNotEmpty) {
          return RouteRealtimeAdapter.buildSubwayFromLocations(
            locations,
            stationCandidates: stationCandidates,
            lineName: line,
            selectedStation: stationCandidates.first,
          );
        }
      } catch (_) {}
    }

    return const RealtimePanelData.empty();
  }

  Future<RealtimePanelData> _loadBus(
    RouteSegmentDetail segment, {
    bool isRiding = false,
  }) async {
    final stationCandidates = isRiding
        ? _buildBusEndStationCandidates(segment)
        : _buildBusStationCandidates(segment);
    final localRouteId = _resolveLocalRouteId(segment);
    if (stationCandidates.isEmpty) {
      return const RealtimePanelData.empty();
    }

    for (final candidate in stationCandidates) {
      try {
        final arrivals = await _api.searchBusArrival(
          stationId: candidate.key,
          localStationId: candidate.value ??
              _resolveLocalStationId(segment, isRiding: isRiding),
          localRouteId: localRouteId,
        );
        final panel = RouteRealtimeAdapter.buildBus(
          arrivals,
          laneName: segment.laneName,
        );
        if (panel.headline.isNotEmpty || panel.message != null) {
          return panel;
        }
      } catch (_) {}
    }

    return const RealtimePanelData.empty();
  }

  List<MapEntry<String, String?>> _buildBusEndStationCandidates(
    RouteSegmentDetail segment,
  ) {
    final candidates = <MapEntry<String, String?>>[];
    if (segment.stations.isNotEmpty) {
      final last = segment.stations.last;
      if (last.stationId != null) {
        candidates.add(
          MapEntry(last.stationId.toString(), last.localStationId),
        );
      }
    }
    return candidates;
  }

  List<String> _buildSubwayEndStationCandidates(RouteSegmentDetail segment) {
    if (segment.stations.isNotEmpty) {
      return [segment.stations.last.name];
    }
    return segment.endName != null ? [segment.endName!] : const [];
  }

  List<MapEntry<String, String?>> _buildBusStationCandidates(
    RouteSegmentDetail segment,
  ) {
    final candidates = <MapEntry<String, String?>>[];
    final seen = <String>{};

    void addCandidate(int? stationId, String? localStationId) {
      if (stationId == null) {
        return;
      }
      final stationValue = stationId.toString().trim();
      if (stationValue.isEmpty) {
        return;
      }
      final localValue = localStationId?.trim();
      final dedupeKey = '$stationValue|${localValue ?? ''}';
      if (!seen.add(dedupeKey)) {
        return;
      }
      candidates.add(MapEntry(stationValue, localValue));
    }

    // 1) 시작 역 이름과 일치하는 역 정보만 추가
    final normalizedStart = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );

    if (normalizedStart.isNotEmpty) {
      for (final station in segment.stations) {
        if (RouteRealtimeAdapter.normalizeStationName(station.name) ==
            normalizedStart) {
          addCandidate(station.stationId, station.localStationId);
          // 너무 많은 후보가 담겨 반복적인 API 호출(30번 이상)로 인한 스파이크를 막기 위해 상한 설정
          if (candidates.length >= 3) break;
        }
      }
    }

    // 2) 세그먼트 루트 레벨의 역 정보 추가
    if (candidates.length < 3) {
      addCandidate(segment.stationId, segment.localStationId);
    }

    return candidates;
  }

  String? _resolveLocalStationId(RouteSegmentDetail segment,
      {required bool isRiding}) {
    if (isRiding) {
      // 도착지 조회 시: 정류장 리스트의 마지막 정류장 ID 사용
      if (segment.stations.isNotEmpty) {
        return segment.stations.last.localStationId?.trim();
      }
      return null;
    } else {
      // 출발지 조회 시: 세그먼트 레벨 ID 혹은 리스트의 첫 번째 정류장 ID 사용
      final fromSegment = segment.localStationId?.trim();
      if (fromSegment != null && fromSegment.isNotEmpty) {
        return fromSegment;
      }
      if (segment.stations.isNotEmpty) {
        return segment.stations.first.localStationId?.trim();
      }
      return null;
    }
  }

  String? _resolveLocalRouteId(RouteSegmentDetail segment) {
    // 백엔드에서 제공하는 numeric bus_id를 우선 사용 (사용자 요청 사항)
    if (segment.busId != null) {
      return segment.busId.toString();
    }
    final candidate = segment.busLocalId?.trim();
    if (candidate == null || candidate.isEmpty) {
      return null;
    }
    return candidate;
  }

  /// 탑승 후: bus_id로 노선 전체 버스 실시간 위치 조회 → [BusLocationSnapshot] 목록 반환.
  /// [matchedPlateNo] 로 타겟 버스를 특정할 수 있으면 해당 버스를 맨 앞에 배치한다.
  Future<List<BusLocationSnapshot>> loadBusLocations(
    RouteSegmentDetail segment, {
    String? matchedPlateNo,
  }) async {
    final busId = segment.busId?.toString();
    if (busId == null || busId.isEmpty) return const [];

    try {
      final rawList = await _api.searchBusLocation(busId: busId);
      final snapshots = rawList
          .map((json) => BusLocationSnapshot.fromJson(json))
          .where((s) => s.busPlateNo.isNotEmpty)
          .toList();

      if (matchedPlateNo != null && matchedPlateNo.length >= 4) {
        final suffix = matchedPlateNo.substring(matchedPlateNo.length - 4);
        snapshots.sort((a, b) {
          final aMatch = a.busPlateNo.endsWith(suffix) ? 0 : 1;
          final bMatch = b.busPlateNo.endsWith(suffix) ? 0 : 1;
          return aMatch.compareTo(bMatch);
        });
        
        final hasMatch = snapshots.any((s) => s.busPlateNo.endsWith(suffix));
        debugPrint('🚌 [Bus-Loader] BusID: $busId, Found ${snapshots.length} buses. Target($suffix) match: $hasMatch');
      } else {
        debugPrint('🚌 [Bus-Loader] BusID: $busId, Found ${snapshots.length} buses (No target filter).');
      }
      return snapshots;
    } catch (e) {
      debugPrint('❌ [Bus-Loader-Error] $e');
      return const [];
    }
  }

  /// 탑승 후: 지하철 호선 전체 실시간 위치 목록 반환
  Future<List<SubwayLocationSnapshot>> loadSubwayLocations(
    RouteSegmentDetail segment, {
    String? matchedVehId,
  }) async {
    final lineCandidates = RouteRealtimeAdapter.buildSubwayLineCandidates(
      segment.laneName,
    );
    if (lineCandidates.isEmpty) return const [];

    for (final line in lineCandidates) {
      try {
        final rawList = await _api.searchSubwayLocation(line: line);
        final snapshots = rawList
            .map((json) => SubwayLocationSnapshot.fromJson(json))
            .toList();

        if (matchedVehId != null && matchedVehId.isNotEmpty) {
          final matched = snapshots.where((s) => s.trainNo == matchedVehId).toList();
          if (matched.isNotEmpty) {
             debugPrint('🚇 [Subway-Loader] Found target train $matchedVehId at ${matched.first.stationName}');
             return matched;
          }
          debugPrint('🚇 [Subway-Loader] Train $matchedVehId not found on $line. (Total trains: ${snapshots.length})');
        }
        if (snapshots.isNotEmpty) {
          debugPrint('🚇 [Subway-Loader] Found ${snapshots.length} trains on $line.');
          return snapshots;
        }
      } catch (e) {
        debugPrint('❌ [Subway-Loader-Error] $e');
      }
    }
    return const [];
  }
}
