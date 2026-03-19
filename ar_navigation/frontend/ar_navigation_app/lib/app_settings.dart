import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const String kBackgroundPlaybackEnabledKey = 'background_playback_enabled';
const String kVibrationEnabledKey = 'vibration_enabled';
const String kFavoriteDestinationsKey = 'favorite_destinations';
const String kRecentPlaceSearchesKey = 'recent_place_searches';
const String kRecentRoutesKey = 'recent_routes';
const String kFavoriteRoutesKey = 'favorite_routes';

const int kMaxRecentPlaceSearches = 10;
const int kMaxRecentRoutes = 10;
const int kMaxFavoriteRoutes = 20;

// 목적지 즐겨찾기 1건을 나타내는 저장/전달용 모델.
class FavoriteDestination {
  final String label;
  final double latitude;
  final double longitude;

  const FavoriteDestination({
    required this.label,
    required this.latitude,
    required this.longitude,
  });

  Map<String, dynamic> toJson() => {
    'label': label,
    'latitude': latitude,
    'longitude': longitude,
  };

  static FavoriteDestination? fromJson(Map<String, dynamic> json) {
    final label = (json['label'] as String?)?.trim();
    final latitude = json['latitude'];
    final longitude = json['longitude'];

    if (label == null || label.isEmpty) {
      return null;
    }
    if (latitude is! num || longitude is! num) {
      return null;
    }

    return FavoriteDestination(
      label: label,
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
    );
  }

  String toStorageString() => jsonEncode(toJson());

  static FavoriteDestination? fromStorageString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  bool isSamePlace(FavoriteDestination other) {
    // 중복 판정 기준: 라벨 + 좌표가 모두 동일한지 확인.
    return label == other.label &&
        latitude == other.latitude &&
        longitude == other.longitude;
  }
}

class RecentPlaceSearch {
  final String keyword;
  final String target;
  final int searchedAtMs;

  const RecentPlaceSearch({
    required this.keyword,
    required this.target,
    required this.searchedAtMs,
  });

  Map<String, dynamic> toJson() => {
    'keyword': keyword,
    'target': target,
    'searchedAtMs': searchedAtMs,
  };

  static RecentPlaceSearch? fromJson(Map<String, dynamic> json) {
    final keyword = (json['keyword'] as String?)?.trim();
    final targetRaw = (json['target'] as String?)?.trim().toLowerCase();
    final searchedAt = json['searchedAtMs'];

    if (keyword == null || keyword.isEmpty) {
      return null;
    }

    final target = targetRaw == 'start' ? 'start' : 'destination';
    if (searchedAt is! num) {
      return null;
    }

    return RecentPlaceSearch(
      keyword: keyword,
      target: target,
      searchedAtMs: searchedAt.toInt(),
    );
  }

  String toStorageString() => jsonEncode(toJson());

  static RecentPlaceSearch? fromStorageString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  bool isSameSearch(RecentPlaceSearch other) {
    return keyword == other.keyword && target == other.target;
  }
}

class RoutePoint {
  final String name;
  final double lat;
  final double lng;

  const RoutePoint({required this.name, required this.lat, required this.lng});

  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lng': lng};

  static RoutePoint? fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String?)?.trim();
    final lat = json['lat'];
    final lng = json['lng'];

    if (name == null || name.isEmpty) {
      return null;
    }
    if (lat is! num || lng is! num) {
      return null;
    }

    return RoutePoint(name: name, lat: lat.toDouble(), lng: lng.toDouble());
  }

  bool isSamePoint(RoutePoint other) {
    return name == other.name && lat == other.lat && lng == other.lng;
  }
}

class RouteBookmark {
  final RoutePoint start;
  final RoutePoint destination;
  final int savedAtMs;

  const RouteBookmark({
    required this.start,
    required this.destination,
    required this.savedAtMs,
  });

  Map<String, dynamic> toJson() => {
    'start': start.toJson(),
    'destination': destination.toJson(),
    'savedAtMs': savedAtMs,
  };

  static RouteBookmark? fromJson(Map<String, dynamic> json) {
    final startRaw = json['start'];
    final destinationRaw = json['destination'];
    final savedAtRaw = json['savedAtMs'];

    if (startRaw is! Map || destinationRaw is! Map || savedAtRaw is! num) {
      return null;
    }

    final start = RoutePoint.fromJson(startRaw.cast<String, dynamic>());
    final destination = RoutePoint.fromJson(
      destinationRaw.cast<String, dynamic>(),
    );

    if (start == null || destination == null) {
      return null;
    }

    return RouteBookmark(
      start: start,
      destination: destination,
      savedAtMs: savedAtRaw.toInt(),
    );
  }

  String toStorageString() => jsonEncode(toJson());

  static RouteBookmark? fromStorageString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  bool isSameRoute(RouteBookmark other) {
    return start.isSamePoint(other.start) &&
        destination.isSamePoint(other.destination);
  }
}

class AppSettingsStorage {
  static List<T> _decodeList<T>(
    List<String>? rawList,
    T? Function(String raw) decoder,
  ) {
    if (rawList == null) {
      return const [];
    }
    return rawList.map(decoder).whereType<T>().toList(growable: false);
  }

  static Future<bool> getBackgroundPlaybackEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kBackgroundPlaybackEnabledKey) ?? false;
  }

  static Future<void> setBackgroundPlaybackEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kBackgroundPlaybackEnabledKey, enabled);
  }

  static Future<bool> getVibrationEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kVibrationEnabledKey) ?? true;
  }

  static Future<void> setVibrationEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kVibrationEnabledKey, enabled);
  }

  static Future<List<FavoriteDestination>> getFavoriteDestinations() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(kFavoriteDestinationsKey);
    return _decodeList<FavoriteDestination>(
      rawList,
      FavoriteDestination.fromStorageString,
    );
  }

  static Future<void> setFavoriteDestinations(
    List<FavoriteDestination> favorites,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    // SharedPreferences는 복합 객체를 직접 저장하지 못해 JSON 문자열로 직렬화한다.
    final encoded = favorites
        .map((favorite) => favorite.toStorageString())
        .toList(growable: false);
    await prefs.setStringList(kFavoriteDestinationsKey, encoded);
  }

  static Future<List<RecentPlaceSearch>> getRecentPlaceSearches() async {
    final prefs = await SharedPreferences.getInstance();
    return _decodeList<RecentPlaceSearch>(
      prefs.getStringList(kRecentPlaceSearchesKey),
      RecentPlaceSearch.fromStorageString,
    );
  }

  static Future<void> addRecentPlaceSearch(RecentPlaceSearch search) async {
    final prefs = await SharedPreferences.getInstance();
    final current = _decodeList<RecentPlaceSearch>(
      prefs.getStringList(kRecentPlaceSearchesKey),
      RecentPlaceSearch.fromStorageString,
    );

    final next = <RecentPlaceSearch>[search];
    for (final item in current) {
      if (!item.isSameSearch(search)) {
        next.add(item);
      }
      if (next.length >= kMaxRecentPlaceSearches) {
        break;
      }
    }

    await prefs.setStringList(
      kRecentPlaceSearchesKey,
      next.map((item) => item.toStorageString()).toList(growable: false),
    );
  }

  static Future<void> removeRecentPlaceSearch({
    required String keyword,
    required String target,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final current = _decodeList<RecentPlaceSearch>(
      prefs.getStringList(kRecentPlaceSearchesKey),
      RecentPlaceSearch.fromStorageString,
    );

    final normalizedKeyword = keyword.trim();
    final normalizedTarget = target.trim().toLowerCase() == 'start'
        ? 'start'
        : 'destination';

    final next = current
        .where(
          (item) =>
              !(item.keyword == normalizedKeyword &&
                  item.target == normalizedTarget),
        )
        .toList(growable: false);

    await prefs.setStringList(
      kRecentPlaceSearchesKey,
      next.map((item) => item.toStorageString()).toList(growable: false),
    );
  }

  static Future<List<RouteBookmark>> getRecentRoutes() async {
    final prefs = await SharedPreferences.getInstance();
    final current = _decodeList<RouteBookmark>(
      prefs.getStringList(kRecentRoutesKey),
      RouteBookmark.fromStorageString,
    );

    // 과거 데이터에 중복이 있을 수 있어 조회 시에도 한 번 정규화한다.
    final deduped = <RouteBookmark>[];
    for (final item in current) {
      final exists = deduped.any((saved) => _isSameRecentRoute(saved, item));
      if (!exists) {
        deduped.add(item);
      }
      if (deduped.length >= kMaxRecentRoutes) {
        break;
      }
    }
    return deduped;
  }

  static Future<void> addRecentRoute(RouteBookmark route) async {
    final prefs = await SharedPreferences.getInstance();
    final current = _decodeList<RouteBookmark>(
      prefs.getStringList(kRecentRoutesKey),
      RouteBookmark.fromStorageString,
    );

    final next = <RouteBookmark>[route];
    for (final item in current) {
      if (!_isSameRecentRoute(item, route)) {
        next.add(item);
      }
      if (next.length >= kMaxRecentRoutes) {
        break;
      }
    }

    await prefs.setStringList(
      kRecentRoutesKey,
      next.map((item) => item.toStorageString()).toList(growable: false),
    );
  }

  static Future<void> setRecentRoutes(List<RouteBookmark> routes) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = routes
        .take(kMaxRecentRoutes)
        .map((item) => item.toStorageString())
        .toList(growable: false);
    await prefs.setStringList(kRecentRoutesKey, encoded);
  }

  static Future<void> clearRecentRoutes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kRecentRoutesKey);
  }

  static bool _isSameRecentRoute(RouteBookmark a, RouteBookmark b) {
    if (a.isSameRoute(b)) {
      return true;
    }
    return _routeNameKey(a.start.name) == _routeNameKey(b.start.name) &&
        _routeNameKey(a.destination.name) == _routeNameKey(b.destination.name);
  }

  static String _routeNameKey(String value) {
    return value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  static Future<List<RouteBookmark>> getFavoriteRoutes() async {
    final prefs = await SharedPreferences.getInstance();
    return _decodeList<RouteBookmark>(
      prefs.getStringList(kFavoriteRoutesKey),
      RouteBookmark.fromStorageString,
    );
  }

  static Future<void> setFavoriteRoutes(List<RouteBookmark> routes) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = routes
        .take(kMaxFavoriteRoutes)
        .map((item) => item.toStorageString())
        .toList(growable: false);
    await prefs.setStringList(kFavoriteRoutesKey, encoded);
  }
}
