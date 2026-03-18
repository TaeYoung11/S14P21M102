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
import '../../route_flow/route_manager.dart';
import '../search/models/route_api_models.dart';
import 'models/route_step.dart';
import 'models/step_type.dart';
import 'models/transport_type.dart';
import 'services/gps_correction_filter.dart';
import '../home/map/kakao_map_html.dart';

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
    this.transportType = TransportType.SUBWAY,
    this.routeStep,
  });

  @override
  State<OutdoorArScreen> createState() => _OutdoorArScreenState();
}

class _OutdoorArScreenState extends State<OutdoorArScreen>
    with WidgetsBindingObserver {
  double remainingDistance = 45.0; // 남은 거리 (단위: m)
  late TransportType _transportType;
  String _targetEntrance = ""; // 안내 대상(정류장/출구/목적지) 텍스트
  double? _destinationLatitude;
  double? _destinationLongitude;
  final GpsCorrectionFilter _gpsCorrectionFilter = GpsCorrectionFilter();
  RouteStep? _routeStep;
  List<Map<String, double>> _segmentPathPoints = const [];
  StreamSubscription<Position>? _positionSubscription;

  double? _filteredHeadingSin;
  double? _filteredHeadingCos;
  static const double _headingLowPassAlpha = 0.18;
  static const double _snapDistanceMeters = 30.0;
  Position? _currentPosition; // 실시간 현재 위치
  Position? _arAnchorPosition;
  DateTime? _arAnchorUpdatedAt;
  Offset? _arTargetOffsetMeters;
  double? _arTargetDistanceMeters;
  static const double _arReanchorDistanceMeters = 2.0;
  static const double _arVisualRangeMeters = 80.0;

  CameraController? _cameraController;
  bool _cameraInitialized = false;
  bool _cameraPermissionDenied = false;
  bool _isInitializing = false;
  bool _isSettingCamera = false;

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
    WidgetsBinding.instance.addObserver(this);

    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    _routeStep = widget.routeStep;
    _transportType = _routeStep?.type ?? widget.transportType;
    _applyInitialTarget();

    _initWebViewController();
    _startLocationTracking();
    _startCompassTracking();
    if (widget.isActive) _prepareCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _compassSubscription?.cancel();
    _positionSubscription?.cancel();
    _stopCamera();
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
          '__showDestination($_destinationLatitude, $_destinationLongitude)');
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
          if (arState.anchorUpdated) {
            _arAnchorUpdatedAt = DateTime.now();
          }
        }
        if (arState.offset != null) {
          _arTargetOffsetMeters = arState.offset;
          _arTargetDistanceMeters = arState.distance;
        }
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (widget.isActive) {
        _prepareCamera();
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stopCamera();
    }
  }

  Future<void> _prepareCamera() async {
    if (_isInitializing ||
        (_cameraController != null && _cameraController!.value.isInitialized)) {
      return;
    }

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

      final cameras = await availableCameras();
      if (cameras.isEmpty) return;

      _cameraController = CameraController(
        cameras.first,
        ResolutionPreset.max,
        enableAudio: false,
      );

      await _cameraController!.initialize();
      if (!mounted) return;

      setState(() {
        _cameraInitialized = true;
        _cameraPermissionDenied = false;
      });

      _optimizeCameraSettings(force: true);
    } catch (e) {
      debugPrint("❌ Camera Initialization Error: $e");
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

  Future<void> _stopCamera() async {
    if (_cameraController != null) {
      try {
        await _cameraController!.dispose();
      } catch (e) {
        debugPrint("⚠️ Camera Disposal Error: $e");
      }
      _cameraController = null;
      if (mounted) setState(() => _cameraInitialized = false);
    }
  }

  void _startLocationTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 1,
      ),
    ).listen((Position position) {
      if (!mounted) return;
      final corrected = _applyLocationCorrection(position);
      final heading = _headingDegrees ?? 0;
      final arState = _computeArState(corrected, headingDegrees: heading);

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

          // 최종 목적지 도착 자동 전환 처리
          if (remainingDistance < 15 &&
              _routeStep?.stepType == StepType.DESTINATION) {
            if (RouteManager.instance.isActive) {
              RouteManager.instance.nextStep();
            }
          }
        }

        if (arState.anchor != null) {
          _arAnchorPosition = arState.anchor;
          if (arState.anchorUpdated) {
            _arAnchorUpdatedAt = DateTime.now();
          }
        }
        _arTargetOffsetMeters = arState.offset;
        _arTargetDistanceMeters = arState.distance;
      });

      if (_isMapReady) {
        _webViewController?.runJavaScript(
            '__moveTo(${corrected.latitude}, ${corrected.longitude})');
      }
    });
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
        final snapAlpha = ((1 - (accuracy / 80)).clamp(0.2, 0.6)) as double;
        lat = lat + snapAlpha * (snapped['lat']! - lat);
        lng = lng + snapAlpha * (snapped['lng']! - lng);
      }
    }

    return _copyPosition(raw, latitude: lat, longitude: lng);
  }

  Position _copyPosition(
    Position raw, {
    double? latitude,
    double? longitude,
  }) {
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

  List<Map<String, double>> _buildSegmentPathPoints(RouteSegmentDetail segment) {
    final points = <Map<String, double>>[];

    void addPoint(double? lat, double? lng) {
      if (lat == null || lng == null) return;
      if (!_isValidCoord(lat, lng)) return;
      points.add({'lat': lat, 'lng': lng});
    }

    addPoint(segment.startY, segment.startX);
    final orderedStations = [...segment.stations]
      ..sort((a, b) => a.index.compareTo(b.index));
    for (final station in orderedStations) {
      addPoint(station.y, station.x);
    }
    addPoint(segment.endY, segment.endX);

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
            _buildMiniMap(),
            _buildHudOverlay(),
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

    if (_cameraInitialized &&
        _cameraController != null &&
        _cameraController!.value.isInitialized) {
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
      bottom: 120,
      child: Container(
        width: 140,
        height: 140,
        decoration: AppDecorations.miniMapBox,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: WebViewWidget(controller: _webViewController!),
        ),
      ),
    );
  }

  Widget _buildHudOverlay() {
    final distanceText = remainingDistance.isFinite
        ? '${remainingDistance.toStringAsFixed(0)}m'
        : '--m';
    final stopLabel =
        _targetEntrance.isNotEmpty ? _targetEntrance : 'Destination';
    final modeLabel = _transportModeLabel;

    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: IgnorePointer(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 220),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.55),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white24),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 10),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.near_me_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      distanceText,
                      style: AppTextStyles.white16Bold.copyWith(fontSize: 26),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  stopLabel,
                  style: AppTextStyles.white12SemiBold.copyWith(color: Colors.white),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    modeLabel,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _transportModeLabel {
    switch (_transportType) {
      case TransportType.BUS:
        return 'BUS';
      case TransportType.SUBWAY:
        return 'SUBWAY';
      case TransportType.WALK:
        return 'WALK';
    }
  }

  Widget _buildTopBar(BuildContext context) {
    final routeManager = RouteManager.instance;
    final targetName =
        _targetEntrance.isNotEmpty ? _targetEntrance : 'Destination';
    final headingText =
        _headingDegrees != null ? '${_headingDegrees!.toInt()}°' : '--°';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      child: Row(
        children: [
          Container(
            decoration: const BoxDecoration(
              color: Colors.white24,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              splashRadius: 20,
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () {
                if (routeManager.isActive) {
                  routeManager.previousStep();
                } else {
                  Navigator.of(context).maybePop();
                }
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  targetName,
                  style: AppTextStyles.white16Bold,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  'Heading $headingText',
                  style: AppTextStyles.white12SemiBold,
                ),
              ],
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
            final normalizedX = (offset.dx / _arVisualRangeMeters).clamp(-2.0, 2.0);
            final normalizedZ = (offset.dy / _arVisualRangeMeters).clamp(0.0, 1.0);
            
            final horizonY = constraints.maxHeight * 0.6; // 중앙(0.5)보다 약간 아래
            final bottomY = constraints.maxHeight * 0.95;
            final perspective = 1.0 / (1.0 + normalizedZ * 4.0);
            
            final x = centerX + normalizedX * (constraints.maxWidth * 1.2) * perspective;
            final y = bottomY - (normalizedZ * (bottomY - horizonY));

            final distanceScale = _targetDistanceScale();
            final markerRadius = (6.0 + 4.0 * distanceScale).clamp(6.0, 10.0);
            final markerColor =
                AppColors.primaryBlue.withOpacity((0.7 + 0.3 * distanceScale).clamp(0.65, 1.0));

            return Stack(
              children: [
                if (pathPoints.isNotEmpty)
                  CustomPaint(
                    painter: _ArPathPainter(
                      path: pathPoints,
                      strokeColor: AppColors.primaryBlue
                          .withOpacity(0.6 * distanceScale.clamp(0.5, 1.0)),
                      strokeWidth: 2.0 * distanceScale,
                    ),
                    child: const SizedBox.expand(),
                  ),
                Positioned(
                  left: x - markerRadius,
                  top: y - markerRadius,
                  child: Container(
                    width: markerRadius * 2,
                    height: markerRadius * 2,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: markerColor,
                      boxShadow: const [
                        BoxShadow(color: Colors.black38, blurRadius: 6),
                      ],
                    ),
                  ),
                ),
                if (kDebugMode && _arTargetDistanceMeters != null)
                  Positioned(
                    left: x + 10,
                    top: y - 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${_arTargetDistanceMeters!.toStringAsFixed(1)}m',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Offset> _projectSegmentPathToScreen(BoxConstraints constraints) {
    final anchor = _arAnchorPosition;
    final heading = _headingDegrees;
    if (anchor == null || heading == null || _segmentPathPoints.length < 2) {
      return const [];
    }

    final screenSize = Size(constraints.maxWidth, constraints.maxHeight);
    final normalizedHeading = _normalizeHeading(heading);

    return _segmentPathPoints
        .map((point) => _projectLatLngToScreen(point['lat']!, point['lng']!, anchor, normalizedHeading, screenSize))
        .whereType<Offset>()
        .toList();
  }

  Offset? _projectLatLngToScreen(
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

    final normalizedX = (rotated.dx / _arVisualRangeMeters).clamp(-2.0, 2.0);
    final normalizedZ = (rotated.dy / _arVisualRangeMeters).clamp(0.0, 1.0);

    final centerX = screenSize.width / 2;
    
    // 원근감(Perspective) 구현: 멀어질수록(normalizedZ 증가) X축 수렴도가 높아짐
    final horizonY = screenSize.height * 0.6; // 중앙(0.5)보다 약간 아래
    final bottomY = screenSize.height * 0.95;
    
    // 간단한 원근 투영 계수
    final perspective = 1.0 / (1.0 + normalizedZ * 4.0); 
    
    final x = centerX + normalizedX * (screenSize.width * 1.2) * perspective;
    final y = bottomY - (normalizedZ * (bottomY - horizonY));
    
    return Offset(x, y);
  }

  double _targetDistanceScale() {
    final distance = _arTargetDistanceMeters ?? _arVisualRangeMeters;
    final normalized = (distance / _arVisualRangeMeters).clamp(0.0, 1.0);
    return (1.0 - normalized * 0.6).clamp(0.35, 1.0);
  }

  double _computeArrowRotationRadians() {
    final heading = _headingDegrees;
    final current = _currentPosition;
    final destLat = _destinationLatitude;
    final destLng = _destinationLongitude;

    if (heading == null ||
        current == null ||
        destLat == null ||
        destLng == null) {
      return 0;
    }

    final bearing = _bearingBetween(
      current.latitude,
      current.longitude,
      destLat,
      destLng,
    );

    final relative = heading - bearing;
    return relative * math.pi / 180;
  }

  double _bearingBetween(double lat1, double lon1, double lat2, double lon2) {
    final phi1 = lat1 * math.pi / 180;
    final phi2 = lat2 * math.pi / 180;
    final deltaLambda = (lon2 - lon1) * math.pi / 180;

    final y = math.sin(deltaLambda) * math.cos(phi2);
    final x =
        math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(deltaLambda);

    final theta = math.atan2(y, x);
    return (theta * 180 / math.pi + 360) % 360;
  }

  void _applyInitialTarget() {
    _gpsCorrectionFilter.reset();
    _arAnchorPosition = null;
    _arTargetOffsetMeters = null;
    _arTargetDistanceMeters = null;

    final step = _routeStep;
    if (step != null) {
      _targetEntrance =
          step.title.trim().isNotEmpty ? step.title.trim() : 'Destination';
      _destinationLatitude = step.position.latitude;
      _destinationLongitude = step.position.longitude;
      _segmentPathPoints =
          step.segment != null ? _buildSegmentPathPoints(step.segment!) : const [];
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
    _targetEntrance =
        destName != null && destName.isNotEmpty ? destName : 'Destination';
    _destinationLatitude = null;
    _destinationLongitude = null;
  }
}

class _ArPathPainter extends CustomPainter {
  const _ArPathPainter({
    required this.path,
    required this.strokeColor,
    required this.strokeWidth,
  });

  final List<Offset> path;
  final Color strokeColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (path.length < 2) return;

    final paint = Paint()
      ..color = strokeColor.withOpacity(0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * 0.8
      ..strokeCap = StrokeCap.round;

    // 경로 선 그리기
    final drawing = Path()..moveTo(path.first.dx, path.first.dy);
    for (final point in path.skip(1)) {
      drawing.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(drawing, paint);

    // 경로를 따라 방향 화살표 그리기
    for (var i = 0; i < path.length - 1; i++) {
      _drawDirectionalArrows(canvas, path[i], path[i + 1]);
    }
  }

  void _drawDirectionalArrows(Canvas canvas, Offset start, Offset end) {
    final diff = end - start;
    final distance = diff.distance;
    if (distance < 30) return;

    final arrowPaint = Paint()
      ..color = strokeColor.withOpacity(0.9)
      ..style = PaintingStyle.fill;

    final unit = diff / distance;
    // 거리에 따라 화살표 개수 조절
    final numArrows = (distance / 60).floor().clamp(1, 4);
    
    for (var j = 1; j <= numArrows; j++) {
      final pos = start + unit * (distance * j / (numArrows + 1));
      _drawArrowHead(canvas, pos, unit, arrowPaint);
    }
  }

  void _drawArrowHead(Canvas canvas, Offset center, Offset direction, Paint paint) {
    const arrowSize = 14.0;
    final angle = math.atan2(direction.dy, direction.dx);
    
    final path = Path();
    path.moveTo(
      center.dx + math.cos(angle) * arrowSize,
      center.dy + math.sin(angle) * arrowSize,
    );
    path.lineTo(
      center.dx + math.cos(angle + 2.5) * arrowSize,
      center.dy + math.sin(angle + 2.5) * arrowSize,
    );
    path.lineTo(
      center.dx + math.cos(angle - 2.5) * arrowSize,
      center.dy + math.sin(angle - 2.5) * arrowSize,
    );
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ArPathPainter old) {
    if (strokeColor != old.strokeColor || strokeWidth != old.strokeWidth) {
      return true;
    }
    if (path.length != old.path.length) {
      return true;
    }
    for (var i = 0; i < path.length; i++) {
      if (path[i] != old.path[i]) {
        return true;
      }
    }
    return false;
  }
}
