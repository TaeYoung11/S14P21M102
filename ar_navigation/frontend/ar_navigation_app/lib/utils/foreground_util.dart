import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 백그라운드/잠금 상태에서 앱을 포그라운드로 끌어올리는 유틸리티.
/// Android MethodChannel을 통해 네이티브 코드를 호출합니다.
class ForegroundUtil {
  ForegroundUtil._();

  static const _channel =
      MethodChannel('com.example.ar_navigation_app/foreground');

  /// 앱을 포그라운드로 가져오고 화면을 켭니다.
  /// 잠금 화면 위에 표시되며, 화면이 꺼져 있으면 자동으로 켜집니다.
  static Future<void> bringToForeground() async {
    try {
      await _channel.invokeMethod('bringToForeground');
    } catch (e) {
      debugPrint('[ForegroundUtil] bringToForeground failed: $e');
    }
  }

  /// 알람 스타일 전체 화면 하차 알림을 표시합니다.
  /// 잠금 화면 위에 알람처럼 앱 화면을 직접 띄웁니다.
  static Future<void> showAlightingAlarm({
    required String destination,
  }) async {
    try {
      await _channel.invokeMethod('showAlightingAlarm', {
        'destination': destination,
      });
    } catch (e) {
      debugPrint('[ForegroundUtil] showAlightingAlarm failed: $e');
    }
  }

  /// 잠금화면 위 표시 플래그를 해제합니다.
  /// 하차 완료 후 다음 화면(도보 등)이 정상 동작하도록 합니다.
  static Future<void> clearLockScreenFlags() async {
    try {
      await _channel.invokeMethod('clearLockScreenFlags');
    } catch (e) {
      debugPrint('[ForegroundUtil] clearLockScreenFlags failed: $e');
    }
  }

  /// 하차 알림 알람을 해제합니다.
  static Future<void> dismissAlightingAlarm() async {
    try {
      await _channel.invokeMethod('dismissAlightingAlarm');
    } catch (e) {
      debugPrint('[ForegroundUtil] dismissAlightingAlarm failed: $e');
    }
  }
}
