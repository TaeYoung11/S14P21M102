import 'package:vibration/vibration.dart';

class VibrationUtil {
  VibrationUtil._();

  /// 도착 직전 알림 (약한 진동)
  static Future<void> notifyApproaching() async {
    if (await Vibration.hasVibrator() ?? false) {
      // 500ms 동안 약한 세기(128)로 진동
      // ( intensities는 지원하는 기기에서만 작동 )
      Vibration.vibrate(
        duration: 500,
        amplitude: 128,
      );
    }
  }

  /// 최종 도착 알림 (강한 진동)
  static Future<void> notifyArrival() async {
    if (await Vibration.hasVibrator() ?? false) {
      // 강한 진동 패턴: 500ms 진동, 200ms 대기, 800ms 진동
      if (await Vibration.hasCustomVibrationsSupport() ?? false) {
        Vibration.vibrate(
          pattern: [0, 500, 200, 800],
          intensities: [0, 255, 0, 255],
        );
      } else {
        Vibration.vibrate(duration: 1500);
      }
    }
  }
}
