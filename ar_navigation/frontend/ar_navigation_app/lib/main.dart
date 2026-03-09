import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:kakao_map_plugin/kakao_map_plugin.dart';
import 'permission_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const bool useHardcodedKakaoJsKeyForDebug = true;                      
  const String hardcodedKakaoJsKey = '545a941948da1f771f0750a8d262b52b';

  String kakaoApiKey = '';
  String kakaoBaseUrl = 'https://localhost:8080/';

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

  AuthRepository.initialize(
    appKey: kakaoApiKey,
    baseUrl: kakaoBaseUrl,
  );

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AR Navigation',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF8ECFA8)),
        scaffoldBackgroundColor: const Color(0xFFEFF8F1),
      ),
      // 최초 실행 시 권한 설정 화면 노출
      home: const PermissionScreen(),
    );
  }
}