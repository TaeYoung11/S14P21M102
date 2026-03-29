import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

import '../models/route_api_models.dart';

class RouteApiException implements Exception {
  const RouteApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// 경로 목록/상세 조회를 담당하는 프론트 전용 API 서비스.
class RouteApiService {
  RouteApiService({http.Client? client, String? apiBaseUrl, String? realtimeBaseUrl})
    : _client = client ?? http.Client(),
      _apiBaseUrl = _normalizeBaseUrl(
        apiBaseUrl ??
            dotenv.env['BACKEND_API_BASE_URL'] ??
            'http://j14m102.p.ssafy.io/api',
      ),
      _realtimeBaseUrl = _normalizeBaseUrl(
        realtimeBaseUrl ??
            dotenv.env['BACKEND_REALTIME_BASE_URL'] ??
            apiBaseUrl ??
            dotenv.env['BACKEND_API_BASE_URL'] ??
            'http://j14m102.p.ssafy.io/api',
      );

  final http.Client _client;
  final String _apiBaseUrl;
  final String _realtimeBaseUrl;

  // 버스 실시간 API는 일일 쿼터가 낮아 프론트에서 강하게 호출을 제한한다.
  static const Duration _busArrivalCacheTtl = Duration(seconds: 15);
  static const Duration _busArrivalEmptyCacheTtl = Duration(seconds: 10);
  static const Duration _busArrivalMinCallInterval = Duration(seconds: 5);
  static const int _dailyBusRequestCap = 900;
  static final Map<String, _BusArrivalCacheEntry> _busArrivalCache = {};
  static final Map<String, Future<List<Map<String, dynamic>>>>
      _inFlightBusArrivalRequests = {};
  static int _busRequestCountToday = 0;
  static String _busRequestDayKey = _dayKey(DateTime.now());

  /// 좌표 기반 경로 추천 목록을 조회한다.
  Future<RouteListResponse> searchRoutes({
    required RouteLocation start,
    required RouteLocation destination,
  }) async {
    final decoded = await _requestRouteJson(
      endpointPath: '/route',
      start: start,
      destination: destination,
    );
    return RouteListResponse.fromJson(decoded);
  }

  /// 목록에서 선택한 path_index 기준으로 상세 구간을 조회한다.
  Future<RouteDetailResponse> searchRouteDetail({
    required RouteLocation start,
    required RouteLocation destination,
    required int pathIndex,
  }) async {
    final decoded = await _requestRouteJson(
      endpointPath: '/route/detail',
      start: start,
      destination: destination,
      extraQuery: {'path_index': '$pathIndex'},
    );
    return RouteDetailResponse.fromJson(decoded);
  }

  /// 도보 경로(GeoJSON)를 조회한다.
  Future<Map<String, dynamic>> searchWalkingRoute({
    required RouteLocation start,
    required RouteLocation destination,
  }) async {
    return _requestRouteJson(
      endpointPath: '/route/walking',
      start: start,
      destination: destination,
    );
  }

  /// ODSay 노선 그래픽 좌표(도로/철로 shape points)를 조회한다.
  Future<Map<String, dynamic>> searchLaneGraphic({
    required String mapObject,
  }) async {
    final trimmed = mapObject.trim();
    if (trimmed.isEmpty) {
      return const {};
    }

    final uris = _buildLaneCandidateUris(mapObject: trimmed);
    RouteApiException? lastError;
    
    for (final uri in uris) {
      if (kDebugMode) {
        debugPrint('[RouteApiService] GET $uri');
      }
      try {
        final response = await _client.get(uri);
        final decoded = _decodeJson(response);
        
        // ODSay나 백엔드가 200 OK를 주면서 바디에 에러를 담아주는 경우 대응
        if (decoded.containsKey('error') || decoded.containsKey('error_code')) {
          if (kDebugMode) {
            debugPrint('[RouteApiService] 응답 바디에 에러 포함됨: $decoded');
          }
          lastError = RouteApiException(
            '응답 바디 에러: ${decoded['error'] ?? decoded['message'] ?? '알 수 없는 오류'}',
            statusCode: response.statusCode,
          );
          continue; // 다음 후보 시도
        }
        
        return decoded;
      } on RouteApiException catch (error) {
        if (kDebugMode) {
          debugPrint('[RouteApiService] 호출 실패 ($uri): $error');
        }
        lastError = error;
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[RouteApiService] 예외 발생 ($uri): $e');
        }
      }
    }

    if (lastError != null) {
      throw lastError;
    }
    throw const RouteApiException('노선 그래픽 API 모든 후보 호출에 실패했습니다.');
  }

  /// 카카오 모빌리티 길찾기(차도) 경로의 polyline 점 목록을 조회한다.
  ///
  /// 반환 포맷: `[{lat: .., lng: ..}, ...]`
  Future<List<Map<String, double>>> searchDrivingRoadPoints({
    required RouteLocation start,
    required RouteLocation destination,
  }) async {
    if (!start.hasCoordinates || !destination.hasCoordinates) {
      return const [];
    }

    final restKey =
        (dotenv.env['KAKAO_REST_API_KEY'] ?? dotenv.env['KAKAO_REST_KEY'] ?? '')
            .trim();
    if (restKey.isEmpty) {
      return const [];
    }

    final uri = Uri.https('apis-navi.kakaomobility.com', '/v1/directions', {
      'origin': '${start.lng},${start.lat}',
      'destination': '${destination.lng},${destination.lat}',
      'priority': 'RECOMMEND',
      'road_details': 'false',
    });

    try {
      final response = await _client.get(
        uri,
        headers: {'Authorization': 'KakaoAK $restKey'},
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return const [];
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        return const [];
      }

      final routes = decoded['routes'];
      if (routes is! List || routes.isEmpty || routes.first is! Map) {
        return const [];
      }

      final firstRoute = routes.first as Map;
      final sections = firstRoute['sections'];
      if (sections is! List) {
        return const [];
      }

      final points = <Map<String, double>>[];
      for (final section in sections) {
        if (section is! Map) {
          continue;
        }
        final roads = section['roads'];
        if (roads is! List) {
          continue;
        }

        for (final road in roads) {
          if (road is! Map) {
            continue;
          }

          final rawVertices = road['vertexes'] ?? road['vertices'];
          if (rawVertices is! List || rawVertices.length < 2) {
            continue;
          }

          for (var i = 0; i + 1 < rawVertices.length; i += 2) {
            final lng = _readDoubleAny(rawVertices[i]);
            final lat = _readDoubleAny(rawVertices[i + 1]);
            if (lat == null || lng == null) {
              continue;
            }
            points.add({'lat': lat, 'lng': lng});
          }
        }
      }

      return points;
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> _requestRouteJson({
    required String endpointPath,
    required RouteLocation start,
    required RouteLocation destination,
    Map<String, String>? extraQuery,
  }) async {
    final uris = _buildRouteCandidateUris(
      endpointPath: endpointPath,
      start: start,
      destination: destination,
      extraQuery: extraQuery,
    );

    RouteApiException? lastError;
    for (final uri in uris) {
      try {
        final response = await _client.get(uri).timeout(
          const Duration(seconds: 5),
          onTimeout: () => throw const RouteApiException('연결 시간 초과', statusCode: 408),
        );
        return _decodeJson(response, silent: true);
      } on RouteApiException catch (error) {
        lastError = error;
      } catch (_) {
        // 네트워크 오류나 타임아웃 발생 시 다음 후보(URI) 시도
      }
    }

    if (lastError != null) {
      throw lastError;
    }

    throw const RouteApiException('경로 API 호출에 실패했습니다.');
  }

  List<Uri> _buildRouteCandidateUris({
    required String endpointPath,
    required RouteLocation start,
    required RouteLocation destination,
    Map<String, String>? extraQuery,
  }) {
    final base = _apiBaseUrl;
    final normalizedPath = endpointPath.startsWith('/')
        ? endpointPath
        : '/$endpointPath';
    final endpoints = <String>{};

    // base가 /api로 끝나는 경우: /api/route 와 /api/api/route 둘 다 시도
    if (base.endsWith('/api')) {
      endpoints.add('$base$normalizedPath');
      endpoints.add('$base/api$normalizedPath');
    } else {
      // base가 루트인 경우: /api/route 우선, /route 보조
      endpoints.add('$base/api$normalizedPath');
      endpoints.add('$base$normalizedPath');
    }

    return endpoints
        .map((raw) {
          return Uri.parse(raw).replace(
            queryParameters: {
              'sx': '${start.lng}',
              'sy': '${start.lat}',
              'ex': '${destination.lng}',
              'ey': '${destination.lat}',
              ...?extraQuery,
            },
          );
        })
        .toList();
  }

  /// 역 이름으로 실시간 지하철 도착정보를 조회한다.
  Future<List<Map<String, dynamic>>> searchSubwayArrival({
    required String station,
  }) async {
    final decoded = await _requestRealtimeJson(
      endpointPath: '/realtime/subway/arrival',
      queryParameters: {'station': station.trim()},
    );
    return _extractList(decoded['data']);
  }

  /// 호선명으로 실시간 지하철 위치정보를 조회한다.
  Future<List<Map<String, dynamic>>> searchSubwayLocation({
    required String line,
  }) async {
    final decoded = await _requestRealtimeJson(
      endpointPath: '/realtime/subway/location',
      queryParameters: {'line': line.trim()},
    );
    return _extractList(decoded['data']);
  }

  /// 버스 ID로 버스 노선의 실시간 위치 정보를 조회한다. (노선 전체 버스 위치)
  Future<List<Map<String, dynamic>>> searchBusLocation({
    required String busId,
  }) async {
    final decoded = await _requestRealtimeJson(
      endpointPath: '/realtime/bus/location',
      queryParameters: {'bus_id': busId.trim()},
    );
    // ODSay realtimeRoute API 응답은 data["result"]["realtimeRouteList"]에 있음
    return _extractRecordList(decoded['data']);
  }

  /// 정류장 ID로 실시간 버스 도착정보를 조회한다.
  Future<List<Map<String, dynamic>>> searchBusArrival({
    required String stationId,
    String? localStationId,
    String? localRouteId,
  }) async {
    final stationKey = stationId.trim();
    if (stationKey.isEmpty) {
      return const [];
    }

    final queryParameters = <String, String>{'station_id': stationKey};
    final trimmedLocalStationId = localStationId?.trim() ?? '';
    final trimmedLocalRouteId = localRouteId?.trim() ?? '';
    if (trimmedLocalStationId.isNotEmpty) {
      queryParameters['local_station_id'] = trimmedLocalStationId;
    }
    if (trimmedLocalRouteId.isNotEmpty) {
      queryParameters['local_route_id'] = trimmedLocalRouteId;
    }
    final requestKey = queryParameters.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('&');

    _resetBusDailyCounterIfNeeded();
    final now = DateTime.now();

    final cached = _busArrivalCache[requestKey];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      return cached.data;
    }

    final inFlight = _inFlightBusArrivalRequests[requestKey];
    if (inFlight != null) {
      return inFlight;
    }

    if (cached != null &&
        now.difference(cached.fetchedAt) < _busArrivalMinCallInterval) {
      return cached.data;
    }

    if (_busRequestCountToday >= _dailyBusRequestCap) {
      if (kDebugMode) {
        debugPrint('[BUS-RT][API] skip (daily cap) $requestKey');
      }
      return cached?.data ?? const [];
    }

    final request = _fetchAndCacheBusArrival(requestKey, queryParameters);
    _inFlightBusArrivalRequests[requestKey] = request;
    try {
      return await request;
    } finally {
      _inFlightBusArrivalRequests.remove(requestKey);
    }
  }

  Future<List<Map<String, dynamic>>> _fetchAndCacheBusArrival(
    String requestKey,
    Map<String, String> queryParameters,
  ) async {
    _busRequestCountToday += 1;
    if (kDebugMode) {
      debugPrint(
        '[BUS-RT][API] request $requestKey dayCount=$_busRequestCountToday',
      );
    }

    List<Map<String, dynamic>> records = const [];
    try {
      final decoded = await _requestRealtimeJson(
        endpointPath: '/realtime/bus/arrival',
        queryParameters: queryParameters,
      );
      records = _extractRecordList(decoded['data']);
      return records;
    } catch (_) {
      rethrow;
    } finally {
      final now = DateTime.now();
      final ttl = records.isEmpty
          ? _busArrivalEmptyCacheTtl
          : _busArrivalCacheTtl;
      _busArrivalCache[requestKey] = _BusArrivalCacheEntry(
        data: records,
        fetchedAt: now,
        expiresAt: now.add(ttl),
      );

      if (kDebugMode) {
        debugPrint(
          '[BUS-RT][API] response $requestKey records=${records.length}',
        );
        debugPrint('[BUS-RT][API] Data: ${jsonEncode(records)}');
      }
    }
  }

  static void _resetBusDailyCounterIfNeeded() {
    final today = _dayKey(DateTime.now());
    if (_busRequestDayKey == today) {
      return;
    }
    _busRequestDayKey = today;
    _busRequestCountToday = 0;
    _busArrivalCache.clear();
    _inFlightBusArrivalRequests.clear();
  }

  static String _dayKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  Future<Map<String, dynamic>> _requestRealtimeJson({
    required String endpointPath,
    required Map<String, String> queryParameters,
  }) async {
    // 동일 endpoint를 여러 base-path 조합으로 호출하고, 레코드 수가 가장 많은 payload를 우선 사용.
    final uris = _buildRealtimeCandidateUris(
      endpointPath: endpointPath,
      queryParameters: queryParameters,
    );

    RouteApiException? lastError;
    Map<String, dynamic>? bestPayload;
    var bestRecordCount = -1;

    for (final uri in uris) {
      try {
        final response = await _client.get(uri).timeout(
          const Duration(seconds: 5),
          onTimeout: () => throw const RouteApiException('연결 시간 초과', statusCode: 408),
        );
        final decoded = _decodeJson(response, silent: true);
        final recordCount = _countRealtimeRecords(decoded['data']);
        if (recordCount > bestRecordCount) {
          bestRecordCount = recordCount;
          bestPayload = decoded;
        }
        if (recordCount > 0) {
          return decoded;
        }
      } on RouteApiException catch (error) {
        lastError = error;
      } catch (_) {
        // 네트워크 오류나 타임아웃 발생 시 다음 후보(URI) 시도
      }
    }

    if (bestPayload != null) {
      return bestPayload;
    }

    if (lastError != null) {
      throw lastError;
    }

    throw const RouteApiException('실시간 API 호출에 실패했습니다.');
  }

  int _countRealtimeRecords(dynamic data) {
    if (data == null) {
      return 0;
    }

    final directListCount = _extractList(data).length;
    if (directListCount > 0) {
      return directListCount;
    }

    return _extractRecordList(data).length;
  }

  List<Uri> _buildRealtimeCandidateUris({
    required String endpointPath,
    required Map<String, String> queryParameters,
  }) {
    final base = _realtimeBaseUrl;
    final endpoints = <String>{};

    // base가 /api로 끝나는 경우: /api/realtime 와 /api/api/realtime 둘 다 시도
    if (base.endsWith('/api')) {
      endpoints.add('$base$endpointPath');
      endpoints.add('$base/api$endpointPath');
    } else {
      // base가 루트인 경우: /api/realtime 우선, /realtime 보조
      endpoints.add('$base/api$endpointPath');
      endpoints.add('$base$endpointPath');
    }

    return endpoints
        .map(
          (raw) => Uri.parse(raw).replace(queryParameters: queryParameters),
        )
        .toList();
  }

  List<Uri> _buildLaneCandidateUris({required String mapObject}) {
    final base = _apiBaseUrl;
    const endpointPath = '/route/lane';

    // ODSay mapObject format must be BaseX:BaseY@ID:Class:StartIdx:EndIdx...
    // If prefix is missing, prepend '0:0@' as a default.
    String formattedMapObject = mapObject.trim();
    if (!formattedMapObject.contains('@')) {
      formattedMapObject = '0:0@$formattedMapObject';
    } else {
      final firstPart = formattedMapObject.split('@').first;
      // If the part before @ has more than 1 colon, it's likely segment details, missing BaseX:BaseY
      if (firstPart.split(':').length > 2) {
        formattedMapObject = '0:0@$formattedMapObject';
      }
    }

    final List<Uri> result = [
      Uri.parse('$base$endpointPath')
          .replace(queryParameters: {'map_object': formattedMapObject})
    ];

    return result;
  }

  Map<String, dynamic> _decodeJson(http.Response response, {bool silent = false}) {
    final body = utf8.decode(response.bodyBytes);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (!silent && kDebugMode) {
        debugPrint('[RouteApiService] 서버 응답 오류: ${response.statusCode}');
        debugPrint('[RouteApiService] 응답 바디: $body');
      }
      throw RouteApiException(
        _extractErrorMessage(body) ?? '경로 API 호출에 실패했습니다. (상태 코드: ${response.statusCode})',
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const RouteApiException('경로 API 응답 형식이 올바르지 않습니다.');
    }

    return decoded;
  }

  String? _extractErrorMessage(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'] ?? decoded['error'];
        if (message != null) {
          return message.toString();
        }
      }
    } catch (_) {
      return trimmed;
    }

    return trimmed;
  }

  List<Map<String, dynamic>> _extractRecordList(dynamic value) {
    // 실시간 API는 중첩 키 구조가 자주 바뀌므로 재귀적으로 레코드 리스트를 탐색한다.
    if (value is List) {
      return value
          .whereType<Map>()
          .map((item) => item.cast<String, dynamic>())
          .toList();
    }

    if (value is Map) {
      final map = value.cast<String, dynamic>();

      const preferredKeys = [
        'real',
        'realtimeArrivalList',
        'arrivalList',
        'list',
        'items',
      ];

      for (final key in preferredKeys) {
        final nested = map[key];
        final records = _extractRecordList(nested);
        if (records.isNotEmpty) {
          return records;
        }
      }

      final result = map['result'];
      final recordsFromResult = _extractRecordList(result);
      if (recordsFromResult.isNotEmpty) {
        return recordsFromResult;
      }

      if (map.isNotEmpty) {
        return [map];
      }
    }

    return const [];
  }

  List<Map<String, dynamic>> _extractList(dynamic value) {
    if (value is! List) {
      return const [];
    }
    return value
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .toList();
  }

  static String _normalizeBaseUrl(String value) {
    // 중복 슬래시를 막기 위해 trailing slash를 제거한다.
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'http://j14m102.p.ssafy.io/api';
    }
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static double? _readDoubleAny(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value);
    }
    return null;
  }
}

class _BusArrivalCacheEntry {
  const _BusArrivalCacheEntry({
    required this.data,
    required this.fetchedAt,
    required this.expiresAt,
  });

  final List<Map<String, dynamic>> data;
  final DateTime fetchedAt;
  final DateTime expiresAt;
}
