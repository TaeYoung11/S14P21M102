import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_background_service_android/flutter_background_service_android.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

@pragma('vm:entry-point')
Future<void> backgroundServiceEntryPoint(ServiceInstance service) async {
  await BackgroundNavigationService._onStart(service);
}

// 백그라운드(화면 밖)에서 길 안내를 계속 유지해주는 관리 클래스입니다.
class BackgroundNavigationService {
  BackgroundNavigationService._();

  // 알림창 복구/갱신 주기 (10초)
  // 스와이프로 사라진 경우에도 다음 heartbeat에서 다시 표시됩니다.
  static const Duration _interval = Duration(seconds: 10);
  static const String _channelId = 'background_navigation_channel';
  static const int _notificationId = 3001;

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
        notificationChannelId: _channelId,
        initialNotificationTitle: '나어디가',
        initialNotificationContent: '백그라운드 길 안내 준비 중입니다.',
        foregroundServiceNotificationId: _notificationId,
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

    // Clear any lingering notification immediately on stop.
    final plugin = FlutterLocalNotificationsPlugin();
    try {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      await plugin.initialize(settings: settings);
      await plugin.cancel(id: _notificationId);
    } catch (_) {
      // Best-effort cleanup only.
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
        print('⚠️ 워치독 복구 실패: $e');
      } finally {
        _watchdogBusy = false;
      }
    });
  }

  // -----------------------------------------------------------------
  // 4. 실제 백그라운드에서 돌아가는 핵심 작업 (앱 화면과 별개로 동작)
  // -----------------------------------------------------------------
  @pragma('vm:entry-point') // 플러터 엔진이 백그라운드에서도 이 함수를 찾을 수 있게 하는 필수 태그
  static Future<void> _onStart(ServiceInstance service) async {
    DartPluginRegistrant.ensureInitialized();

    final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
    try {
      const initializationSettings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      await flutterLocalNotificationsPlugin.initialize(
        settings: initializationSettings,
      );
    } catch (e) {
      print('⚠️ 로컬 알림 초기화 실패: $e');
    }

    Future<void> ensureForegroundMode() async {
      if (service is AndroidServiceInstance) {
        final isForeground = await service.isForegroundService();
        if (!isForeground) {
          await service.setAsForegroundService();
        }
      }
    }

    // 10초마다 실행될 알림 갱신 및 복구 heartbeat
    Future<void> tick() async {
      try {
        await ensureForegroundMode();

        final now = DateTime.now();
        final message =
          '현재 백그라운드에서 길 안내 중입니다';

        print('✅ 백그라운드 작동 중: $now'); // 디버그 콘솔 테스트용 로그

        // 안드로이드 포그라운드 알림 갱신
        if (service is AndroidServiceInstance) {
          await service.setForegroundNotificationInfo(
            title: '나어디가',
            content: message,
          );
        }

        await flutterLocalNotificationsPlugin.show(
          id: _notificationId,
          title: '나어디가',
          body: message,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              _channelId,
              'Background Navigation',
              importance: Importance.low,
              priority: Priority.low,
              ongoing: true,
              autoCancel: false,
              onlyAlertOnce: true,
              category: AndroidNotificationCategory.service,
            ),
          ),
        );

      } catch (e) {
        print('⚠️ 알림 갱신 실패: $e');
      }
    }

    await tick();
    // 설정한 10초 주기마다 tick() 함수 반복 실행
    final timer = Timer.periodic(_interval, (_) => tick());

    // 메인 앱에서 보내는 신호(이벤트) 수신 처리
    service.on('tick-now').listen((_) => tick()); // 즉시 갱신 신호
    
    service.on('stop-service').listen((_) async { // 종료 신호
      timer.cancel(); // 10초 타이머 끄기
      await flutterLocalNotificationsPlugin.cancel(id: _notificationId);
      await service.stopSelf(); // 백그라운드 서비스 완전 종료
    });
  }
}