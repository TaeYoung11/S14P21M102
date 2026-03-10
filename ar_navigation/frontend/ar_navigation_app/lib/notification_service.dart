import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';

/// 앱 내 알림(내비게이션 상태 등)을 관리하는 서비스 클래스
class AppNotificationService {
  // 1. 싱글톤 패턴 적용: 외부에서 생성자를 호출하지 못하도록 private 생성자 선언
  AppNotificationService._();

  // 2. 외부에서 접근 가능한 단일 인스턴스 생성
  static final AppNotificationService instance = AppNotificationService._();

  // --- 안드로이드 알림 채널 설정 값 ---
  static const String _channelId = 'background_navigation_channel';
  static const String _channelName = 'Background Navigation';
  static const String _channelDescription = 'Shows ongoing background navigation status.';
  
  // 알림 고유 ID: 이 ID가 같으면 알림이 새로 쌓이지 않고 기존 알림 내용만 업데이트됨
  static const int _backgroundNotificationId = 3001;

  // 알림 플러그인 인스턴스
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  
  // 초기화 여부 플래그
  bool _isInitialized = false;

  /// 서비스 초기화 및 OS별 권한 요청
  Future<void> initialize() async {
    try {
      // 안드로이드 초기화 설정 (앱 아이콘 사용)
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      
      // iOS 초기화 설정
      const iosInit = DarwinInitializationSettings();
      
      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: iosInit,
      );

      // 플러그인 초기화 실행
      await _plugin.initialize(initSettings);

      // 안드로이드 13 이상에서 알림 권한 요청
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();

      // iOS 알림(경고, 배지, 소리) 권한 요청
      await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);

      _isInitialized = true;
    } on MissingPluginException {
      // 플러그인이 아직 준비되지 않은 경우 예외 처리
      _isInitialized = false;
      print('⚠️ Local notifications plugin is not available yet.');
    } catch (e) {
      _isInitialized = false;
      print('⚠️ Failed to initialize local notifications: $e');
    }
  }

  /// 백그라운드 내비게이션 상태 알림을 표시하거나 업데이트
  /// [message]: 알림창에 표시될 상세 텍스트 (예: '50m 앞 우회전')
  Future<void> showOrUpdateBackgroundStatus(String message) async {
    if (!_isInitialized) return;

    // 안드로이드 전용 알림 상세 설정
    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.low,     // 중요도 낮음: 소리/진동 없이 조용히 표시
      priority: Priority.low,         // 우선순위 낮음
      ongoing: true,                  // 사용자가 스와이프로 지울 수 없게 고정
      autoCancel: false,
      onlyAlertOnce: true,            // 알림 갱신 시 매번 소리나지 않게 설정
      category: AndroidNotificationCategory.service, // 시스템에 '서비스' 관련 알림임을 알림
    );

    // iOS 전용 알림 상세 설정
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: false,
      presentSound: false,
    );

    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      // 지정된 ID(_backgroundNotificationId)로 알림 실행
      // 같은 ID를 사용하므로 새로운 알림이 뜨는 대신 기존 내용이 message로 교체됨
      await _plugin.show(
        _backgroundNotificationId,
        '나어디가', // 알림 제목
        message,         // 실시간 변경될 메시지
        details,
      );
    } on MissingPluginException {
      _isInitialized = false;
    }
  }

  /// 표시 중인 백그라운드 고정 알림을 제거
  Future<void> cancelBackgroundStatus() async {
    if (!_isInitialized) return;
    
    try {
      // 특정 ID의 알림만 취소하여 상단바에서 제거
      await _plugin.cancel(_backgroundNotificationId);
    } on MissingPluginException {
      _isInitialized = false;
    }
  }
}