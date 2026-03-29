import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Unity AR 내비게이션을 실행하는 런처
class UnityARLauncher {
  static const _channel = MethodChannel('com.example.ar_navigation_app/unity');
  static const _eventChannel = EventChannel('com.example.ar_navigation_app/unity_events');

  /// Unity 상태 이벤트를 수신하는 스트림 (unityLoading, unityReady)
  static Stream<String> get unityEvents => _eventChannel.receiveBroadcastStream().cast<String>();

  /// Unity AR 내비게이션 Activity를 실행합니다.
  static Future<bool> launch({
    required double startLat,
    required double startLon,
    required double endLat,
    required double endLon,
    List<Map<String, double>>? waypoints,
  }) async {
    try {
      final result = await _channel.invokeMethod('launchUnityAR', {
        'startLat': startLat,
        'startLon': startLon,
        'endLat': endLat,
        'endLon': endLon,
        'waypoints': waypoints != null ? jsonEncode(waypoints) : "[]",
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

  /// Unity 프로세스를 백그라운드에서 미리 로딩(Warm-up)합니다.
  /// 앱 시작 시 또는 경로 상세 화면 진입 시 호출하여 스플래시 노출을 방지합니다.
  static Future<void> warmUp() async {
    try {
      await _channel.invokeMethod('warmUpUnityAR');
    } catch (e) {
      debugPrint('[UnityARLauncher] Warm-up 실패: $e');
    }
  }
}
