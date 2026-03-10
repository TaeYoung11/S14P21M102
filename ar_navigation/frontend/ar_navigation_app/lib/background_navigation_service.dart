import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_background_service_android/flutter_background_service_android.dart';

import 'notification_service.dart';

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

  // 1. 백그라운드 서비스 초기 설정 (알림창 디자인, 기본 세팅)
  static Future<void> configure() async {
    if (_configured) {
      return;
    }

    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: _onStart, // 백그라운드 실행 시 작동할 메인 함수 연결
        autoStart: false,
        autoStartOnBoot: false,
        isForegroundMode: true, // 안드로이드 상단바에 고정시켜서 강제 종료 방지
        notificationChannelId: _channelId,
        initialNotificationTitle: 'AR Navigation',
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

    if (!await _service.isRunning()) {
      await _service.startService();
    }

    _service.invoke('tick-now'); // 시작하자마자 즉시 알림창 업데이트 요청
  }

  // 3. 백그라운드 길 안내 종료
  static Future<void> stop() async {
    if (await _service.isRunning()) {
      _service.invoke('stop-service'); // 종료 신호 보내기
    }
  }

  // -----------------------------------------------------------------
  // 4. 실제 백그라운드에서 돌아가는 핵심 작업 (앱 화면과 별개로 동작)
  // -----------------------------------------------------------------
  @pragma('vm:entry-point') // 플러터 엔진이 백그라운드에서도 이 함수를 찾을 수 있게 하는 필수 태그
  static Future<void> _onStart(ServiceInstance service) async {
    DartPluginRegistrant.ensureInitialized();

    await AppNotificationService.instance.initialize();

    // 10초마다 실행될 알림 갱신 및 복구 heartbeat
    Future<void> tick() async {
      final now = DateTime.now();
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      final ss = now.second.toString().padLeft(2, '0');
      final message = '현재 백그라운드에서 길 안내 중입니다. ($hh:$mm:$ss)';

      print('✅ 백그라운드 작동 중: $now'); // 디버그 콘솔 테스트용 로그

      // 안드로이드 상단 알림창 내용 갱신
      if (service is AndroidServiceInstance) {
        await service.setForegroundNotificationInfo(
          title: 'AR Navigation',
          content: message,
        );
      }
    }

    await tick();
    // 설정한 10초 주기마다 tick() 함수 반복 실행
    final timer = Timer.periodic(_interval, (_) => tick());

    // 메인 앱에서 보내는 신호(이벤트) 수신 처리
    service.on('tick-now').listen((_) => tick()); // 즉시 갱신 신호
    
    service.on('stop-service').listen((_) async { // 종료 신호
      timer.cancel(); // 10초 타이머 끄기
      await service.stopSelf(); // 백그라운드 서비스 완전 종료
    });
  }
}