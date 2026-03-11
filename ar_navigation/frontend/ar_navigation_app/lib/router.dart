import 'package:ar_navigation_app/screens/search/route_detail_screen.dart';
import 'package:ar_navigation_app/screens/search/route_selection_screen.dart';
import 'package:flutter/material.dart';

import 'permission_screen.dart';
import 'main_holder.dart';
import 'screens/transition/loading_screen.dart';
import 'screens/ar/indoor_ar_screen.dart';
import 'screens/ar/outdoor_ar_screen.dart';
import 'screens/transport/subway_status_screen.dart'; // 새로 추가된 화면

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
  static const String subwayStatus = '/subway_status'; // 지하철 이동 상태 경로
  static const String routeSelection = '/route_selection';
static const String routeDetail = '/route_detail';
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
          builder: (_) => ModeLoadingScreen(
            message: message ?? "실내 모드로 전환 중...",
            nextRoute: Routes.indoorAr, // 로딩 완료 후 이동할 경로 지정
          ),
        );
        
      case Routes.indoorAr:
        return MaterialPageRoute(builder: (_) => const IndoorArScreen());
        
      case Routes.outdoorAr:
        final destination = settings.arguments as String?;
        return MaterialPageRoute(
          builder: (_) => OutdoorArScreen(destination: destination ?? ""),
        );
        
      case Routes.subwayStatus:
        // 지하철 이동 상태 화면 라우팅
        return MaterialPageRoute(builder: (_) => const SubwayStatusScreen());
        
      case Routes.routeSelection:
        final args = settings.arguments as RouteSelectionArguments?;
        return MaterialPageRoute(
          builder: (_) => RouteSelectionScreen(
            initialStart: args?.initialStart ?? '',
            initialDestination: args?.initialDestination ?? '',
          ),
        );
      
      case Routes.routeDetail:
        return MaterialPageRoute(builder: (_) => const RouteDetailScreen());
        
      default:
        return MaterialPageRoute(
          builder: (_) => Scaffold(
            body: Center(child: Text('Unknown route: ${settings.name}')),
          ),
        );
    }
  }
}