import '../models/route_api_models.dart';
import 'route_api_service.dart';
import 'route_realtime_adapter.dart';

/// RouteSegmentDetail 기반 실시간 도착 정보를 로드하는 헬퍼.
class RouteRealtimeLoader {
  RouteRealtimeLoader({RouteApiService? api})
      : _api = api ?? RouteApiService();

  final RouteApiService _api;

  Future<RealtimePanelData> load(RouteSegmentDetail segment) async {
    if (segment.trafficType == 1) {
      return _loadSubway(segment);
    }
    if (segment.trafficType == 2) {
      return _loadBus(segment);
    }
    return const RealtimePanelData.empty();
  }

  Future<RealtimePanelData> _loadSubway(RouteSegmentDetail segment) async {
    final stationCandidates =
        RouteRealtimeAdapter.buildSubwayStationCandidates(segment);
    if (stationCandidates.isEmpty) {
      return const RealtimePanelData.empty();
    }

    for (final station in stationCandidates) {
      try {
        final arrivals = await _api.searchSubwayArrival(station: station);
        if (arrivals.isNotEmpty) {
          return RouteRealtimeAdapter.buildSubwayFromArrival(arrivals);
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

  Future<RealtimePanelData> _loadBus(RouteSegmentDetail segment) async {
    final stationIdCandidates = _buildBusStationIdCandidates(segment);
    if (stationIdCandidates.isEmpty) {
      return const RealtimePanelData.empty();
    }

    for (final stationId in stationIdCandidates) {
      try {
        final arrivals = await _api.searchBusArrival(stationId: stationId);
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

  List<String> _buildBusStationIdCandidates(RouteSegmentDetail segment) {
    final candidates = <String>[];
    final seen = <String>{};

    void addId(int? stationId) {
      if (stationId == null) {
        return;
      }
      final value = stationId.toString();
      if (value.isEmpty || !seen.add(value)) {
        return;
      }
      candidates.add(value);
    }

    addId(segment.stationId);

    final normalizedStart = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );

    for (final station in segment.stations) {
      if (RouteRealtimeAdapter.normalizeStationName(station.name) ==
          normalizedStart) {
        addId(station.stationId);
      }
    }

    for (final station in segment.stations) {
      addId(station.stationId);
    }

    return candidates;
  }
}
