import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Unity AR 내비게이션을 실행하는 런처
///
/// 사용 예시:
/// ```dart
/// await UnityARLauncher.launch(
///   startLat: 37.501484,
///   startLon: 127.039514,
///   endLat: 37.500482,
///   endLon: 127.037241,
/// );
/// ```
class UnityARLauncher {
  static const _channel = MethodChannel('com.example.ar_navigation_app/unity');

  /// Unity AR 내비게이션 Activity를 실행합니다.
  ///
  /// [startLat], [startLon]: 출발지 위도/경도
  /// [endLat], [endLon]: 목적지 위도/경도
  static Future<bool> launch({
    required double startLat,
    required double startLon,
    required double endLat,
    required double endLon,
  }) async {
    try {
      final result = await _channel.invokeMethod('launchUnityAR', {
        'startLat': startLat,
        'startLon': startLon,
        'endLat': endLat,
        'endLon': endLon,
      });
      return result == true;
    } on PlatformException catch (e) {
      debugPrint('[UnityARLauncher] 실행 실패 (${e.code}): ${e.message}');
      return false;
    } catch (e) {
      debugPrint('[UnityARLauncher] 예기치 않은 오류: $e');
      return false;
    }
  }
}
