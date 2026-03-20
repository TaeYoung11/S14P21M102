import '../models/route_api_models.dart';
import '../models/route_ui_models.dart';
import 'route_api_service.dart';
import 'route_realtime_adapter.dart';

/// RouteSegmentDetail 기반 실시간 도착 정보를 로드하는 헬퍼.
class RouteRealtimeLoader {
  RouteRealtimeLoader({RouteApiService? api})
      : _api = api ?? RouteApiService();

  final RouteApiService _api;

  Future<RealtimePanelData> load(RouteSegmentDetail segment, {bool isRiding = false}) async {
    if (segment.trafficType == 1) {
      return _loadSubway(segment, isRiding: isRiding);
    }
    if (segment.trafficType == 2) {
      return _loadBus(segment, isRiding: isRiding);
    }
    return const RealtimePanelData.empty();
  }

  Future<RealtimePanelData> _loadSubway(RouteSegmentDetail segment, {bool isRiding = false}) async {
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
          return RouteRealtimeAdapter.buildSubwayFromArrival(
            arrivals,
            targetStationNames: RouteRealtimeAdapter.buildFutureStationNames(segment, station),
          );
        }
      } catch (_) {}
    }

    final lineCandidates =
        RouteRealtimeAdapter.buildSubwayLineCandidates(segment.laneName);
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

  Future<RealtimePanelData> _loadBus(RouteSegmentDetail segment, {bool isRiding = false}) async {
    final stationCandidates = isRiding 
        ? _buildBusEndStationCandidates(segment) 
        : _buildBusStationCandidates(segment);
    final fallbackLocalStationId = _resolveLocalStationId(segment);
    final localRouteId = _resolveLocalRouteId(segment);
    if (stationCandidates.isEmpty) {
      return const RealtimePanelData.empty();
    }

    for (final candidate in stationCandidates) {
      try {
        final arrivals = await _api.searchBusArrival(
          stationId: candidate.key,
          localStationId: candidate.value ?? fallbackLocalStationId,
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
        candidates.add(MapEntry(last.stationId.toString(), last.localStationId));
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

    final normalizedStart = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );

    for (final station in segment.stations) {
      if (RouteRealtimeAdapter.normalizeStationName(station.name) !=
          normalizedStart) {
        continue;
      }
      addCandidate(station.stationId, station.localStationId);
    }

    addCandidate(segment.stationId, segment.localStationId);

    for (final station in segment.stations) {
      addCandidate(station.stationId, station.localStationId);
    }

    return candidates;
  }

  String? _resolveLocalStationId(RouteSegmentDetail segment) {
    final fromSegment = segment.localStationId?.trim();
    if (fromSegment != null && fromSegment.isNotEmpty) {
      return fromSegment;
    }

    final normalizedStart = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );
    for (final station in segment.stations) {
      if (RouteRealtimeAdapter.normalizeStationName(station.name) !=
          normalizedStart) {
        continue;
      }
      final candidate = station.localStationId?.trim();
      if (candidate != null && candidate.isNotEmpty) {
        return candidate;
      }
    }

    for (final station in segment.stations) {
      final candidate = station.localStationId?.trim();
      if (candidate != null && candidate.isNotEmpty) {
        return candidate;
      }
    }

    return null;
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
}
