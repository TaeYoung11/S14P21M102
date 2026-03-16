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
  RouteApiService({http.Client? client, String? apiBaseUrl})
    : _client = client ?? http.Client(),
      _apiBaseUrl = _normalizeBaseUrl(
        apiBaseUrl ??
            dotenv.env['BACKEND_API_BASE_URL'] ??
            'http://j14m102.p.ssafy.io/api',
      );

  final http.Client _client;
  final String _apiBaseUrl;

  /// 좌표 기반 경로 추천 목록을 조회한다.
  Future<RouteListResponse> searchRoutes({
    required RouteLocation start,
    required RouteLocation destination,
  }) async {
    final uri = _buildUri('/api/route', start: start, destination: destination);
    final response = await _client.get(uri);
    return RouteListResponse.fromJson(_decodeJson(response));
  }

  /// 목록에서 선택한 path_index 기준으로 상세 구간을 조회한다.
  Future<RouteDetailResponse> searchRouteDetail({
    required RouteLocation start,
    required RouteLocation destination,
    required int pathIndex,
  }) async {
    final uri = _buildUri(
      '/api/route/detail',
      start: start,
      destination: destination,
      extraQuery: {'path_index': '$pathIndex'},
    );
    final response = await _client.get(uri);
    return RouteDetailResponse.fromJson(_decodeJson(response));
  }

  /// 역 이름으로 실시간 지하철 도착정보를 조회한다.
  Future<List<Map<String, dynamic>>> searchSubwayArrival({
    required String station,
  }) async {
    final uri = Uri.parse('$_apiBaseUrl/api/realtime/subway/arrival').replace(
      queryParameters: {'station': station.trim()},
    );
    final response = await _client.get(uri);
    final decoded = _decodeJson(response);
    final data = decoded['data'];
    if (data is! List) {
      return const [];
    }
    return data
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .toList();
  }

  /// 호선명으로 실시간 지하철 위치정보를 조회한다.
  Future<List<Map<String, dynamic>>> searchSubwayLocation({
    required String line,
  }) async {
    final uri = Uri.parse('$_apiBaseUrl/api/realtime/subway/location').replace(
      queryParameters: {'line': line.trim()},
    );
    final response = await _client.get(uri);
    final decoded = _decodeJson(response);
    final data = decoded['data'];
    if (data is! List) {
      return const [];
    }
    return data
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .toList();
  }

  /// 정류장 ID로 실시간 버스 도착정보를 조회한다.
  Future<List<Map<String, dynamic>>> searchBusArrival({
    required String stationId,
  }) async {
    final uri = Uri.parse('$_apiBaseUrl/api/realtime/bus/arrival').replace(
      queryParameters: {'station_id': stationId.trim()},
    );
    final response = await _client.get(uri);
    final decoded = _decodeJson(response);
    return _extractRecordList(decoded['data']);
  }

  Uri _buildUri(
    String path, {
    required RouteLocation start,
    required RouteLocation destination,
    Map<String, String>? extraQuery,
  }) {
    // 백엔드는 sx/sy/ex/ey(경도/위도) 쿼리 파라미터를 사용한다.
    return Uri.parse('$_apiBaseUrl$path').replace(
      queryParameters: {
        'sx': '${start.lng}',
        'sy': '${start.lat}',
        'ex': '${destination.lng}',
        'ey': '${destination.lat}',
        ...?extraQuery,
      },
    );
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
