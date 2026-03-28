import 'package:vibration/vibration.dart';

class VibrationUtil {
  VibrationUtil._();

  /// 도착 직전 알림 (최대 세기 연속 7회 — 옆사람도 느낄 정도)
  static Future<void> notifyApproaching() async {
    if (await Vibration.hasVibrator()) {
      if (await Vibration.hasCustomVibrationsSupport()) {
        Vibration.vibrate(
          pattern: [0, 1000, 150, 1000, 150, 1000, 150, 1000, 150, 1000, 150, 1000, 150, 1000],
          intensities: [0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255],
        );
      } else {
        Vibration.vibrate(duration: 8000);
      }
    }
  }

  /// 최종 하차 알림 (최대 세기 연속 6회 — 강렬하게)
  /// 반복은 AlightingNotificationScreen의 Timer가 담당합니다.
  static Future<void> notifyArrival() async {
    if (await Vibration.hasVibrator()) {
      if (await Vibration.hasCustomVibrationsSupport()) {
        Vibration.vibrate(
          pattern: [0, 1000, 200, 1000, 200, 1000, 200, 1000, 200, 1000, 200, 1000],
          intensities: [0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255],
        );
      } else {
        Vibration.vibrate(duration: 7000);
      }
    }
  }
}
