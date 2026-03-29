import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../router.dart';
import '../screens/ar/models/route_step.dart';
import '../screens/ar/models/step_type.dart';
import '../screens/search/models/route_api_models.dart';
import '../screens/ar/services/ar_camera_manager.dart';
import '../background_navigation_service.dart';

/// [통합본] RouteStep 기반 화면 전환 + 실시간 여정 상태 관리 매니저
class RouteManager extends ChangeNotifier {
  RouteManager._();
  static final RouteManager instance = RouteManager._();

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  List<RouteStep> _steps = const [];
  int _currentIndex = 0;
  Position? _lastPosition; // 마지막으로 알려진 유저 위치
  // RouteDetailScreen에서 받아온 상세 경로(segments)를 저장하여 AR과 공유합니다.
  List<RouteSegmentDetail> _segments = []; 
  
  // 현재 탑승 중인 이동수단의 고유 ID (버스 vehId 등)
  String? _matchedVehId;
  String? _matchedPlateNo;
  
  bool _isNavigating = false;

  /// 하차 진동이 RidingScreen에서 이미 발생했는지 여부.
  /// AlightingNotificationScreen에서 중복 진동을 방지하기 위한 플래그.
  bool _arrivalVibrationFired = false;
  bool get arrivalVibrationFired => _arrivalVibrationFired;
  void markArrivalVibrationFired() { _arrivalVibrationFired = true; }
  void clearArrivalVibrationFired() { _arrivalVibrationFired = false; }

  List<RouteStep> get steps => _steps;
  int get currentIndex => _currentIndex;
  List<RouteSegmentDetail> get segments => _segments;
  Position? get lastPosition => _lastPosition;
  bool get isActive => _steps.isNotEmpty;
  bool get isNavigating => _isNavigating;

  void updateLastPosition(Position pos) {
    _lastPosition = pos;
  }

  String? get matchedVehId => _matchedVehId;
  String? get matchedPlateNo => _matchedPlateNo;

  void setMatchedVehicle({String? vehId, String? plateNo}) {
    _matchedVehId = vehId;
    _matchedPlateNo = plateNo;
    debugPrint('🏁 [RouteManager] Vehicle Matched -> ID: $vehId, Plate: $plateNo');
    notifyListeners();
  }
  
  /// 전체 경로 총 거리 (m) - 중복 세그먼트 제외
  int get totalDistance {
    final seen = <RouteSegmentDetail>{};
    int sum = 0;
    for (final step in _steps) {
      final seg = step.segment;
      if (seg != null && seen.add(seg)) {
        sum += seg.distance;
      }
    }
    return sum;
  }

  /// 현재 단계부터 끝까지 남은 총 거리 (m) - 중복 세그먼트 제외
  int get remainingTotalDistance {
    if (_steps.isEmpty || _currentIndex >= _steps.length) return 0;
    
    final seen = <RouteSegmentDetail>{};
    int sum = 0;
    for (var i = _currentIndex; i < _steps.length; i++) {
      final seg = _steps[i].segment;
      if (seg != null && seen.add(seg)) {
        sum += seg.distance;
      }
    }
    return sum;
  }
  
  bool _isRecalculating = false;
  bool get isRecalculating => _isRecalculating;

  /// 현재 수행 중인 상세 경로 데이터 (AR 화면에서 텍스트/경로를 그릴 때 참조)
  RouteSegmentDetail? get currentSegment {
    final step = currentStep;
    if (step != null && step.segment != null) {
      return step.segment;
    }
    return _segments.isNotEmpty ? _segments[0] : null;
  }

  RouteStep? get currentStep {
    if (_steps.isEmpty) return null;
    return _steps[_currentIndex];
  }

  /// 1. 여정 시작 시 호출 (RouteDetailScreen 등에서 호출)
  void startJourney(List<RouteStep> steps, List<RouteSegmentDetail> segments, {bool replace = false}) {
    _steps = steps;
    _segments = segments;
    _currentIndex = 0;
    notifyListeners();
    BackgroundNavigationService.start();
    _updateBackgroundServiceStatus();
    _navigate(replace: replace);
  }

  /// 기존 코드 호환성용 메서드
  void startRoute(List<RouteStep> steps, {bool replace = false}) {
    _steps = steps;
    _segments = [];
    _currentIndex = 0;
    notifyListeners();
    BackgroundNavigationService.start();
    _updateBackgroundServiceStatus();
    _navigate(replace: replace);
  }

  void _updateBackgroundServiceStatus() {
    if (_steps.isEmpty) return;
    final step = _steps[_currentIndex];
    BackgroundNavigationService.updateStatus(
      '도보/탑승 안내',
      '현재 단계: ${step.title}',
    );
  }

  void endRoute() {
    _steps = [];
    _segments = [];
    _currentIndex = 0;
    ArCameraManager.instance.forceDispose();
    BackgroundNavigationService.stop();
    notifyListeners();
  }

  void searchAgain() {
    endRoute(); // endRoute 내에서 이미 forceDispose 호출
    navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  static List<RouteStep> buildSampleRoute() => [];

  /// 2. 다음 단계로 이동 (체크 버튼 클릭 시 호출)
  Future<void> nextStep({String? overrideNextTitle}) async {
    if (_isNavigating) {
      debugPrint('⚠️ [RouteManager] nextStep ignores (already navigating)');
      return;
    }

    try {
      if (_currentIndex < _steps.length - 1) {
        if (overrideNextTitle != null) {
          _steps = List.from(_steps);
          final old = _steps[_currentIndex + 1];
          _steps[_currentIndex + 1] = RouteStep(
            type: old.type,
            stepType: old.stepType,
            title: overrideNextTitle,
            position: old.position,
            segment: old.segment,
            segmentIndex: old.segmentIndex,
          );
        }

        final currentStep = _steps[_currentIndex];
        final nextStep = _steps[_currentIndex + 1];
        
        final isNowAr = currentStep.stepType == StepType.arIndoor || currentStep.stepType == StepType.arOutdoor;
        final isNextAr = nextStep.stepType == StepType.arIndoor || nextStep.stepType == StepType.arOutdoor;
        
        if (isNowAr && !isNextAr) {
          debugPrint('🧹 [RouteManager] AR -> Non-AR transition. Awaiting camera disposal...');
          _isNavigating = true;
          notifyListeners();

          // 카메라 정리가 완료될 때까지 대기하여 다음 화면과의 자원 충돌 방지
          await ArCameraManager.instance.forceDispose();
        } else {
          _isNavigating = true;
          notifyListeners();
        }

        final previousIndex = _currentIndex;
        _currentIndex++;
        debugPrint('🚀 [RouteManager] Advancing to step $_currentIndex: ${_steps[_currentIndex].title}');
        _updateBackgroundServiceStatus();
        try {
          _navigate(replace: true);
        } catch (navError) {
          // 네비게이션 실패 시 인덱스를 원복하여 상태 불일치 방지
          debugPrint('❌ [RouteManager] _navigate failed, reverting index: $navError');
          _currentIndex = previousIndex;
        }
      } else {
        debugPrint('🏁 [RouteManager] Reached the end of steps.');
      }
    } catch (e, stack) {
      debugPrint('❌ [RouteManager] Error in nextStep: $e\n$stack');
    } finally {
      _isNavigating = false;
      notifyListeners();
    }
  }

  /// 3. 이전 단계로 이동 (뒤로가기 대응)
  Future<void> previousStep() async {
    if (_isNavigating) return;
    if (_currentIndex > 0) {
      _isNavigating = true;
      notifyListeners();
      try {
        _currentIndex--;
        debugPrint('🔙 [RouteManager] Back to step $_currentIndex: ${_steps[_currentIndex].title}');
        _navigate(replace: true);
      } catch (e) {
        debugPrint('❌ [RouteManager] previousStep navigation failed: $e');
        _currentIndex++; // 실패 시 원복
      } finally {
        _isNavigating = false;
        notifyListeners();
      }
    } else {
      // 첫 단계에서 뒤로가기 시 경로 안내 종료 및 이전 화면으로 복귀
      debugPrint('🚪 [RouteManager] First step reached. Ending route.');
      endRoute();
      navigatorKey.currentState?.pop();
    }
  }

  
  /// 4. 경로 재탐색 (경로 이탈 또는 잡못 탑승 시)
  /// 현재 진행 중인 여정을 종료하고 route_selection_screen으로 이동합니다.
  Future<void> recalculateRoute() async {
    if (_isRecalculating) return;

    _isRecalculating = true;
    notifyListeners();

    // 여정 상태 완전 초기화
    _steps = [];
    _segments = [];
    _currentIndex = 0;
    _isRecalculating = false;
    ArCameraManager.instance.forceDispose();
    BackgroundNavigationService.stop();
    notifyListeners();

    // route_selection_screen으로 이동 (모든 이전 화면 스택 제거)
    navigatorKey.currentState?.pushNamedAndRemoveUntil(
      Routes.routeSelection,
      (route) => route.settings.name == Routes.mainHolder,
    );
  }

  // --- 내부 화면 전환 로직 (기존 유지) ---
  void _navigate({bool replace = false}) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    final step = _steps[_currentIndex];
    final (routeName, arguments) = _routeForStep(step);

    if (replace) {
      nav.pushReplacementNamed(routeName, arguments: arguments);
    } else {
      nav.pushNamed(routeName, arguments: arguments);
    }
  }

  (String, Object?) _routeForStep(RouteStep step) {
    switch (step.stepType) {
      case StepType.arOutdoor:
        return (Routes.loadingOutdoor, step);

      case StepType.arIndoor:
        return (
          Routes.loadingIndoor,
          {'entranceName': step.title, 'mode': null, 'routeStep': step},
        );

      case StepType.boarding:
        return (
          Routes.boardingConfirm,
          {'transportType': step.type, 'title': step.title, 'routeStep': step},
        );

      case StepType.riding:
        // 여기서 실시간 데이터 기반 텍스트 변경 로직이 작동하는 RidingScreen으로 연결됨
        return (
          Routes.riding,
          {'transportType': step.type, 'title': step.title, 'routeStep': step},
        );

      case StepType.alight:
        return (
          Routes.alighting,
          {
            'transportType': step.type,
            'destination': step.title,
            'routeStep': step,
          },
        );

      case StepType.destination:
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
    accuracy: 0.0, altitude: 0.0, heading: 0.0, speed: 0.0, speedAccuracy: 0.0,
    altitudeAccuracy: 0.0, headingAccuracy: 0.0,
  );
}