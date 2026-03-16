import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../router.dart';
import '../screens/ar/models/route_step.dart';
import '../screens/ar/models/step_type.dart';
import '../screens/ar/models/transport_type.dart';

/// RouteStep 기반 화면 전환을 담당하는 매니저.
///
/// 요구사항
/// - `steps`/`currentIndex` 관리
/// - `nextStep`/`previousStep`/`goToStep`로만 화면 이동
/// - 뒤로가기 시 currentIndex-1 단계로 이동
/// - 각 RouteStep(type + stepType)에 따라 화면을 자동 선택
class RouteManager extends ChangeNotifier {
  RouteManager._();

  static final RouteManager instance = RouteManager._();

  /// RouteManager가 전역으로 화면을 제어할 수 있도록 앱 Navigator를 key로 보유합니다.
  ///
  /// - `MaterialApp.navigatorKey`에 연결되어야 합니다.
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  List<RouteStep> _steps = const [];
  int _currentIndex = 0;

  List<RouteStep> get steps => _steps;
  int get currentIndex => _currentIndex;
  bool get isActive => _steps.isNotEmpty;

  RouteStep? get currentStep =>
      _steps.isEmpty ? null : _steps[_currentIndex.clamp(0, _steps.length - 1)];

  bool get canGoPrevious => isActive && _currentIndex > 0;
  bool get canGoNext => isActive && _currentIndex < _steps.length - 1;

  /// 샘플 경로: 도보 → 지하철 → 버스 → 도보 → 도착
  ///
  /// 실제 서비스에서는 API/검색 결과를 기반으로 생성합니다.
  static List<RouteStep> buildSampleRoute() {
    const gangnamBusStop = LatLng(37.4979, 127.0276);
    const yeoksamExit = LatLng(37.5013, 127.0396);
    const gangnamExit = LatLng(37.4983, 127.0280);
    const finalDestination = LatLng(37.4987, 127.0285);

    return [
      // 도보(실외 AR): 지하철 입구까지 이동
      const RouteStep(
        type: TransportType.WALK,
        stepType: StepType.AR_OUTDOOR,
        title: "역삼역 2번 출구",
        position: yeoksamExit,
      ),

      // 지하철(실내 AR): 역 내부 안내
      const RouteStep(
        type: TransportType.SUBWAY,
        stepType: StepType.AR_INDOOR,
        title: "역삼역 (실내 AR)",
        position: yeoksamExit,
      ),

      // 지하철 탑승 확인
      const RouteStep(
        type: TransportType.SUBWAY,
        stepType: StepType.BOARDING,
        title: "2호선 열차",
        position: yeoksamExit,
      ),

      // 지하철 이동
      const RouteStep(
        type: TransportType.SUBWAY,
        stepType: StepType.RIDING,
        title: "역삼역 → 강남역 이동",
        position: yeoksamExit,
      ),

      // 지하철 하차
      const RouteStep(
        type: TransportType.SUBWAY,
        stepType: StepType.ALIGHT,
        title: "강남역",
        position: gangnamExit,
      ),

      // 버스 정류장(실외 AR) 안내
      const RouteStep(
        type: TransportType.BUS,
        stepType: StepType.AR_OUTDOOR,
        title: "강남역 버스정류장 1번",
        position: gangnamBusStop,
      ),

      // 버스 탑승 확인
      const RouteStep(
        type: TransportType.BUS,
        stepType: StepType.BOARDING,
        title: "241번 버스",
        position: gangnamBusStop,
      ),

      // 버스 이동
      const RouteStep(
        type: TransportType.BUS,
        stepType: StepType.RIDING,
        title: "버스 이동 중",
        position: gangnamBusStop,
      ),

      // 버스 하차
      const RouteStep(
        type: TransportType.BUS,
        stepType: StepType.ALIGHT,
        title: "목적지 전 정류장",
        position: gangnamExit,
      ),

      // 도보(실외 AR): 최종 목적지까지 이동
      const RouteStep(
        type: TransportType.WALK,
        stepType: StepType.AR_OUTDOOR,
        title: "최종 목적지",
        position: finalDestination,
      ),

      // 목적지 도착 화면
      const RouteStep(
        type: TransportType.WALK,
        stepType: StepType.DESTINATION,
        title: "최종 목적지",
        position: finalDestination,
      ),
    ];
  }

  /// 경로 시작: steps를 주입하고 지정된 index로 이동합니다.
  Future<void> startRoute(
    List<RouteStep> steps, {
    int startIndex = 0,
    bool replace = true,
  }) async {
    if (steps.isEmpty) return;
    _steps = List<RouteStep>.unmodifiable(steps);
    _currentIndex = startIndex.clamp(0, _steps.length - 1);
    notifyListeners();
    await _navigateToCurrentStep(replace: replace);
  }

  /// 다음 단계로 이동합니다.
  Future<void> nextStep() async {
    if (!isActive) return;
    if (!canGoNext) return;
    _currentIndex += 1;
    notifyListeners();
    await _navigateToCurrentStep(replace: true);
  }

  /// 이전 단계로 이동합니다(뒤로가기).
  Future<void> previousStep() async {
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    try {
      if (!isActive) {
        await nav.maybePop();
        return;
      }

      // 첫 단계에서 뒤로가기 시 `maybePop()`을 호출하면,
      // PopScope(canPop: false)와 충돌하여 뒤로가기가 무한히 막히는 케이스가 생길 수 있습니다.
      // (특히 AR 화면처럼 canPop을 false로 두는 화면에서 재현)
      //
      // 따라서 "이전 단계가 없음"은 경로를 비활성화하고 이전 화면으로 복귀합니다.
      if (!canGoPrevious) {
        _steps = const [];
        _currentIndex = 0;
        notifyListeners();

        // 첫 단계에서의 뒤로가기는 "경로 종료"와 동일하게 처리하되,
        // 사용자가 들어온 이전 화면으로 자연스럽게 복귀하는 것이 우선입니다.
        //
        // - `maybePop()`은 PopScope와 충돌 가능성이 있어 사용하지 않습니다.
        // - `pop()`이 실패하는 특수 케이스에서는 메인으로 복귀합니다.
        try {
          nav.pop();
        } catch (_) {
          nav.pushNamedAndRemoveUntil(Routes.mainHolder, (route) => false);
        }
        return;
      }

      _currentIndex -= 1;
      notifyListeners();
      await _navigateToCurrentStep(replace: true);
    } catch (e) {
      // 뒤로가기 경로는 앱 사용성에 치명적이므로 예외를 전파하지 않습니다.
      debugPrint("❌ RouteManager.previousStep failed: $e");
    }
  }

  /// 특정 index 단계로 이동합니다.
  Future<void> goToStep(int index) async {
    if (!isActive) return;
    final nextIndex = index.clamp(0, _steps.length - 1);
    if (nextIndex == _currentIndex) return;
    _currentIndex = nextIndex;
    notifyListeners();
    await _navigateToCurrentStep(replace: true);
  }

  /// 경로 종료: steps를 정리하고 메인으로 복귀합니다.
  Future<void> endRoute() async {
    _steps = const [];
    _currentIndex = 0;
    notifyListeners();
    navigatorKey.currentState?.pushNamedAndRemoveUntil(
      Routes.mainHolder,
      (route) => false,
    );
  }

  /// 다시 검색: 경로를 종료하고 검색 화면으로 복귀합니다.
  Future<void> searchAgain() async {
    _steps = const [];
    _currentIndex = 0;
    notifyListeners();
    navigatorKey.currentState?.pushNamedAndRemoveUntil(
      Routes.routeSelection,
      (route) => false,
    );
  }

  Future<void> _navigateToCurrentStep({required bool replace}) async {
    final nav = navigatorKey.currentState;
    final step = currentStep;
    if (nav == null || step == null) return;

    final (routeName, arguments) = _routeForStep(step);
    if (replace) {
      nav.pushReplacementNamed(routeName, arguments: arguments);
    } else {
      nav.pushNamed(routeName, arguments: arguments);
    }
  }

  (String, Object?) _routeForStep(RouteStep step) {
    switch (step.stepType) {
      case StepType.AR_OUTDOOR:
        return (
          Routes.outdoorAr,
          {
            'transportType': step.type,
            'destination': step.title,
            'destinationPosition': _toPosition(step.position),
          },
        );

      case StepType.AR_INDOOR:
        // 실내 AR은 지하철만 지원.
        return (Routes.indoorAr, {'entranceName': step.title, 'mode': null});

      case StepType.BOARDING:
        return (
          Routes.boardingConfirm,
          {'transportType': step.type, 'title': step.title},
        );

      case StepType.RIDING:
        return (
          Routes.riding,
          {'transportType': step.type, 'title': step.title},
        );

      case StepType.ALIGHT:
        return (
          Routes.alighting,
          {'transportType': step.type, 'destination': step.title},
        );

      case StepType.DESTINATION:
        return (
          Routes.destinationArrived,
          {
            'destination': step.title,
            'destinationPosition': _toPosition(step.position),
          },
        );
    }
  }

  static Position _toPosition(LatLng latLng) => Position(
    latitude: latLng.latitude,
    longitude: latLng.longitude,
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
