import 'package:shared_preferences/shared_preferences.dart';

const String kBackgroundPlaybackEnabledKey = 'background_playback_enabled';

class AppSettingsStorage {
  static Future<bool> getBackgroundPlaybackEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kBackgroundPlaybackEnabledKey) ?? false;
  }

  static Future<void> setBackgroundPlaybackEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kBackgroundPlaybackEnabledKey, enabled);
  }
}
