import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:camera/camera.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../../css_style.dart';
import '../../services/overlay_navigation_service.dart';
import '../../route_flow/route_manager.dart';
import '../../utils/auto_scroll_text.dart';
import '../../router.dart';
import '../search/models/route_api_models.dart';
import '../search/models/route_ui_models.dart';
import 'package:vibration/vibration.dart';
import '../search/services/route_api_service.dart';
import '../search/services/route_mapping_loader.dart';
import '../search/services/route_mapping_adapter.dart';
import 'models/route_step.dart';
import 'models/step_type.dart';
import 'models/transport_type.dart';
import 'services/gps_correction_filter.dart';
import '../search/services/route_realtime_loader.dart';
import '../search/utils/route_colors.dart';
import '../home/map/kakao_map_html.dart';
import 'widgets/ar_marker_widget.dart';
import 'services/ar_camera_manager.dart';

/// 실외 AR 네비게이션 화면(BUS/SUBWAY/WALK 공통).
class OutdoorArScreen extends StatefulWidget {
  final String? destination; // 목적지 이름
  final Position? destinationPosition; // 목적지 위경도 좌표
  final bool isActive; // 활성화 여부
  final TransportType transportType;
  final RouteStep? routeStep;

  const OutdoorArScreen({
    super.key,
    this.destination,
    this.destinationPosition,
    this.isActive = true,
    this.transportType = TransportType.subway,
    this.routeStep,
  });

  @override
  State<OutdoorArScreen> createState() => _OutdoorArScreenState();
}

class _OutdoorArScreenState extends State<OutdoorArScreen>
    with WidgetsBindingObserver {
  double remainingDistance = double.nan; // 초기값 nan으로 설정하여 로딩 상태 구분
  late TransportType _transportType;
  String _targetEntrance = ""; // 안내 대상(정류장/출구/목적지) 텍스트
  double? _destinationLatitude;
  double? _destinationLongitude;
  final GpsCorrectionFilter _gpsCorrectionFilter = GpsCorrectionFilter();
  RouteStep? _routeStep;
  late final RouteMappingLoader _routeMappingLoader;
  final RouteRealtimeLoader _realtimeLoader = RouteRealtimeLoader();
  RealtimePanelData? _realtimePanel;
  Timer? _realtimeTimer;
  bool _isRealtimeLoading = false;
  List<Map<String, double>> _segmentPathPoints = const [];
  StreamSubscription<Position>? _positionSubscription;

  double? _filteredHeadingSin;
  double? _filteredHeadingCos;
  static const double _headingLowPassAlpha = 0.35;
  static const double _snapDistanceMeters = 20.0; // 오차 최소화를 위해 30->20 변경
  Position? _currentPosition; // 실시간 현재 위치
  Position? _arAnchorPosition;
  Offset? _arTargetOffsetMeters;
  double? _arTargetDistanceMeters;
  static const double _arReanchorDistanceMeters = 1.5; // 좀 더 자주 밀착
  static const double _arVisualRangeMeters = 60.0; // 투영 반경 조정

  CameraController? _cameraController;
  bool _cameraInitialized = false;
  bool _cameraPermissionDenied = false;
  bool _isInitializing = false;
  bool _isSettingCamera = false;

  bool _notifiedApproaching = false;
  bool _notifiedArrived = false;
  bool _isFetchingRoute = false;
  bool _hasFetchedRoute = false;
  // 지하철 출구 확인 화면 표시 여부 (중복 방지)
  bool _exitConfirmShown = false;

  // ── 적응형 도착 판정 (GPS 정확도 + 체류 시간 기반) ──
  static const double _arrivalBaseRadius = 10.0;      // 기본 도착 반경(m) 15->10
  static const double _arrivalMaxRadius = 20.0;       // 최대 도착 반경(m) 30->20
  static const double _arrivalAccuracyFactor = 0.5;   // accuracy 반영 계수
  static const Duration _arrivalDwellTime =
      Duration(seconds: 5);                            // 체류 확정 시간 3->5초로 변경
  DateTime? _arrivalZoneEnteredAt;                     // 도착 반경 진입 시각
  // 오버레이 권한 안내 다이얼로그 표시 여부 (중복 방지)
  bool _overlayPermissionAsked = false;
  final RouteApiService _routeApiService = RouteApiService();

  // 미니맵 관련 상태
  WebViewController? _webViewController;
  late final String _kakaoApiKey;
  bool _isMapReady = false;

  // 나침반 관련 상태
  StreamSubscription<CompassEvent>? _compassSubscription;
  double? _headingDegrees;
  double? _lastHeadingSent;

  @override
  void initState() {
    super.initState();
    _routeMappingLoader = RouteMappingLoader(api: _routeApiService);
    WidgetsBinding.instance.addObserver(this);

    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    _routeStep = widget.routeStep;
    if (_routeStep?.segment != null && 
        (_routeStep!.type == TransportType.bus || _routeStep!.type == TransportType.subway)) {
      _loadRealtimePanel();
      _startRealtimePolling();
    }
    _transportType = _routeStep?.type ?? widget.transportType;
    _applyInitialTarget();

    _initWebViewController();
    _startLocationTracking();
    _startCompassTracking();
    if (widget.isActive) _prepareCamera();

    // 초기 상세 경로 패치 (실시간 상세보기에서 가져온 경로와 일치시킴)
    final currentSeg = RouteManager.instance.currentSegment;
    if (currentSeg != null &&
        currentSeg.startY != null &&
        currentSeg.startX != null) {
      if (!_hasFetchedRoute && !_isFetchingRoute) {
        _isFetchingRoute = true;
        _fetchAndSetRoute(
          Position(
            latitude: currentSeg.startY!,
            longitude: currentSeg.startX!,
            timestamp: DateTime.now(),
            accuracy: 0.0,
            altitude: 0.0,
            heading: 0.0,
            speed: 0.0,
            speedAccuracy: 0.0,
            altitudeAccuracy: 0.0,
            headingAccuracy: 0.0,
          ),
        );
      }
    }

    // [개선] RouteManager에 저장된 마지막 위치가 있다면 즉시 초기 거리 계산
    final lastPos = RouteManager.instance.lastPosition;
    if (lastPos != null && _destinationLatitude != null && _destinationLongitude != null) {
      remainingDistance = Geolocator.distanceBetween(
        lastPos.latitude,
        lastPos.longitude,
        _destinationLatitude!,
        _destinationLongitude!,
      );
    }
  }

  @override
  void didUpdateWidget(covariant OutdoorArScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // [Fix] 안내 단계가 변경되었을 경우 내부 상태 동기화 (에러 방지 및 즉각 대응)
    if (widget.routeStep != oldWidget.routeStep || widget.isActive != oldWidget.isActive) {
      debugPrint('[OutdoorAr] didUpdateWidget - Target: ${widget.routeStep?.title}');
      if (mounted) {
        setState(() {
          _routeStep = widget.routeStep;
          _transportType = _routeStep?.type ?? widget.transportType;
          _applyInitialTarget();
          _exitConfirmShown = false;
          _notifiedApproaching = false;
          _notifiedArrived = false;
          _arrivalZoneEnteredAt = null;
        });
      }
      if (widget.isActive && !_cameraInitialized) {
        _prepareCamera();
      }
    }
  }

  @override
  void dispose() {
    _overlayDataTimer?.cancel();
    _overlayDataTimer = null;
    OverlayNavigationService.close(); // 화면 해제 시 오버레이도 닫기
    _webViewController = null;
    _realtimeTimer?.cancel();
    _stopCamera(immediate: true); // 화면 해제 시 자원 즉시 반납 (크래시 방지)
    WidgetsBinding.instance.removeObserver(this);
    _compassSubscription?.cancel();
    _positionSubscription?.cancel();
    super.dispose();
  }

  void _initWebViewController() {
    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..addJavaScriptChannel(
        'MapReady',
        onMessageReceived: (JavaScriptMessage message) {
          if (!mounted) return;
          setState(() => _isMapReady = true);
          _drawInitialRouteOnMap();
        },
      )
      ..loadHtmlString(
        buildKakaoMapHtml(
          kakaoApiKey: _kakaoApiKey,
          lat: _currentPosition?.latitude ?? 37.5665,
          lng: _currentPosition?.longitude ?? 126.9780,
        ),
      );
  }

  void _drawInitialRouteOnMap() {
    if (!_isMapReady || _webViewController == null) return;
    if (_segmentPathPoints.isNotEmpty) {
      final jsonPoints = jsonEncode(_segmentPathPoints);
      _webViewController!.runJavaScript('__drawRoute($jsonPoints)');
    } else if (_destinationLatitude != null && _destinationLongitude != null) {
      _webViewController!.runJavaScript(
        '__showDestination($_destinationLatitude, $_destinationLongitude)',
      );
    }
  }

  double _normalizeHeading(double value) {
    final normalized = value % 360;
    return normalized < 0 ? normalized + 360 : normalized;
  }

  double _applyHeadingLowPass(double rawHeading) {
    final headingRad = rawHeading * math.pi / 180;
    final rawSin = math.sin(headingRad);
    final rawCos = math.cos(headingRad);

    if (_filteredHeadingSin == null || _filteredHeadingCos == null) {
      _filteredHeadingSin = rawSin;
      _filteredHeadingCos = rawCos;
    } else {
      _filteredHeadingSin =
          (_headingLowPassAlpha * rawSin) +
          ((1 - _headingLowPassAlpha) * _filteredHeadingSin!);
      _filteredHeadingCos =
          (_headingLowPassAlpha * rawCos) +
          ((1 - _headingLowPassAlpha) * _filteredHeadingCos!);
    }

    final filteredRad = math.atan2(_filteredHeadingSin!, _filteredHeadingCos!);
    return _normalizeHeading(filteredRad * 180 / math.pi);
  }

  void _startCompassTracking() {
    final stream = FlutterCompass.events;
    if (stream == null) return;

    _compassSubscription = stream.listen((event) {
      final heading = event.heading;
      if (heading == null || !mounted) return;

      final normalized = _normalizeHeading(heading);
      final filtered = _applyHeadingLowPass(normalized);

      if (_isMapReady) {
        _webViewController?.runJavaScript('__setHeading($filtered)');
      }

      if (_lastHeadingSent != null) {
        final diff = (filtered - _lastHeadingSent!).abs();
        final wrappedDiff = diff > 180 ? 360 - diff : diff;
        if (wrappedDiff < 1.5) return;
      }

      final current = _currentPosition;
      final arState = current != null
          ? _computeArState(current, headingDegrees: filtered)
          : (anchor: null, anchorUpdated: false, offset: null, distance: null);

      setState(() {
        _headingDegrees = filtered;
        if (arState.anchor != null) {
          _arAnchorPosition = arState.anchor;
          // anchorUpdated 시점에 수행할 작업이 현재는 없으므로 할당 제거
        }
        if (arState.offset != null) {
          _arTargetOffsetMeters = arState.offset;
          _arTargetDistanceMeters = arState.distance;
        }
      });
    });
  }

  // 기기 화면 밀도 (오버레이 크기 계산용)
  double _devicePixelRatio = 0;
  // 백그라운드 오버레이 데이터 주기 전송 타이머
  Timer? _overlayDataTimer;
  // 앱이 백그라운드(paused) 상태인지 추적
  bool _isInBackground = false;
  // inactive에서 시작한 오버레이 표시 Future (paused에서 대기용)
  Future<void>? _overlayShowFuture;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isInBackground = false;
      _overlayShowFuture = null;
      // 포그라운드 복귀: 오버레이 닫고 주기 전송 중단
      _overlayDataTimer?.cancel();
      _overlayDataTimer = null;
      OverlayNavigationService.close();
      if (widget.isActive) {
        _prepareCamera();
      }
      // 오버레이 권한 미허용 시 안내 다이얼로그 표시
      if (_pendingOverlayPrompt && mounted) {
        _pendingOverlayPrompt = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showOverlayPermissionGuide();
        });
      }
    } else if (state == AppLifecycleState.inactive) {
      // inactive = 아직 포그라운드 상태 (홈버튼 누르는 중)
      // Android 12+에서는 포그라운드에서만 포그라운드 서비스를 시작할 수 있으므로
      // 이 시점에 오버레이 서비스를 시작해야 합니다.
      if (mounted) {
        _devicePixelRatio = MediaQuery.of(context).devicePixelRatio;
      }
      _stopCamera();
      _overlayShowFuture = _showNavigationOverlay();
    } else if (state == AppLifecycleState.paused) {
      _isInBackground = true;
      // 오버레이가 준비될 때까지 대기 후 데이터 전송 + 주기적 전송 시작
      (_overlayShowFuture ?? Future<void>.value()).then((_) {
        if (!_isInBackground) return;
        _sendOverlayData();
        _startOverlayDataTimer();
      });
    }
  }

  /// 백그라운드 진입 시 플로팅 2D 네비게이션 오버레이를 표시하고 초기 데이터를 전송
  Future<void> _showNavigationOverlay() async {
    final granted = await OverlayNavigationService.isPermissionGranted();
    if (!granted) {
      // 권한이 없으면 포그라운드 복귀 시 안내 다이얼로그 표시 예약
      if (!_overlayPermissionAsked) {
        _overlayPermissionAsked = true;
        _pendingOverlayPrompt = true;
      }
      return;
    }
    await OverlayNavigationService.show(devicePixelRatio: _devicePixelRatio);
    // 딜레이 후 데이터 전송 (오버레이 렌더링 완료 대기)
    await Future<void>.delayed(const Duration(milliseconds: 800));
    _sendOverlayData();
  }

  /// 백그라운드에서 주기적으로 오버레이에 네비게이션 데이터를 전송
  void _startOverlayDataTimer() {
    _overlayDataTimer?.cancel();
    _overlayDataTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_isInBackground) {
        _overlayDataTimer?.cancel();
        _overlayDataTimer = null;
        return;
      }
      _sendOverlayData();
    });
  }

  bool _pendingOverlayPrompt = false;

  /// 오버레이 권한이 없을 때 허용 안내 다이얼로그
  void _showOverlayPermissionGuide() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.picture_in_picture_alt,
                color: Color(0xFF0351C1), size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text("다른 앱 위에 표시",
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        content: const Text(
          "홈 화면이나 다른 앱 사용 중에도\n"
          "미니 네비게이션을 표시하려면\n"
          "'다른 앱 위에 표시' 권한이 필요합니다.\n\n"
          "허용하시겠습니까?",
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("나중에"),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              OverlayNavigationService.requestPermission();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0351C1),
              foregroundColor: Colors.white,
            ),
            child: const Text("설정으로 이동"),
          ),
        ],
      ),
    );
  }

  /// 현재 네비게이션 상태를 오버레이에 전송
  void _sendOverlayData() async {
    // static 플래그가 false여도 백그라운드이면 실제 활성 상태를 비동기 확인
    if (!OverlayNavigationService.isShowing) {
      if (!_isInBackground) return;
      final active = await OverlayNavigationService.isActive();
      if (!active) return;
    }
    final rm = RouteManager.instance;

    OverlayNavigationService.sendNavigationData(
      currentLat: _currentPosition?.latitude ?? 0,
      currentLng: _currentPosition?.longitude ?? 0,
      destLat: _destinationLatitude ?? 0,
      destLng: _destinationLongitude ?? 0,
      heading: _headingDegrees ?? 0,
      remainingDistance: remainingDistance.isFinite ? remainingDistance : 0,
      targetName: _targetEntrance,
      modeLabel: _transportModeLabel,
      totalRemaining: rm.isActive ? '${rm.remainingTotalDistance}m' : '',
      routePoints: _segmentPathPoints.isNotEmpty ? _segmentPathPoints : null,
    );
  }

  Future<void> _prepareCamera() async {
    if (_isInitializing || _cameraInitialized) return;

    final status = await Permission.camera.status;
    if (!status.isGranted) {
      final requestStatus = await Permission.camera.request();
      if (!requestStatus.isGranted) {
        if (mounted) setState(() => _cameraPermissionDenied = true);
        return;
      }
    }

    try {
      _isInitializing = true;
      if (!mounted) return;

      final controller = await ArCameraManager.instance.getController(this);
      if (controller == null) {
        if (mounted) setState(() => _cameraPermissionDenied = true);
        return;
      }

      if (!mounted) return;

      _cameraController = controller;
      setState(() {
        _cameraInitialized = true;
        _cameraPermissionDenied = false;
      });

      _optimizeCameraSettings(force: true);
    } catch (e) {
      debugPrint("❌ Camera Manager Error: $e");
      if (mounted) setState(() => _cameraPermissionDenied = true);
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _optimizeCameraSettings({bool force = false}) async {
    if (_cameraController == null ||
        !_cameraController!.value.isInitialized ||
        _isSettingCamera) {
      return;
    }

    _isSettingCamera = true;
    try {
      if (force || _cameraController!.value.exposureMode != ExposureMode.auto) {
        try {
          await _cameraController!.setExposureMode(ExposureMode.auto);
        } catch (_) {
          await _cameraController!
              .setExposureMode(ExposureMode.locked)
              .catchError((e) => null);
        }
      }

      if (force || _cameraController!.value.focusMode != FocusMode.auto) {
        try {
          await _cameraController!.setFocusMode(FocusMode.auto);
        } catch (_) {
          await _cameraController!
              .setFocusMode(FocusMode.locked)
              .catchError((e) => null);
        }
      }
    } finally {
      _isSettingCamera = false;
    }
  }

  Future<void> _stopCamera({bool immediate = false}) async {
    if (!_cameraInitialized) return;

    // 싱글톤 매니저를 통해 리소스를 해제합니다.
    ArCameraManager.instance.release(this, immediate: immediate);
    _cameraController = null;
    _cameraInitialized = false;
    // dispose 중에는 setState 호출 불가 (defunct element 크래시 방지)
    if (!immediate && mounted) setState(() {});
  }

  Future<void> _notifyVibration({required bool isArrival}) async {
    final hasVibrator = await Vibration.hasVibrator();
    if (hasVibrator) {
      if (isArrival) {
        Vibration.vibrate(pattern: [0, 1000, 200, 1000, 200, 1000]);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('목적지에 도착했습니다!')));
        }
      } else {
        Vibration.vibrate(pattern: [0, 800, 150, 800, 150, 800, 150, 800]);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('목적지에 거의 도착했습니다.')));
        }
      }
    }
  }

  Future<void> _fetchAndSetRoute(Position current) async {
    final destLat = _destinationLatitude;
    final destLng = _destinationLongitude;
    if (destLat == null || destLng == null) {
      _isFetchingRoute = false;
      return;
    }

    try {
      final rm = RouteManager.instance;
      final step = _routeStep;
      
      List<MapPoint> points = [];
      
      if (step != null && step.segment != null && rm.segments.isNotEmpty) {
        final segmentIndex = rm.segments.indexOf(step.segment!);
        if (segmentIndex != -1) {
          final detail = RouteDetailResponse(
            pathIndex: 0, pathType: 0, totalTime: 0, totalFare: 0, totalWalk: 0,
            segments: rm.segments,
          );

          final modeLabel = _transportType == TransportType.bus
              ? '🚌 BUS'
              : _transportType == TransportType.subway
                  ? '🚇 SUBWAY'
                  : '🚶 WALK';
          debugPrint("$modeLabel Fetching detailed path...");
          points = await _routeMappingLoader.loadSegmentPoints(
            detail, segmentIndex,
            startLocation: RouteLocation(name: '현재', lat: current.latitude, lng: current.longitude),
            destLocation: RouteLocation(name: _targetEntrance, lat: destLat, lng: destLng),
          );
        }
      }

      // 폴백: 위 방식이 실패하거나 세그먼트 정보가 없는 경우 기존 Walking API 시도
      if (points.isEmpty) {
        final geoJson = await _routeApiService.searchWalkingRoute(
          start: RouteLocation(
            name: '현재 위치',
            lat: current.latitude,
            lng: current.longitude,
          ),
          destination: RouteLocation(
            name: _targetEntrance,
            lat: destLat,
            lng: destLng,
          ),
        );
        final mapPoints = RouteMappingAdapter.extractFromWalkingGeoJson(geoJson);
        points = mapPoints.map((mp) => MapPoint(lat: mp.lat, lng: mp.lng)).toList();
      }

      if (!mounted) return;

      if (points.isNotEmpty) {
        setState(() {
          _segmentPathPoints = points.map((p) => {'lat': p.lat, 'lng': p.lng}).toList();
          _hasFetchedRoute = true;
        });
        _drawInitialRouteOnMap();
      }
    } catch (e) {
      debugPrint("❌ Route Fetch Error: $e");
    } finally {
      if (mounted) {
        _isFetchingRoute = false;
      }
    }
  }



  void _startLocationTracking() {
    _positionSubscription?.cancel();
    _positionSubscription =
        Geolocator.getPositionStream(
          locationSettings: AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 1,
            intervalDuration: const Duration(milliseconds: 500),
          ),
        ).listen((Position position) {
          _updateCurrentLocation(position);
        });
  }

  /// 공통 위치 업데이트 처리 로직
  void _updateCurrentLocation(Position position) {
    if (!mounted) return;
    final corrected = _applyLocationCorrection(position);
    final heading = _headingDegrees ?? 0;
    final arState = _computeArState(corrected, headingDegrees: heading);

    // 이미 경로가 패치되지 않았다면 현재 위치 기반으로 패치
    if (!_hasFetchedRoute &&
        !_isFetchingRoute &&
        _destinationLatitude != null &&
        _destinationLongitude != null) {
      _isFetchingRoute = true;
      _fetchAndSetRoute(corrected);
    }

    setState(() {
      _currentPosition = corrected;
      final destLat = _destinationLatitude;
      final destLng = _destinationLongitude;
      if (destLat != null && destLng != null) {
        remainingDistance = Geolocator.distanceBetween(
          corrected.latitude,
          corrected.longitude,
          destLat,
          destLng,
        );

        if (remainingDistance > 1000000) {
          remainingDistance = 0;
        }

        if (remainingDistance <= 50 && !_notifiedApproaching) {
          _notifiedApproaching = true;
          _notifyVibration(isArrival: false);
        }

        // ── 적응형 도착 판정: GPS 정확도에 따라 반경 확장 + 체류 시간 확인 ──
        final double gpsAccuracy = corrected.accuracy;
        final double arrivalRadius = (
          _arrivalBaseRadius + gpsAccuracy * _arrivalAccuracyFactor
        ).clamp(_arrivalBaseRadius, _arrivalMaxRadius);

        final bool inArrivalZone = remainingDistance < arrivalRadius;

        if (inArrivalZone) {
          // 반경 진입 시각 기록 (최초 1회)
          _arrivalZoneEnteredAt ??= DateTime.now();
        } else {
          // 반경 이탈 시 체류 시간 초기화
          _arrivalZoneEnteredAt = null;
        }

        final bool dwellConfirmed = _arrivalZoneEnteredAt != null &&
            DateTime.now().difference(_arrivalZoneEnteredAt!) >=
                _arrivalDwellTime;

        // [수정] 길을 걷는 도중 갑자기 화면이 전환되는 문제를 해결하기 위해
        // 즉시 전환 거리를 15m에서 5m로 축소하고, 체류 조건을 강화합니다.
        final bool shouldTriggerNext = remainingDistance <= 5.0 || (inArrivalZone && dwellConfirmed);

        if (shouldTriggerNext) {
          debugPrint('[OutdoorAr] 도달 확인 - 거리: ${remainingDistance.toStringAsFixed(1)}m, 반경: ${arrivalRadius.toStringAsFixed(1)}m');
          if (!_notifiedArrived) {
            _notifiedArrived = true;
            _notifyVibration(isArrival: true);
          }
          if (!_exitConfirmShown) {
            final seg = _routeStep?.segment;
            if (seg != null) {
              final rm = RouteManager.instance;
              final nextIndex = rm.currentIndex + 1;
              final nextStep = (nextIndex < rm.steps.length)
                  ? rm.steps[nextIndex]
                  : null;
              final nextSeg = nextStep?.segment;

              final exitLat =
                  nextSeg?.startExitY ?? seg.endExitY ?? seg.startExitY;
              final exitLng =
                  nextSeg?.startExitX ?? seg.endExitX ?? seg.startExitX;

              if (exitLat != null &&
                  exitLng != null &&
                  exitLat != 0.0 &&
                  exitLng != 0.0) {
                final distToExit = Geolocator.distanceBetween(
                  corrected.latitude,
                  corrected.longitude,
                  exitLat,
                  exitLng,
                );

                if (distToExit <= 25) {
                  _exitConfirmShown = true;
                  _notifyVibration(isArrival: true);

                  final stationName =
                      nextStep?.title ?? seg.endName ?? '역';
                  String exitName = nextSeg != null
                      ? ('가장 가까운 출구')
                      : ('출구');

                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    RouteManager.instance.navigatorKey.currentState
                        ?.pushNamed(
                      Routes.subwayExitConfirm,
                      arguments: {
                        'exitName': exitName,
                        'stationName': stationName,
                        'routeStep': _routeStep,
                      },
                    );
                  });
                }
              }
            }
          }

          if (!_exitConfirmShown) {
            // [Optimized] 목적지 도착이나 실외 안내 단계뿐만 아니라 하차 안내 등 모든 상호작용 단계에서 자동 전환 지원
            final type = _routeStep?.stepType;
            if (type == StepType.destination ||
                type == StepType.arOutdoor ||
                type == StepType.alight) {
              if (RouteManager.instance.isActive) {
                // 중복 호출 방지를 위해 상태 업데이트 후 전환
                _notifiedArrived = true;
                debugPrint('[OutdoorAr] 자동 단계 전환 실행 (Target: ${_routeStep?.title}, Type: $type)');
                RouteManager.instance.nextStep();
              }
            }
          }
        }

        if (_hasFetchedRoute &&
            !_isFetchingRoute &&
            _segmentPathPoints.isNotEmpty) {
          final snapped = _snapToPath(
            corrected.latitude,
            corrected.longitude,
          );
          if (snapped != null) {
            final distToPath = Geolocator.distanceBetween(
              corrected.latitude,
              corrected.longitude,
              snapped['lat']!,
              snapped['lng']!,
            );
            if (distToPath > 80) {
              // 도보 경로 이탈 시 현재 위치 기반으로 경로만 다시 가져옴 (경로 선택화면 이동 방지)
              _isFetchingRoute = true;
              _hasFetchedRoute = false;
              _fetchAndSetRoute(corrected);
              return;
            }
          }
        }
      }

      if (arState.anchor != null) {
        _arAnchorPosition = arState.anchor;
      }
      _arTargetOffsetMeters = arState.offset;
      _arTargetDistanceMeters = arState.distance;
    });

    if (_isMapReady) {
      _webViewController?.runJavaScript(
        '__moveTo(${corrected.latitude}, ${corrected.longitude})',
      );
    }

    // 오버레이가 표시 중이면 실시간 데이터 전송
    _sendOverlayData();
  }



  ({Position? anchor, bool anchorUpdated, Offset? offset, double? distance})
  _computeArState(Position current, {required double headingDegrees}) {
    final anchorResult = _resolveArAnchor(current);
    final destLat = _destinationLatitude;
    final destLng = _destinationLongitude;

    if (destLat == null || destLng == null) {
      return (
        anchor: anchorResult.anchor,
        anchorUpdated: anchorResult.updated,
        offset: null,
        distance: null,
      );
    }

    final heading = headingDegrees.isFinite
        ? _normalizeHeading(headingDegrees)
        : 0.0;
    final eastNorth = _toEastNorthMeters(anchorResult.anchor, destLat, destLng);
    final offset = _rotateEnToDevice(eastNorth, heading);
    final distance = math.sqrt(offset.dx * offset.dx + offset.dy * offset.dy);

    return (
      anchor: anchorResult.anchor,
      anchorUpdated: anchorResult.updated,
      offset: offset,
      distance: distance,
    );
  }

  ({Position anchor, bool updated}) _resolveArAnchor(Position current) {
    final existing = _arAnchorPosition;
    if (existing == null) {
      return (anchor: current, updated: true);
    }

    final distance = Geolocator.distanceBetween(
      existing.latitude,
      existing.longitude,
      current.latitude,
      current.longitude,
    );

    final accuracyImproved =
        current.accuracy.isFinite &&
        existing.accuracy.isFinite &&
        (current.accuracy + 5) < existing.accuracy;

    if (distance >= _arReanchorDistanceMeters || accuracyImproved) {
      return (anchor: current, updated: true);
    }

    return (anchor: existing, updated: false);
  }

  Offset _toEastNorthMeters(Position anchor, double lat, double lng) {
    const earthRadius = 6378137.0;
    final latRad = anchor.latitude * math.pi / 180;
    final dLat = (lat - anchor.latitude) * math.pi / 180;
    final dLng = (lng - anchor.longitude) * math.pi / 180;
    final east = dLng * math.cos(latRad) * earthRadius;
    final north = dLat * earthRadius;
    return Offset(east, north);
  }

  Offset _rotateEnToDevice(Offset eastNorth, double headingDegrees) {
    final headingRad = headingDegrees * math.pi / 180;
    final north = eastNorth.dy;
    final east = eastNorth.dx;
    final forward = north * math.cos(headingRad) + east * math.sin(headingRad);
    final right = -north * math.sin(headingRad) + east * math.cos(headingRad);
    return Offset(right, forward);
  }

  Position _applyLocationCorrection(Position raw) {
    final result = _gpsCorrectionFilter.filter(raw);
    var lat = result.correctedLat;
    var lng = result.correctedLng;

    final snapped = _snapToPath(lat, lng);
    if (snapped != null) {
      final dist = Geolocator.distanceBetween(
        lat,
        lng,
        snapped['lat']!,
        snapped['lng']!,
      );
      if (dist <= _snapDistanceMeters) {
        final accuracy = raw.accuracy.isFinite ? raw.accuracy : 50.0;
        final snapAlpha =
            (1 - (accuracy / 60)).clamp(0.6, 0.9); // 더 강하게 일치시킴
        lat = lat + snapAlpha * (snapped['lat']! - lat);
        lng = lng + snapAlpha * (snapped['lng']! - lng);
      }
    }

    return _copyPosition(raw, latitude: lat, longitude: lng);
  }

  void _startRealtimePolling() {
    _realtimeTimer?.cancel();
    _realtimeTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      _loadRealtimePanel();
    });
  }

  Future<void> _loadRealtimePanel() async {
    final segment = _routeStep?.segment;
    if (segment == null) return;
    if (_isRealtimeLoading) return;
    if (!mounted) return;

    setState(() => _isRealtimeLoading = true);
    try {
      final data = await _realtimeLoader.load(segment);
      if (!mounted) return;
      setState(() => _realtimePanel = data);

      // 버스 위치 정보를 미니맵에 동기화 (사용자 요청: 현재 위치와 실시간 버스 매핑)
      if (segment.trafficType == 2) {
        _syncBusLocationsToMap(segment);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _realtimePanel = const RealtimePanelData.empty());
    } finally {
      if (mounted) {
        setState(() => _isRealtimeLoading = false);
      }
    }
  }

  Position _copyPosition(Position raw, {double? latitude, double? longitude}) {
    return Position(
      latitude: latitude ?? raw.latitude,
      longitude: longitude ?? raw.longitude,
      timestamp: raw.timestamp,
      accuracy: raw.accuracy,
      altitude: raw.altitude,
      altitudeAccuracy: raw.altitudeAccuracy,
      heading: raw.heading,
      headingAccuracy: raw.headingAccuracy,
      speed: raw.speed,
      speedAccuracy: raw.speedAccuracy,
    );
  }

  bool _isValidCoord(double lat, double lng) {
    return lat >= 33.0 && lat <= 39.5 && lng >= 124.0 && lng <= 132.5;
  }

  List<Map<String, double>> _buildSegmentPathPoints(
    RouteSegmentDetail segment,
  ) {
    final points = <Map<String, double>>[];

    void addPoint(double? lat, double? lng) {
      if (lat == null || lng == null) return;
      if (!_isValidCoord(lat, lng)) return;
      points.add({'lat': lat, 'lng': lng});
    }

    addPoint(segment.startExitY ?? segment.startY, segment.startExitX ?? segment.startX);
    final orderedStations = [...segment.stations]
      ..sort((a, b) => a.index.compareTo(b.index));
    for (final station in orderedStations) {
      addPoint(station.y, station.x);
    }
    addPoint(segment.endExitY ?? segment.endY, segment.endExitX ?? segment.endX);

    return points;
  }

  Map<String, double>? _snapToPath(double lat, double lng) {
    if (_segmentPathPoints.length < 2) {
      return null;
    }

    const earthRadius = 6371000.0;
    final refLatRad = lat * math.pi / 180;
    final cosLat = math.cos(refLatRad);

    double toX(double plat, double plng) =>
        plng * math.pi / 180 * cosLat * earthRadius;
    double toY(double plat, double plng) => plat * math.pi / 180 * earthRadius;

    final px = toX(lat, lng);
    final py = toY(lat, lng);

    double bestDist = double.infinity;
    Map<String, double>? bestPoint;

    for (var i = 0; i + 1 < _segmentPathPoints.length; i++) {
      final a = _segmentPathPoints[i];
      final b = _segmentPathPoints[i + 1];
      final ax = toX(a['lat']!, a['lng']!);
      final ay = toY(a['lat']!, a['lng']!);
      final bx = toX(b['lat']!, b['lng']!);
      final by = toY(b['lat']!, b['lng']!);

      final vx = bx - ax;
      final vy = by - ay;
      final lenSq = vx * vx + vy * vy;
      if (lenSq <= 0) continue;

      final t = ((px - ax) * vx + (py - ay) * vy) / lenSq;
      final clampedT = t.clamp(0.0, 1.0);
      final projX = ax + clampedT * vx;
      final projY = ay + clampedT * vy;
      final dx = px - projX;
      final dy = py - projY;
      final distSq = dx * dx + dy * dy;

      if (distSq < bestDist) {
        bestDist = distSq;
        final snappedLat = projY / earthRadius * 180 / math.pi;
        final snappedLng = projX / (earthRadius * cosLat) * 180 / math.pi;
        bestPoint = {'lat': snappedLat, 'lng': snappedLng};
      }
    }

    return bestPoint;
  }

  Future<void> _refreshCamera() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return;
    }
    await _optimizeCameraSettings(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final routeManager = RouteManager.instance;
    
    // [Fix] 라우트 전환 중(isNavigating)이거나 데이터가 없는 경우를 위한 최상위 가드
    // build의 Stack 내부로 가기 전에 원천 차단하여 하위 위젯의 null/nan 액세스 에러 방지
    if (routeManager.isNavigating || (_routeStep == null && widget.routeStep == null)) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppColors.primary),
              SizedBox(height: 12),
              Text('안내 모드 전환 중...', style: AppTextStyles.white12SemiBold),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: !routeManager.isActive,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (routeManager.isActive) {
          await routeManager.previousStep();
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            _buildCameraView(),
            _buildArTargetIndicator(),
            _buildHudOverlay(),
            _buildMiniMap(),
            SafeArea(child: _buildTopBar(context)),
          ],
        ),
      ),
    );
  }



  Widget _buildCameraView() {
    if (_cameraPermissionDenied) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: Text('카메라 권한 필요', style: AppTextStyles.white16),
        ),
      );
    }

    // [Fix] 싱글톤 매니저의 상태를 실시간으로 확인하여 해제된 경우 렌더링 차단
    final manager = ArCameraManager.instance;
    if (!manager.isInitialized) {
      _cameraInitialized = false;
      _cameraController = null;
    }

    if (_cameraInitialized &&
        _cameraController != null) {
      bool isCtrlReady = false;
      try {
        isCtrlReady = _cameraController!.value.isInitialized;
      } catch (_) {
        isCtrlReady = false;
      }
      
      if (isCtrlReady) {
        return GestureDetector(
          onTap: _refreshCamera,
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: _cameraController!.value.previewSize!.height,
                height: _cameraController!.value.previewSize!.width,
                child: CameraPreview(_cameraController!),
              ),
            ),
          ),
        );
      }
    }

    return Container(
      color: Colors.black,
      child: const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
    );
  }

  Widget _buildMiniMap() {
    if (_webViewController == null) return const SizedBox.shrink();

    return Positioned(
      left: 16,
      bottom: 110,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // MAP 라벨
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.8),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.map_rounded, size: 10, color: Colors.white),
                SizedBox(width: 3),
                Text('MAP', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
              ],
            ),
          ),
          // 맵 컨테이너
          Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.2),
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(18),
              ),
              border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3), width: 2),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 16, spreadRadius: 1),
                BoxShadow(color: AppColors.primary.withValues(alpha: 0.1), blurRadius: 24),
              ],
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
              child: WebViewWidget(controller: _webViewController!),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHudOverlay() {
    final routeManager = RouteManager.instance;
    final distanceText = remainingDistance.isFinite && !remainingDistance.isNaN
        ? '${remainingDistance.toStringAsFixed(0)}m'
        : '계산 중...';
    // 경로 박스 안에는 이동 수단별 다음 경유지를 실시간으로 자동 표시
    final stopLabel = _targetEntrance.isNotEmpty
        ? _targetEntrance
        : (widget.destination ?? 'Destination');
    final modeLabel = _transportModeLabel;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0C1425).withValues(alpha: 0.85),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
            ),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_realtimePanel != null && _realtimePanel!.headline.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.sensors_rounded, size: 14, color: Colors.white),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _realtimePanel!.headline,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // 거리 + 목적지 (큼직하게)
                  Row(
                    children: [
                      // 거리 (대형)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          gradient: AppGradients.primary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.near_me_rounded, color: Colors.white, size: 20),
                            const SizedBox(width: 6),
                            Text(
                              distanceText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      // 목적지 이름
                      Flexible(
                        child: AutoScrollText(
                          _targetEntrance.isNotEmpty ? _targetEntrance : stopLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      // 모드 배지
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          gradient: AppGradients.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_transportModeIcon, size: 14, color: Colors.white),
                            const SizedBox(width: 4),
                            Text(
                              modeLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (routeManager.isActive)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '전체 여정 남은 거리: ${routeManager.remainingTotalDistance}m',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _transportModeLabel {
    switch (_transportType) {
      case TransportType.bus:
        return '버스';
      case TransportType.subway:
        return '지하철';
      case TransportType.walk:
        return '도보';
    }
  }

  IconData get _transportModeIcon {
    switch (_transportType) {
      case TransportType.bus:
        return Icons.directions_bus_rounded;
      case TransportType.subway:
        return Icons.subway_rounded;
      case TransportType.walk:
        return Icons.directions_walk_rounded;
    }
  }

  Widget _buildTopBar(BuildContext context) {
    final routeManager = RouteManager.instance;
    // 화면 맨 위에는 최종 목적지 도착 자동 안내 텍스트
    final finalDestination =
        routeManager.isActive && routeManager.steps.isNotEmpty
        ? '최종 목적지: ${routeManager.steps.last.title}'
        : (widget.destination != null ? '최종 목적지: ${widget.destination}' : 'Destination');

    // 현재 안내 중인 경유지/목적지 명칭
    final currentTarget = _routeStep?.title ?? _targetEntrance;
    final destinationName = finalDestination;
    final targetName = currentTarget;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF0C1425).withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(14),
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.arrow_back, color: Colors.white, size: 22),
              onPressed: () {
                if (routeManager.isActive) {
                  routeManager.previousStep();
                } else {
                  Navigator.of(context).maybePop();
                }
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF0C1425).withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AutoScrollText(
                    destinationName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (targetName.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    AutoScrollText(
                      '목표: $targetName',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArTargetIndicator() {
    final offset = _arTargetOffsetMeters;
    if (offset == null) {
      return const SizedBox.shrink();
    }

    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pathPoints = _projectSegmentPathToScreen(constraints);

            // 마커 위치 계산 (경로 투영 로직과 동일하게 적용)
            final centerX = constraints.maxWidth / 2;
            final normalizedX = (offset.dx / _arVisualRangeMeters).clamp(
              -2.0,
              2.0,
            );
            final normalizedZ = (offset.dy / _arVisualRangeMeters).clamp(
              0.0,
              1.0,
            );

            final horizonY = constraints.maxHeight * 0.6; // 중앙(0.5)보다 약간 아래
            final bottomY = constraints.maxHeight * 0.95;
            final perspective = 1.0 / (1.0 + normalizedZ * 4.0);

            final x =
                centerX +
                normalizedX * (constraints.maxWidth * 1.2) * perspective;
            final y = bottomY - (normalizedZ * (bottomY - horizonY));

            final distanceScale = _targetDistanceScale();
            final markerColor = AppColors.primaryBlue;

            return Stack(
              children: [
                if (pathPoints.isNotEmpty)
                  CustomPaint(
                    painter: _ArPathPainter(
                      points: pathPoints,
                      strokeColor: RouteColors.getColor(
                        _routeStep?.segment?.trafficType ?? 3,
                        _routeStep?.segment?.laneName,
                      ).withValues(
                        alpha: 0.8 * distanceScale.clamp(0.5, 1.0),
                      ),
                      baseWidth: 55.0, // 더 두꺼운 경로 너비
                    ),
                    child: const SizedBox.expand(),
                  ),
                // Floating Label & 3D Pin
                if (x.isFinite && y.isFinite && perspective.isFinite)
                  Positioned(
                    left: x - 100, // Center horizontally
                    top:
                        y -
                        120 *
                            perspective *
                            1.5, // Position so bottom points to (x,y)
                    width: 200,
                    child: ArMarkerWidget(
                      title: _targetEntrance,
                      distance: _arTargetDistanceMeters ?? 0,
                      scale: perspective * 1.5,
                      color: markerColor,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<_ArProjectedPoint> _projectSegmentPathToScreen(
    BoxConstraints constraints,
  ) {
    final anchor = _arAnchorPosition;
    final heading = _headingDegrees;
    if (anchor == null || heading == null || _segmentPathPoints.length < 2) {
      return const [];
    }

    final screenSize = Size(constraints.maxWidth, constraints.maxHeight);
    final normalizedHeading = _normalizeHeading(heading);

    return _segmentPathPoints
        .map(
          (point) => _projectLatLngToScreen(
            point['lat']!,
            point['lng']!,
            anchor,
            normalizedHeading,
            screenSize,
          ),
        )
        .whereType<_ArProjectedPoint>()
        .toList();
  }

  _ArProjectedPoint? _projectLatLngToScreen(
    double lat,
    double lng,
    Position anchor,
    double headingDegrees,
    Size screenSize,
  ) {
    final eastNorth = _toEastNorthMeters(anchor, lat, lng);
    final rotated = _rotateEnToDevice(eastNorth, headingDegrees);

    // 사용자의 전방(rotated.dy > -2)에 있는 포인트만 화면에 투영
    if (rotated.dy < -2) return null;

    final normalizedX = (rotated.dx / _arVisualRangeMeters);
    final normalizedZ = (rotated.dy / _arVisualRangeMeters).clamp(0.0, 1.0);

    final centerX = screenSize.width / 2;

    // 원근감(Perspective) 구현
    // horizonY를 0.5로 조정하여 수평선에 더 가깝게 (카메라를 약간 숙인 상태 가정)
    final horizonY = screenSize.height * 0.55;
    final bottomY = screenSize.height * 1.0;

    // 원근 투영 계수 (1/Z 관계)
    // 멀어질수록(normalizedZ 증가) 계수는 작아짐
    final perspective = 1.0 / (1.0 + normalizedZ * 6.0);

    final x = centerX + normalizedX * (screenSize.width * 1.5) * perspective;

    // Y축 투영: 1 - perspective 를 사용하여 바닥에 밀착된 느낌 구현
    // perspective가 1(가까움)이면 y는 bottomY
    // perspective가 작아지면(멀어짐) y는 horizonY에 가까워짐
    final y = horizonY + (bottomY - horizonY) * perspective;

    return _ArProjectedPoint(Offset(x, y), perspective);
  }

  double _targetDistanceScale() {
    final distance = _arTargetDistanceMeters ?? _arVisualRangeMeters;
    final normalized = (distance / _arVisualRangeMeters).clamp(0.0, 1.0);
    return (1.0 - normalized * 0.6).clamp(0.35, 1.0);
  }



  void _applyInitialTarget() {
    _gpsCorrectionFilter.reset();
    _arAnchorPosition = null;
    _arTargetOffsetMeters = null;
    _arTargetDistanceMeters = null;

    final step = _routeStep;
    if (step != null) {
      _targetEntrance = step.title.trim().isNotEmpty
          ? step.title.trim()
          : 'Destination';
      _destinationLatitude = step.position.latitude;
      _destinationLongitude = step.position.longitude;
     // 우선적으로 세그먼트에 포함된 고정밀 경로 데이터(Tmap 등)가 있는지 확인
    if (step.segment?.pathPoints != null && step.segment!.pathPoints!.isNotEmpty) {
      if (kDebugMode) {
        debugPrint('[OutdoorArScreen] 구간(${step.segmentIndex}): 세그먼트의 고정밀 경로 데이터 활용 (${step.segment!.pathPoints!.length}개)');
      }
      _segmentPathPoints = step.segment!.pathPoints!.map((p) => {'lat': p.lat, 'lng': p.lng}).toList();
    } else if (step.segment != null) {
      // 기존 로직 유지: _buildSegmentPathPoints 호출
      _segmentPathPoints = _buildSegmentPathPoints(step.segment!);
    } else {
      _segmentPathPoints = const [];
    }
      return;
    }

    _segmentPathPoints = const [];

    final providedPos = widget.destinationPosition;
    if (providedPos != null) {
      _targetEntrance = widget.destination?.trim().isNotEmpty == true
          ? widget.destination!.trim()
          : 'Destination';
      _destinationLatitude = providedPos.latitude;
      _destinationLongitude = providedPos.longitude;
      return;
    }

    final destName = widget.destination?.trim();
    _targetEntrance = destName != null && destName.isNotEmpty
        ? destName
        : 'Destination';
    _destinationLatitude = null;
    _destinationLongitude = null;
  }

  Future<void> _syncBusLocationsToMap(RouteSegmentDetail segment) async {
    if (_webViewController == null) return;
    
    // busId (ODSay numeric ID)가 있어야 위치 조회가 가능함
    final busId = segment.busId?.toString();
    if (busId == null || busId.isEmpty) return;

    try {
      final locations = await _routeApiService.searchBusLocation(busId: busId);
      if (mounted) {
        final matchedVehId = RouteManager.instance.matchedVehId;
        final encoded = jsonEncode(locations);
        
        // window.__drawBusLocations(locations, matchedVehId) 호출로 변경 (JS도 대응 필요할 수 있음)
        // 현재는 첫 번째 인자만 받는 것으로 보이므로, 데이터 내부에 플래그를 심거나 별도 호출 가능
        await _webViewController?.runJavaScript(
          'window.__drawBusLocations($encoded, ${matchedVehId != null ? "'$matchedVehId'" : "null"});'
        );
      }
    } catch (e) {
      debugPrint('[OutdoorAr] 버스 위치 동기화 실패: $e');
    }
  }
}

class _ArProjectedPoint {
  final Offset offset;
  final double scale;
  _ArProjectedPoint(this.offset, this.scale);
}

class _ArPathPainter extends CustomPainter {
  const _ArPathPainter({
    required this.points,
    required this.strokeColor,
    required this.baseWidth,
  });

  final List<_ArProjectedPoint> points;
  final Color strokeColor;
  final double baseWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    // 1. 도로 형태의 리본 그리기 (바닥에 밀착된 느낌)
    // 그림자 효과를 위해 살짝 더 넓고 흐릿한 배경 먼저 그리기
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.15)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8.0)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < points.length - 1; i++) {
      _drawRoadSegment(
        canvas,
        points[i],
        points[i + 1],
        shadowPaint,
        widthMultiplier: 1.1,
      );
    }

    // 글로우 효과 (경로선 뒤)
    final glowPaint = Paint()
      ..color = strokeColor.withValues(alpha: 0.15)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12.0)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < points.length - 1; i++) {
      _drawRoadSegment(canvas, points[i], points[i + 1], glowPaint, widthMultiplier: 1.4);
    }

    // 실제 도로 리본 그리기 (그라데이션 적용)
    final roadPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [strokeColor.withValues(alpha: 0.3), strokeColor.withValues(alpha: 0.6)],
      ).createShader(Offset.zero & size)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < points.length - 1; i++) {
      _drawRoadSegment(canvas, points[i], points[i + 1], roadPaint);
    }

    // 2. 중앙 점선/실선 그리기 (안내선 느낌)
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;

    final path = Path()..moveTo(points.first.offset.dx, points.first.offset.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.offset.dx, p.offset.dy);
    }
    canvas.drawPath(path, linePaint);

    // 3. 경로를 따라 방향 화살표 그리기
    for (var i = 0; i < points.length - 1; i++) {
      _drawDirectionalArrows(canvas, points[i], points[i + 1]);
    }
  }

  void _drawRoadSegment(
    Canvas canvas,
    _ArProjectedPoint p1,
    _ArProjectedPoint p2,
    Paint paint, {
    double widthMultiplier = 1.0,
  }) {
    final dir = p2.offset - p1.offset;
    if (dir.distance < 0.1) return;

    // 원근감에 따른 너비 계산
    final w1 = baseWidth * p1.scale * widthMultiplier;
    final w2 = baseWidth * p2.scale * widthMultiplier;

    final angle = math.atan2(dir.dy, dir.dx);
    final perpAngle = angle + math.pi / 2;

    final p1Left =
        p1.offset + Offset(math.cos(perpAngle) * w1, math.sin(perpAngle) * w1);
    final p1Right =
        p1.offset - Offset(math.cos(perpAngle) * w1, math.sin(perpAngle) * w1);
    final p2Left =
        p2.offset + Offset(math.cos(perpAngle) * w2, math.sin(perpAngle) * w2);
    final p2Right =
        p2.offset - Offset(math.cos(perpAngle) * w2, math.sin(perpAngle) * w2);

    final roadPath = Path()
      ..moveTo(p1Left.dx, p1Left.dy)
      ..lineTo(p2Left.dx, p2Left.dy)
      ..lineTo(p2Right.dx, p2Right.dy)
      ..lineTo(p1Right.dx, p1Right.dy)
      ..close();

    canvas.drawPath(roadPath, paint);
  }

  void _drawDirectionalArrows(
    Canvas canvas,
    _ArProjectedPoint start,
    _ArProjectedPoint end,
  ) {
    final diff = end.offset - start.offset;
    final distance = diff.distance;
    if (distance < 40) return;

    final arrowPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final arrowBorderPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    final unit = diff / distance;
    // 거리에 따라 화살표 개수 조절
    final numArrows = (distance / 70).floor().clamp(1, 4);

    for (var j = 1; j <= numArrows; j++) {
      final t = j / (numArrows + 1);
      final pos = start.offset + diff * t;
      final scale = start.scale + (end.scale - start.scale) * t;
      _drawArrowHead(canvas, pos, unit, scale, arrowPaint, arrowBorderPaint);
    }
  }

  void _drawArrowHead(
    Canvas canvas,
    Offset center,
    Offset direction,
    double scale,
    Paint fillPaint,
    Paint borderPaint,
  ) {
    final arrowSize = 24.0 * scale; // 스케일에 맞춰 화살표 크기 조절
    if (arrowSize < 5) return;

    final angle = math.atan2(direction.dy, direction.dx);

    // 더 날렵한 화살표 모양 (V자 형태)
    final path = Path();
    path.moveTo(
      center.dx + math.cos(angle) * arrowSize * 1.3,
      center.dy + math.sin(angle) * arrowSize * 1.3,
    );
    path.lineTo(
      center.dx + math.cos(angle + 2.6) * arrowSize,
      center.dy + math.sin(angle + 2.6) * arrowSize,
    );
    // 안쪽으로 살짝 파인 형태
    path.lineTo(
      center.dx + math.cos(angle + math.pi) * arrowSize * 0.4,
      center.dy + math.sin(angle + math.pi) * arrowSize * 0.4,
    );
    path.lineTo(
      center.dx + math.cos(angle - 2.6) * arrowSize,
      center.dy + math.sin(angle - 2.6) * arrowSize,
    );
    path.close();

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _ArPathPainter old) {
    if (strokeColor != old.strokeColor || baseWidth != old.baseWidth) {
      return true;
    }
    if (points.length != old.points.length) {
      return true;
    }
    return false;
  }
}
