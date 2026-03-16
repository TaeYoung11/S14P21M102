import 'dart:convert';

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
        final response = await _client.get(uri);
        return _decodeJson(response);
      } on RouteApiException catch (error) {
        lastError = error;
      } catch (_) {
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

  /// 정류장 ID로 실시간 버스 도착정보를 조회한다.
  Future<List<Map<String, dynamic>>> searchBusArrival({
    required String stationId,
  }) async {
    final decoded = await _requestRealtimeJson(
      endpointPath: '/realtime/bus/arrival',
      queryParameters: {'station_id': stationId.trim()},
    );
    return _extractRecordList(decoded['data']);
  }

  Future<Map<String, dynamic>> _requestRealtimeJson({
    required String endpointPath,
    required Map<String, String> queryParameters,
  }) async {
    final uris = _buildRealtimeCandidateUris(
      endpointPath: endpointPath,
      queryParameters: queryParameters,
    );

    RouteApiException? lastError;
    Map<String, dynamic>? firstSuccessPayload;

    for (final uri in uris) {
      try {
        final response = await _client.get(uri);
        final decoded = _decodeJson(response);
        firstSuccessPayload ??= decoded;
        final data = decoded['data'];
        if (data is List && data.isNotEmpty) {
          return decoded;
        }
      } on RouteApiException catch (error) {
        lastError = error;
      } catch (_) {
      }
    }

    if (firstSuccessPayload != null) {
      return firstSuccessPayload;
    }

    if (lastError != null) {
      throw lastError;
    }

    throw const RouteApiException('실시간 API 호출에 실패했습니다.');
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

  Map<String, dynamic> _decodeJson(http.Response response) {
    final body = utf8.decode(response.bodyBytes);
    // 서버 에러 메시지를 가능한 한 그대로 UI까지 전달한다.
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RouteApiException(
        _extractErrorMessage(body) ?? '경로 API 호출에 실패했습니다.',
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
}
