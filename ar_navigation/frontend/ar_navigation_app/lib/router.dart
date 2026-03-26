import 'package:ar_navigation_app/screens/search/route_detail_screen.dart';
import 'package:ar_navigation_app/screens/search/models/route_api_models.dart';
import 'package:ar_navigation_app/screens/search/route_selection_screen.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'permission_screen.dart';
import 'main_holder.dart';
import 'screens/transition/loading_screen.dart';
import 'screens/transition/destination_arrived_screen.dart';
import 'screens/ar/indoor_ar_screen.dart';
import 'screens/ar/ar_flow_test_screen.dart';
import 'screens/ar/models/route_step.dart';
import 'screens/ar/models/transport_type.dart';
import 'screens/ar/outdoor_ar_screen.dart';
import 'screens/transport/boarding_confirm_screen.dart';
import 'screens/transport/riding_screen.dart';
import 'screens/transport/alighting_notification_screen.dart';
import 'screens/transport/subway_status_screen.dart';
import 'screens/transport/subway_exit_confirm_screen.dart';
import 'screens/ar/indoor_ar_demo_screen.dart';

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
  static const String boardingConfirm = '/boarding_confirm';
  static const String riding = '/riding';
  static const String alighting = '/alighting';
  static const String subwayStatus = '/subway_status';
  static const String subwayExitConfirm = '/subway_exit_confirm';
  static const String routeSelection = '/route_selection';
  static const String routeDetail = '/route_detail';
  static const String indoorArDemo = '/indoor_ar_demo';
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
        final args = settings.arguments;
        return MaterialPageRoute(
          builder: (_) => ModeLoadingScreen(
            message: (args is Map) ? (args['message'] as String? ?? "실내 모드로 전환 중...") : "실내 모드로 전환 중...",
            nextRoute: Routes.indoorAr,
            nextRouteArguments: args,
          ),
        );

      case Routes.loadingOutdoor:
        final args = settings.arguments;
        return MaterialPageRoute(
          builder: (_) => ModeLoadingScreen(
            message: "실외 모드로 전환 중...",
            nextRoute: Routes.outdoorAr,
            nextRouteArguments: args, // Pass RouteStep to OutdoorArScreen
            showGpsRecovery: true,
          ),
        );

      case Routes.indoorAr:
        final args = settings.arguments as Map<String, dynamic>?;
        return MaterialPageRoute(
          builder: (_) => IndoorArScreen(
            entranceName: args?['entranceName'],
            mode: args?['mode'], // 모드 전달
            routeStep: args?['routeStep'] as RouteStep?,
          ),
        );

      case Routes.outdoorAr:
        // arguments 지원(호환/테스트 목적):
        // 1) RouteStep: transportType + 목적지 + 좌표(권장)
        // 2) Map: {transportType, destination, destinationPosition}
        // 3) String: 목적지 이름(레거시)
        final args = settings.arguments;
        if (args is RouteStep) {
          final destinationPosition = Position(
            latitude: args.position.latitude,
            longitude: args.position.longitude,
            timestamp: DateTime.now(),
            accuracy: 0,
            altitude: 0,
            altitudeAccuracy: 0,
            heading: 0,
            headingAccuracy: 0,
            speed: 0,
            speedAccuracy: 0,
          );
          return MaterialPageRoute(
            builder: (_) => OutdoorArScreen(
              transportType: args.type,
              destination: args.title,
              destinationPosition: destinationPosition,
              routeStep: args,
            ),
          );
        }
        if (args is Map<String, dynamic>) {
          final transportTypeArg = args['transportType'];
          final destinationPositionArg = args['destinationPosition'];

          Position? destinationPosition;
          if (destinationPositionArg is Position) {
            destinationPosition = destinationPositionArg;
          } else if (destinationPositionArg is LatLng) {
            destinationPosition = Position(
              latitude: destinationPositionArg.latitude,
              longitude: destinationPositionArg.longitude,
              timestamp: DateTime.now(),
              accuracy: 0,
              altitude: 0,
              altitudeAccuracy: 0,
              heading: 0,
              headingAccuracy: 0,
              speed: 0,
              speedAccuracy: 0,
            );
          }

          return MaterialPageRoute(
            builder: (_) => OutdoorArScreen(
              transportType: transportTypeArg is TransportType
                  ? transportTypeArg
                  : TransportType.subway,
              destination: args['destination'] as String?,
              destinationPosition: destinationPosition,
              routeStep: args['routeStep'] as RouteStep?,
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
          Position? destinationPosition;
          if (destinationPositionArg is Position) {
            destinationPosition = destinationPositionArg;
          } else if (destinationPositionArg is LatLng) {
            destinationPosition = Position(
              latitude: destinationPositionArg.latitude,
              longitude: destinationPositionArg.longitude,
              timestamp: DateTime.now(),
              accuracy: 0,
              altitude: 0,
              altitudeAccuracy: 0,
              heading: 0,
              headingAccuracy: 0,
              speed: 0,
              speedAccuracy: 0,
            );
          }
          return MaterialPageRoute(
            builder: (_) => DestinationArrivedScreen(
              destination: args['destination'] as String? ?? "목적지",
              destinationPosition: destinationPosition,
            ),
          );
        }

        final destination = args as String?;
        return MaterialPageRoute(
          builder: (_) =>
              DestinationArrivedScreen(destination: destination ?? "목적지"),
        );

      case Routes.boardingConfirm:
        final args = settings.arguments;
        if (args is Map<String, dynamic>) {
          final transportTypeArg = args['transportType'];
          return MaterialPageRoute(
            builder: (_) => BoardingConfirmScreen(
              transportType: transportTypeArg is TransportType
                  ? transportTypeArg
                  : TransportType.subway,
              title: args['title'] as String? ?? '',
              routeStep: args['routeStep'] as RouteStep?,
            ),
          );
        }
        return MaterialPageRoute(builder: (_) => const BoardingConfirmScreen());

      case Routes.riding:
        final args = settings.arguments;
        if (args is Map<String, dynamic>) {
          final transportTypeArg = args['transportType'];
          return MaterialPageRoute(
            builder: (_) => RidingScreen(
              transportType: transportTypeArg is TransportType
                  ? transportTypeArg
                  : TransportType.subway,
              title: args['title'] as String? ?? '',
              routeStep: args['routeStep'] as RouteStep?,
            ),
          );
        }
        return MaterialPageRoute(builder: (_) => const RidingScreen());

      case Routes.alighting:
        final args = settings.arguments;
        if (args is Map<String, dynamic>) {
          final transportTypeArg = args['transportType'];
          return MaterialPageRoute(
            builder: (_) => AlightingNotificationScreen(
              transportType: transportTypeArg is TransportType
                  ? transportTypeArg
                  : TransportType.subway,
              destination: args['destination'] as String? ?? '목적지',
              routeStep: args['routeStep'] as RouteStep?,
            ),
          );
        }
        return MaterialPageRoute(
          builder: (_) => const AlightingNotificationScreen(),
        );

      case Routes.subwayStatus:
        // 지하철 이동 상태 화면 라우팅
        return MaterialPageRoute(builder: (_) => const SubwayStatusScreen());

      case Routes.subwayExitConfirm:
        // 지하철 출구 도착 확인 화면
        final args = settings.arguments;
        if (args is Map<String, dynamic>) {
          return MaterialPageRoute(
            builder: (_) => SubwayExitConfirmScreen(
              exitName: args['exitName'] as String? ?? '출구',
              stationName: args['stationName'] as String? ?? '역',
              routeStep: args['routeStep'] as RouteStep?,
            ),
          );
        }
        return MaterialPageRoute(
          builder: (_) => const SubwayExitConfirmScreen(
            exitName: '출구',
            stationName: '역',
          ),
        );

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

      case Routes.indoorArDemo:
        return MaterialPageRoute(builder: (_) => const IndoorArDemoScreen());

      default:
        return MaterialPageRoute(
          builder: (_) => Scaffold(
            body: Center(child: Text('Unknown route: ${settings.name}')),
          ),
        );
    }
  }
}
