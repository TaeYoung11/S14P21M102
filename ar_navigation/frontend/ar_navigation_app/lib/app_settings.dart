import 'package:shared_preferences/shared_preferences.dart';

const String kBackgroundPlaybackEnabledKey = 'background_playback_enabled';
const String kVibrationEnabledKey = 'vibration_enabled';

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
}
