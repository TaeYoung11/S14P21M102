import 'package:ar_navigation_app/screens/search/route_detail_screen.dart';
import 'package:ar_navigation_app/screens/search/models/route_api_models.dart';
import 'package:ar_navigation_app/screens/search/route_selection_screen.dart';
import 'package:flutter/material.dart';

import 'permission_screen.dart';
import 'main_holder.dart';
import 'screens/transition/loading_screen.dart';
import 'screens/ar/indoor_ar_screen.dart';
import 'screens/ar/outdoor_ar_screen.dart';
import 'screens/transport/subway_status_screen.dart';

/// 중앙 집중형 라우터 및 경로 상수 모음
/// 네비게이션을 모두 `Navigator.pushNamed` / `pushReplacementNamed` 형태로 바꿔
/// 화면 단위로 경로를 관리할 수 있도록 도와줍니다.
class Routes {
  static const String permission = '/';
  static const String mainHolder = '/main';
  static const String loadingIndoor = '/loading_indoor';
  static const String loadingOutdoor = '/loading_outdoor'; // 실외 로딩 추가
  static const String indoorAr = '/indoor_ar';
  static const String outdoorAr = '/outdoor_ar';
  static const String subwayStatus = '/subway_status';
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
        final args = settings.arguments as dynamic;
        String? message;
        dynamic nextArgs;
        String? mode;

        if (args is Map<String, dynamic>) {
          message = args['message'];
          nextArgs = args['entranceName'];
          mode = args['mode'];
        } else if (args is String) {
          message = args;
        }

        return MaterialPageRoute(
          builder: (_) => ModeLoadingScreen(
            message: message ?? "실내 모드로 전환 중...",
            nextRoute: Routes.indoorAr,
            nextRouteArguments: {'entranceName': nextArgs, 'mode': mode},
          ),
        );

      case Routes.loadingOutdoor:
        final message = settings.arguments as String?;
        return MaterialPageRoute(
          builder: (_) => ModeLoadingScreen(
            message: message ?? "실외 모드로 전환 중...",
            nextRoute: Routes.outdoorAr,
            nextRouteArguments: "역삼역", // 기본값
            showGpsRecovery: true, // GPS 복구 시뮬레이션 활성화
          ),
        );

      case Routes.indoorAr:
        final args = settings.arguments as Map<String, dynamic>?;
        return MaterialPageRoute(
          builder: (_) => IndoorArScreen(
            entranceName: args?['entranceName'],
            mode: args?['mode'], // 모드 전달
          ),
        );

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
            initialStartLocation: args?.initialStartLocation,
            initialDestinationLocation: args?.initialDestinationLocation,
          ),
        );

      case Routes.routeDetail:
        final args = settings.arguments as RouteDetailArguments?;
        return MaterialPageRoute(
          builder: (_) => RouteDetailScreen(arguments: args),
        );

      default:
        return MaterialPageRoute(
          builder: (_) => Scaffold(
            body: Center(child: Text('Unknown route: ${settings.name}')),
          ),
        );
    }
  }
}
