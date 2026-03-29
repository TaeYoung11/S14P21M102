import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:kakao_map_plugin/kakao_map_plugin.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_settings.dart';
import 'background_navigation_service.dart';
import 'css_style.dart';
import 'route_flow/route_manager.dart';
import 'router.dart';
import 'main_holder.dart';
import 'permission_screen.dart';
import 'services/overlay_navigation_service.dart';
import 'overlay_navigation_entry.dart' as overlay_entry;

const String kPermissionApprovedKey = 'permission_approved_once';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const bool useHardcodedKakaoJsKeyForDebug = true;
  const String hardcodedKakaoJsKey = '545a941948da1f771f0750a8d262b52b';

  String kakaoApiKey = '';
  String kakaoBaseUrl = 'https://localhost:8080/q';

  try {
    await dotenv.load(fileName: '.env');
    kakaoApiKey = (dotenv.env['KAKAO_JS_KEY'] ?? '').trim();
    kakaoBaseUrl = (dotenv.env['KAKAO_BASE_URL'] ?? kakaoBaseUrl).trim();
    if (kakaoBaseUrl.startsWith('http://')) {
      kakaoBaseUrl = kakaoBaseUrl.replaceFirst('http://', 'https://');
    }
    if (kakaoBaseUrl.isNotEmpty && !kakaoBaseUrl.endsWith('/')) {
      kakaoBaseUrl = '$kakaoBaseUrl/';
    }
  } catch (_) {
    // Keep app startup alive even if .env is missing/misconfigured.
    kakaoApiKey = '';
  }

  if (useHardcodedKakaoJsKeyForDebug) {
    kakaoApiKey = hardcodedKakaoJsKey;
  }

  AuthRepository.initialize(appKey: kakaoApiKey, baseUrl: kakaoBaseUrl);
  try {
    await BackgroundNavigationService.configure();

    final backgroundEnabled =                                                                                                                 
        await AppSettingsStorage.getBackgroundPlaybackEnabled();
    if (backgroundEnabled) {
      await BackgroundNavigationService.start();
    }
  } catch (e) {
    // Never block app launch because of optional notification feature.
    debugPrint('Notification init skipped: $e');
  }

  final prefs = await SharedPreferences.getInstance();
  final isPermissionApproved = prefs.getBool(kPermissionApprovedKey) ?? false;

  // overlay_navigation_entry.dart의 overlayMain 진입점을 release 빌드에서도 tree-shake 방지
  // (assert는 release에서 제거되므로, 실제 참조를 유지)
  _keepOverlayEntryPoint();

  runApp(MyApp(isPermissionApproved: isPermissionApproved));
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, required this.isPermissionApproved});

  final bool isPermissionApproved;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      // 앱이 완전히 종료될 때 모든 백그라운드 서비스 정리
      BackgroundNavigationService.stop();
      OverlayNavigationService.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AR Navigation',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      navigatorKey: RouteManager.instance.navigatorKey,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.9)),
          child: Stack(
            children: [
              child!,
              /* 테스트용 다음 단계 이동 버튼 (필요시 주석 해제)
              Positioned(
                right: 20,
                bottom: 150,
                child: FloatingActionButton(
                  mini: true,
                  backgroundColor: Colors.redAccent.withValues(alpha: 0.7),
                  onPressed: () {
                    RouteManager.instance.nextStep();
                  },
                  child: const Icon(Icons.skip_next, color: Colors.white),
                ),
              ),
              */
            ],
          ),
        );
      },
      onGenerateRoute: AppRouter.generateRoute,
      home: widget.isPermissionApproved
          ? const MainHolder()
          : const PermissionScreen(),
    );
  }
}

/// Release 빌드에서 overlay_navigation_entry.dart가 tree-shake되지 않도록
/// overlayMain 진입점을 참조합니다 (@pragma만으로 불충분한 경우 대비).
@pragma('vm:prefer-inline')
void _keepOverlayEntryPoint() {
  overlay_entry.overlayMain.hashCode;
}
