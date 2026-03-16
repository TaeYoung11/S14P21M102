import 'package:ar_navigation_app/screens/search/route_detail_screen.dart';
import 'package:ar_navigation_app/screens/search/models/route_api_models.dart';
import 'package:ar_navigation_app/screens/search/route_selection_screen.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'permission_screen.dart';
import 'main_holder.dart';
import 'screens/transition/loading_screen.dart';
import 'screens/transition/destination_arrived_screen.dart';
import 'screens/ar/indoor_ar_screen.dart';
import 'screens/ar/ar_flow_test_screen.dart';
import 'screens/ar/models/route_step.dart';
import 'screens/ar/models/transport_type.dart';
import 'screens/ar/outdoor_ar_screen.dart';
import 'screens/transport/subway_status_screen.dart';

/// 중앙 집중형 라우터 및 경로 상수 모음
/// 네비게이션을 모두 `Navigator.pushNamed` / `pushReplacementNamed` 형태로 바꿔
/// 화면 단위로 경로를 관리할 수 있도록 도와줍니다.
class Routes {
  static const String permission = '/';
  static const String mainHolder = '/main';
  // 개발/QA용 테스트 진입 화면.
  static const String arFlowTest = '/ar_flow_test';
  static const String loadingIndoor = '/loading_indoor';
  static const String loadingOutdoor = '/loading_outdoor'; // 실외 로딩 추가
  static const String indoorAr = '/indoor_ar';
  static const String outdoorAr = '/outdoor_ar';
  // 도보 목적지 안내 완료(도착) 화면.
  static const String destinationArrived = '/destination_arrived';
  static const String subwayStatus = '/subway_status';
  static const String routeSelection = '/route_selection';
  static const String routeDetail = '/route_detail';
}

/// 앱 전역 라우터.
///
/// - `Navigator.pushNamed`/`pushReplacementNamed`를 통한 화면 전환을 일원화
/// - 일부 라우트는 테스트/호환을 위해 여러 arguments 타입을 동시에 지원
class AppRouter {
  static Route<dynamic>? generateRoute(RouteSettings settings) {
    switch (settings.name) {
      case Routes.permission:
        return MaterialPageRoute(builder: (_) => const PermissionScreen());

      case Routes.mainHolder:
        return MaterialPageRoute(builder: (_) => const MainHolder());

      case Routes.arFlowTest:
        return MaterialPageRoute(builder: (_) => const ArFlowTestScreen());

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
        // arguments 지원(호환/테스트 목적):
        // 1) RouteStep: transportType + 목적지 + 좌표(권장)
        // 2) Map: {transportType, destination, destinationPosition}
        // 3) String: 목적지 이름(레거시)
        final args = settings.arguments;
        if (args is RouteStep) {
          return MaterialPageRoute(
            builder: (_) => OutdoorArScreen(
              transportType: args.transportType,
              destination: args.destination,
              destinationPosition: args.destinationPosition,
            ),
          );
        }
        if (args is Map<String, dynamic>) {
          final transportTypeArg = args['transportType'];
          final destinationPositionArg = args['destinationPosition'];

          return MaterialPageRoute(
            builder: (_) => OutdoorArScreen(
              transportType: transportTypeArg is TransportType
                  ? transportTypeArg
                  : TransportType.SUBWAY,
              destination: args['destination'] as String?,
              destinationPosition: destinationPositionArg is Position
                  ? destinationPositionArg
                  : null,
            ),
          );
        }

        final destination = args as String?;
        return MaterialPageRoute(
          builder: (_) => OutdoorArScreen(destination: destination ?? ""),
        );

      case Routes.destinationArrived:
        // arguments 지원:
        // - Map: {destination, destinationPosition(Position)}
        // - String: 목적지 이름(레거시)
        final args = settings.arguments;
        if (args is Map<String, dynamic>) {
          final destinationPositionArg = args['destinationPosition'];
          return MaterialPageRoute(
            builder: (_) => DestinationArrivedScreen(
              destination: args['destination'] as String? ?? "목적지",
              destinationPosition: destinationPositionArg is Position
                  ? destinationPositionArg
                  : null,
            ),
          );
        }

        final destination = args as String?;
        return MaterialPageRoute(
          builder: (_) =>
              DestinationArrivedScreen(destination: destination ?? "목적지"),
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
