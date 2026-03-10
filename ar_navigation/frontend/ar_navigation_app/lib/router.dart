import 'package:flutter/material.dart';

import 'permission_screen.dart';
import 'main_holder.dart';
import 'screens/transition/loading_screen.dart';
import 'screens/ar/indoor_ar_screen.dart';
import 'screens/ar/outdoor_ar_screen.dart';

/// 중앙 집중형 라우터 및 경로 상수 모음
///
/// 네비게이션을 모두 `Navigator.pushNamed` / `pushReplacementNamed` 형태로 바꿔
/// 화면 단위로 경로를 관리할 수 있도록 도와줍니다.
class Routes {
  static const String permission = '/';
  static const String mainHolder = '/main';
  static const String loadingIndoor = '/loading_indoor';
  static const String indoorAr = '/indoor_ar';
  static const String outdoorAr = '/outdoor_ar';
}

class AppRouter {
  static Route<dynamic>? generateRoute(RouteSettings settings) {
    switch (settings.name) {
      case Routes.permission:
        return MaterialPageRoute(builder: (_) => const PermissionScreen());
      case Routes.mainHolder:
        return MaterialPageRoute(builder: (_) => const MainHolder());
      case Routes.loadingIndoor:
        final message = settings.arguments as String?;
        return MaterialPageRoute(
            builder: (_) => ModeLoadingScreen(message: message ?? "실내 모드로 전환 중..."));
      case Routes.indoorAr:
        return MaterialPageRoute(builder: (_) => const IndoorArScreen());
      case Routes.outdoorAr:
        final destination = settings.arguments as String?;
        return MaterialPageRoute(builder: (_) => OutdoorArScreen(destination: destination));
      default:
        return MaterialPageRoute(
          builder: (_) => Scaffold(
            body: Center(child: Text('Unknown route: \\${settings.name}')),
          ),
        );
    }
  }
}
