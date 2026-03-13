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

  Future<RouteListResponse> searchRoutes({
    required RouteLocation start,
    required RouteLocation destination,
  }) async {
    final uri = _buildUri('/api/route', start: start, destination: destination);
    final response = await _client.get(uri);
    return RouteListResponse.fromJson(_decodeJson(response));
  }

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

  Uri _buildUri(
    String path, {
    required RouteLocation start,
    required RouteLocation destination,
    Map<String, String>? extraQuery,
  }) {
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

  static String _normalizeBaseUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'http://j14m102.p.ssafy.io/api';
    }
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
