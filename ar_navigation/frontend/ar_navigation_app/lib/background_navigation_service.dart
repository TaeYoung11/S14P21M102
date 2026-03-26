import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';

const Duration _kInterval = Duration(seconds: 10);
const int _kNotificationId = 3001;

@pragma('vm:entry-point')
Future<void> backgroundServiceEntryPoint(ServiceInstance service) async {
  await _backgroundServiceOnStart(service);
}

@pragma('vm:entry-point')
Future<void> _backgroundServiceOnStart(ServiceInstance service) async {
  Future<void> ensureForegroundMode() async {
    if (service is AndroidServiceInstance) {
      final isForeground = await service.isForegroundService();
      if (!isForeground) {
        await service.setAsForegroundService();
      }
    }
  }

  String _currentTitle = '나어디가';
  String _currentMessage = '현재 백그라운드에서 길 안내 중입니다';

  Future<void> tick() async {
    try {
      await ensureForegroundMode();
      if (service is AndroidServiceInstance) {
        await service.setForegroundNotificationInfo(
          title: _currentTitle,
          content: _currentMessage,
        );
      }
    } catch (e) {
      debugPrint('알림 갱신 실패: $e');
    }
  }

  await tick();
  final timer = Timer.periodic(_kInterval, (_) => tick());

  service.on('tick-now').listen((_) => tick());

  service.on('update-status').listen((data) {
    if (data != null) {
      if (data['title'] != null) _currentTitle = data['title'];
      if (data['message'] != null) _currentMessage = data['message'];
      tick();
    }
  });

  service.on('stop-service').listen((_) async {
    timer.cancel();
    await service.stopSelf();
  });
}

// 백그라운드(화면 밖)에서 길 안내를 계속 유지해주는 관리 클래스입니다.
class BackgroundNavigationService {
  BackgroundNavigationService._();

  static final FlutterBackgroundService _service = FlutterBackgroundService();
  static bool _configured = false;
  static Timer? _watchdogTimer;
  static bool _watchdogBusy = false;

  // 1. 백그라운드 서비스 초기 설정 (알림창 디자인, 기본 세팅)
  static Future<void> configure() async {
    if (_configured) {
      return;
    }

    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: backgroundServiceEntryPoint, // 백그라운드 실행 진입점
        autoStart: false,
        autoStartOnBoot: false,
        isForegroundMode: true, // 안드로이드 상단바에 고정시켜서 강제 종료 방지
        foregroundServiceTypes: [AndroidForegroundType.dataSync],
        initialNotificationTitle: '나어디가',
        initialNotificationContent: '백그라운드 길 안내 준비 중입니다.',
        foregroundServiceNotificationId: _kNotificationId,
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
      ),
    );

    _configured = true;
  }

  // 2. 백그라운드 길 안내 시작
  static Future<void> start() async {
    await configure();

    final running = await _service.isRunning();
    if (running) {
      // Avoid reusing an old isolate that may still have stale notification text.
      _service.invoke('stop-service');
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }

    await _service.startService();
    await Future<void>.delayed(const Duration(milliseconds: 500));

    _service.invoke('tick-now'); // 시작하자마자 즉시 알림창 업데이트 요청
    _startWatchdog();
  }

  // 3. 백그라운드 길 안내 종료
  static Future<void> stop() async {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;

    if (await _service.isRunning()) {
      _service.invoke('stop-service'); // 종료 신호 보내기
    }
  }

  static void _startWatchdog() {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(const Duration(seconds: 10), (_) async {
      if (_watchdogBusy) {
        return;
      }

      _watchdogBusy = true;
      try {
        final running = await _service.isRunning();
        if (!running) {
          await _service.startService();
        }
        _service.invoke('tick-now');
      } catch (e) {
        debugPrint('워치독 복구 실패: $e');
      } finally {
        _watchdogBusy = false;
      }
    });
  }

  // 4. 알림창 정보 업데이트
  static void updateStatus(String title, String message) {
    if (_configured) {
      _service.invoke('update-status', {'title': title, 'message': message});
    }
  }
}