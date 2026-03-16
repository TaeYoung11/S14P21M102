import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const String kBackgroundPlaybackEnabledKey = 'background_playback_enabled';
const String kVibrationEnabledKey = 'vibration_enabled';
const String kFavoriteDestinationsKey = 'favorite_destinations';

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

class AppSettingsStorage {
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
    // StringList(JSON) 형태로 저장된 값을 모델 리스트로 복원한다.
    final rawList = prefs.getStringList(kFavoriteDestinationsKey) ??
        const <String>[];

    final favorites = rawList
        .map(FavoriteDestination.fromStorageString)
        .whereType<FavoriteDestination>()
        .toList();

    return favorites;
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
}
