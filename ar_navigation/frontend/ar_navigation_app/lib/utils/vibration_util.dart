import 'package:vibration/vibration.dart';

class VibrationUtil {
  VibrationUtil._();

  /// 도착 직전 알림 (강한 진동 5회, amplitude 255)
  static Future<void> notifyApproaching() async {
    if (await Vibration.hasVibrator()) {
      if (await Vibration.hasCustomVibrationsSupport()) {
        Vibration.vibrate(
          pattern: [0, 400, 200, 400, 200, 400, 200, 400, 200, 400],
          intensities: [0, 255, 0, 255, 0, 255, 0, 255, 0, 255],
        );
      } else {
        Vibration.vibrate(duration: 3000);
      }
    }
  }

  /// 최종 도착 알림 (중간 진동 1회 패턴, amplitude 180)
  /// 반복은 AlightingNotificationScreen의 Timer가 담당합니다.
  static Future<void> notifyArrival() async {
    if (await Vibration.hasVibrator()) {
      if (await Vibration.hasCustomVibrationsSupport()) {
        Vibration.vibrate(
          pattern: [0, 500, 400, 500, 400, 500, 400, 500],
          intensities: [0, 180, 0, 180, 0, 180, 0, 180],
        );
      } else {
        Vibration.vibrate(duration: 3000);
      }
    }
  }
}
