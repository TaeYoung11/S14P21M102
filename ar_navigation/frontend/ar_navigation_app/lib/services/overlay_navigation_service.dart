import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

/// 백그라운드 시 플로팅 오버레이 2D 네비게이션을 관리하는 서비스
class OverlayNavigationService {
  OverlayNavigationService._();

  static bool _isShowing = false;

  /// 오버레이 권한이 부여되었는지 확인
  static Future<bool> isPermissionGranted() async {
    try {
      return await FlutterOverlayWindow.isPermissionGranted();
    } catch (e) {
      debugPrint('[Overlay] 권한 확인 실패: $e');
      return false;
    }
  }

  /// 오버레이 권한 요청 (시스템 설정 화면으로 이동)
  static Future<bool> requestPermission() async {
    try {
      return await FlutterOverlayWindow.requestPermission() ?? false;
    } catch (e) {
      debugPrint('[Overlay] 권한 요청 실패: $e');
      return false;
    }
  }

  /// 오버레이 표시 (devicePixelRatio를 전달받아 정확한 크기 계산)
  static Future<void> show({double devicePixelRatio = 0}) async {
    if (_isShowing) return;

    try {
      final granted = await isPermissionGranted();
      if (!granted) {
        debugPrint('[Overlay] 권한 없음 - 오버레이 표시 건너뜀');
        return;
      }

      // 이미 활성화된 오버레이가 있으면 닫고 새로 열기
      final alreadyActive = await FlutterOverlayWindow.isActive();
      if (alreadyActive) {
        await FlutterOverlayWindow.closeOverlay();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }

      // 기기 밀도 계산 (전달받지 못한 경우 시스템에서 가져옴)
      final density = devicePixelRatio > 0
          ? devicePixelRatio
          : ui.PlatformDispatcher.instance.views.first.devicePixelRatio;

      // dp → px 변환 (WindowManager.LayoutParams는 px 단위)
      final widthPx = (200 * density).toInt();
      final heightPx = (260 * density).toInt();

      debugPrint('[Overlay] density=$density, size=${widthPx}x$heightPx px');

      await FlutterOverlayWindow.showOverlay(
        enableDrag: true,
        overlayTitle: '나어디가 네비게이션',
        overlayContent: '길 안내 중',
        flag: OverlayFlag.defaultFlag,
        visibility: NotificationVisibility.visibilityPublic,
        positionGravity: PositionGravity.auto,
        height: heightPx,
        width: widthPx,
        startPosition: const OverlayPosition(0, -100),
      );

      _isShowing = true;
      debugPrint('[Overlay] 오버레이 표시 완료');
    } catch (e, stack) {
      debugPrint('[Overlay] 표시 실패: $e');
      debugPrint('[Overlay] 스택: $stack');
      _isShowing = false;
    }
  }

  /// 오버레이 닫기
  static Future<void> close() async {
    try {
      final active = await FlutterOverlayWindow.isActive();
      if (active) {
        await FlutterOverlayWindow.closeOverlay();
      }
      _isShowing = false;
    } catch (e) {
      debugPrint('[Overlay] 닫기 실패: $e');
      _isShowing = false;
    }
  }

  /// 오버레이 활성 여부
  static Future<bool> isActive() async {
    try {
      return await FlutterOverlayWindow.isActive();
    } catch (e) {
      return false;
    }
  }

  /// 네비게이션 데이터를 오버레이로 전송
  static Future<void> sendNavigationData({
    required double currentLat,
    required double currentLng,
    required double destLat,
    required double destLng,
    required double heading,
    required double remainingDistance,
    required String targetName,
    required String modeLabel,
    String totalRemaining = '',
    List<Map<String, double>>? routePoints,
  }) async {
    // static 플래그가 꺼져 있으면 실제 오버레이 활성 상태를 확인하여 동기화
    if (!_isShowing) {
      try {
        final active = await FlutterOverlayWindow.isActive();
        if (active) {
          _isShowing = true;
        } else {
          return;
        }
      } catch (_) {
        return;
      }
    }

    try {
      final data = jsonEncode({
        'currentLat': currentLat,
        'currentLng': currentLng,
        'destLat': destLat,
        'destLng': destLng,
        'heading': heading,
        'remainingDistance': remainingDistance,
        'targetName': targetName,
        'modeLabel': modeLabel,
        'totalRemaining': totalRemaining,
        // ignore: use_null_aware_elements
        if (routePoints != null) 'routePoints': routePoints,
      });

      await FlutterOverlayWindow.shareData(data);
    } catch (e) {
      // 전송 실패 시 조용히 무시 (오버레이가 이미 닫혔을 수 있음)
    }
  }

  static bool get isShowing => _isShowing;
}
