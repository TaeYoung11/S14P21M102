import 'dart:convert';
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../css_style.dart';
import '../../router.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/route_step.dart';
import '../ar/models/step_type.dart';
import '../ar/models/transport_type.dart';
import '../home/map/kakao_map_html.dart';

import 'models/route_api_models.dart';
import 'services/route_api_service.dart';
import 'services/route_realtime_adapter.dart';
import 'utils/route_colors.dart';
import 'utils/transit_labels.dart';

class RouteDetailScreen extends StatefulWidget {
  const RouteDetailScreen({super.key, this.arguments});

  final RouteDetailArguments? arguments;

  @override
  State<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends State<RouteDetailScreen> {
  final RouteApiService _routeApiService = RouteApiService();
  final bool _supportsKakaoMap = !kIsWeb;

  // 상세 응답/에러/로딩 상태
  RouteDetailResponse? _routeDetail;
  String? _errorMessage;
  bool _isLoading = true;

  // 카카오 맵(WebView) 상태
  bool _isRouteMapReady = false;
  String _kakaoApiKey = '';
  WebViewController? _routeMapController;

  // 실시간 정보 폴링 상태
  Timer? _realtimePollingTimer;
  bool _isRealtimeRefreshing = false;
  bool _walkingGeoJsonRequested = false;
  Map<String, dynamic>? _walkingGeoJson;
  final Map<String, List<_MapPoint>> _walkingSegmentPaths = <String, List<_MapPoint>>{};
  final Set<String> _walkingSegmentRequests = <String>{};
  final Map<String, List<_MapPoint>> _laneGraphicPaths = <String, List<_MapPoint>>{};
  final Set<String> _laneGraphicRequests = <String>{};
  final Set<String> _laneGraphicFailures = <String>{};
  final Map<String, List<_MapPoint>> _busSegmentFallbackPaths = <String, List<_MapPoint>>{};
  final Set<String> _busSegmentFallbackRequests = <String>{};
  static const double _segmentMatchThresholdMeters = 120.0;
  static const List<String> _walkingStrokePalette = <String>[
    '#6B788A',
    '#7E8DA1',
    '#8A97A8',
    '#5F6E82',
  ];

  final Set<int> _expandedSegments = <int>{};
  final Set<int> _loadingRealtimeSegments = <int>{};
  final Map<int, RealtimePanelData> _realtimePanels = <int, RealtimePanelData>{};

  final Map<int, _SegmentMeterPath> _segmentMeterPaths =
      <int, _SegmentMeterPath>{};
  StreamSubscription<Position>? _positionSubscription;
  Position? _currentPosition;
  int? _currentSegmentIndex;
  int? _nextSegmentIndex;
  int? _currentSegmentProgressMeters;
  double? _currentSegmentDistanceMeters;
  bool _currentSegmentIsWalking = false;
  bool _nextSegmentIsWalking = false;
  bool _isLocationTracking = false;
  _StopTarget? _destinationStop;
  LatLng? _destinationStopPosition;
  int? _destinationStopSegmentIndex;

  RouteDetailArguments? get _args => widget.arguments;

  @override
  void initState() {
    super.initState();
    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    if (_supportsKakaoMap && _kakaoApiKey.isNotEmpty) {
      _initializeRouteMap();
    }
    _loadRouteDetail();
  }

  @override
  void dispose() {
    _realtimePollingTimer?.cancel();
    _positionSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initializeRouteMap() async {
    // 로컬/원격 설정값이 http로 들어와도 WebView mixed-content 이슈를 줄이기 위해 https 우선 처리.
    final configuredBaseUrl =
        dotenv.env['KAKAO_BASE_URL'] ?? 'https://localhost:8080/';
    final baseUrl = configuredBaseUrl.startsWith('http://')
        ? configuredBaseUrl.replaceFirst('http://', 'https://')
        : configuredBaseUrl;

    final initialLat = _args?.start.lat ?? 37.499907;
    final initialLng = _args?.start.lng ?? 127.030719;

    final controller = WebViewController();
    controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    controller.setBackgroundColor(const Color(0x00000000));
    if (controller.platform is AndroidWebViewController) {
      final androidController = controller.platform as AndroidWebViewController;
      androidController.setMixedContentMode(MixedContentMode.alwaysAllow);
    }
    controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) async {
          try {
            await controller.runJavaScript(
              'if (window.__flutterInit) { window.__flutterInit(); }',
            );
          } catch (_) {}
        },
      ),
    );
    controller.addJavaScriptChannel(
      'MapReady',
      onMessageReceived: (_) {
        if (!mounted) {
          return;
        }
        setState(() {
          _isRouteMapReady = true;
        });
        _syncRouteMap();
      },
    );
    controller.addJavaScriptChannel(
      'MapError',
      onMessageReceived: (_) {},
    );

    setState(() {
      _routeMapController = controller;
    });

    await controller.loadHtmlString(
      buildKakaoMapHtml(
        kakaoApiKey: _kakaoApiKey,
        lat: initialLat,
        lng: initialLng,
      ),
      baseUrl: baseUrl,
    );
  }

  Future<void> _loadRouteDetail() async {
    // 선택 정보가 없거나 좌표가 없으면 API 호출 전에 즉시 종료.
    final args = _args;
    if (args == null) {
      setState(() {
        _isLoading = false;
        _errorMessage = '선택된 경로 정보가 없습니다.';
      });
      return;
    }

    if (!args.start.hasCoordinates || !args.destination.hasCoordinates) {
      setState(() {
        _isLoading = false;
        _errorMessage = '경로 상세 조회에 필요한 좌표 정보가 없습니다.';
      });
      return;
    }

    if (_isWalkingOnlyRoute(args.selectedRoute)) {
      // 도보-only 경로는 목록 응답 데이터만으로 상세 모델을 구성해 즉시 렌더링.
      final walkingDetail = _buildWalkingOnlyDetail(args.selectedRoute);
      setState(() {
        _routeDetail = walkingDetail;
        _isLoading = false;
      });
      _prepareSegmentTracking(walkingDetail);
      _loadWalkingGeoJson();
      _syncRouteMap();
      return;
    }

    try {
      final detail = await _routeApiService.searchRouteDetail(
        start: args.start,
        destination: args.destination,
        pathIndex: args.selectedRoute.pathIndex,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _routeDetail = detail;
        _isLoading = false;
      });

      _prepareSegmentTracking(detail);
      _loadWalkingGeoJsonForSegments(detail);
      _loadLaneGraphicForSegments(detail);
      _loadBusFallbackGeoJsonForSegments(detail);
      _syncRouteMap();
      _loadRealtimeForDetail(detail);
      _startRealtimePolling(detail);
    } on RouteApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoading = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoading = false;
        _errorMessage = '경로 상세 정보를 불러오지 못했습니다.';
      });
    }
  }

  bool _isWalkingOnlyRoute(RoutePathSummary route) {
    if (route.pathIndex < 0) {
      return true;
    }
    return route.segments.isNotEmpty &&
        route.segments.every((segment) => segment.trafficType == 3);
  }

  RouteDetailResponse _buildWalkingOnlyDetail(RoutePathSummary route) {
    final segments = route.segments
        .map(
          (segment) => RouteSegmentDetail(
            trafficType: segment.trafficType,
            sectionTime: segment.sectionTime,
            distance: segment.distance,
            stations: const [],
            startName: segment.startName,
            endName: segment.endName,
            laneName: segment.laneName,
          ),
        )
        .toList();

    return RouteDetailResponse(
      pathIndex: route.pathIndex,
      pathType: route.pathType,
      totalTime: route.totalTime,
      totalFare: route.totalFare,
      totalWalk: route.totalWalk,
      segments: segments,
    );
  }

  Future<void> _syncRouteMap() async {
    // 지도 준비 전에는 스크립트 호출을 하지 않는다.
    if (!_isRouteMapReady || _routeMapController == null) {
      return;
    }

    final args = _args;
    if (args != null && _isWalkingOnlyRoute(args.selectedRoute)) {
      if (_walkingGeoJson != null) {
        try {
          final encodedGeoJson = jsonEncode(_walkingGeoJson);
          await _routeMapController!.runJavaScript(
            'window.__drawWalkingGeoJson($encodedGeoJson);',
          );
          return;
        } catch (_) {
        }
      } else {
        _loadWalkingGeoJson();
      }
    }

    final segmented = _buildSegmentedMapPaths();
    if (segmented.isNotEmpty) {
      try {
        final encodedSegments = jsonEncode(
          segmented
              .map(
                (segment) => <String, dynamic>{
                  'trafficType': segment.trafficType,
                  'color': segment.color,
                  'points': segment.points
                      .map((point) => <String, double>{'lat': point.lat, 'lng': point.lng})
                      .toList(),
                },
              )
              .toList(),
        );
        await _routeMapController!.runJavaScript(
          'window.__drawSegmentedRoute($encodedSegments);',
        );
        return;
      } catch (_) {
      }
    }

    final points = _buildRouteMapPoints();
    if (points.isEmpty) {
      return;
    }

    try {
      final encodedPoints = jsonEncode(
        points
            .map((point) => <String, double>{'lat': point.lat, 'lng': point.lng})
            .toList(),
      );
      await _routeMapController!.runJavaScript(
        'window.__drawRoute($encodedPoints);',
      );
    } catch (_) {}
  }


  void _prepareSegmentTracking(RouteDetailResponse detail) {
    _buildAllSegmentMeterPaths(detail);
    _startLocationTracking();
  }

  Future<void> _startLocationTracking() async {
    if (_isLocationTracking) {
      return;
    }

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return;
    }

    _isLocationTracking = true;
    _positionSubscription?.cancel();
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 2,
      ),
    ).listen((position) {
      if (!mounted) {
        return;
      }
      _handlePositionUpdate(position);
    });
  }

  void _handlePositionUpdate(Position position) {
    _currentPosition = position;
    final match = _matchSegmentForPosition(position);
    if (match == null) {
      return;
    }

    final detail = _routeDetail;
    if (detail == null) {
      return;
    }

    final nextStop = _resolveDestinationStop(detail, match);
    final stopChanged = !_isSameStop(nextStop, _destinationStop);

    if (match.segmentIndex == _currentSegmentIndex &&
        match.nextSegmentIndex == _nextSegmentIndex &&
        match.isWalking == _currentSegmentIsWalking &&
        match.nextIsWalking == _nextSegmentIsWalking &&
        match.progressMeters == _currentSegmentProgressMeters &&
        match.distanceMeters == _currentSegmentDistanceMeters &&
        !stopChanged) {
      return;
    }

    setState(() {
      _currentSegmentIndex = match.segmentIndex;
      _nextSegmentIndex = match.nextSegmentIndex;
      _currentSegmentProgressMeters = match.progressMeters;
      _currentSegmentDistanceMeters = match.distanceMeters;
      _currentSegmentIsWalking = match.isWalking;
      _nextSegmentIsWalking = match.nextIsWalking;
      if (stopChanged) {
        _destinationStop = nextStop;
        _destinationStopPosition = nextStop?.position;
        _destinationStopSegmentIndex = nextStop?.segmentIndex;
      }
    });

    if (stopChanged) {
      _triggerArUpdate(detail, nextStop);
    }
  }

  _StopTarget? _resolveDestinationStop(
    RouteDetailResponse detail,
    _SegmentMatch match,
  ) {
    if (detail.segments.isEmpty) {
      return null;
    }

    final currentIndex =
        match.segmentIndex.clamp(0, detail.segments.length - 1).toInt();
    final currentSegment = detail.segments[currentIndex];

    if (currentSegment.trafficType == 3) {
      final nextTransitIndex = _findNextTransitSegmentIndex(detail, currentIndex);
      if (nextTransitIndex != null) {
        return _extractStopForSegment(detail, nextTransitIndex, useStart: true);
      }
      return _extractStopForSegment(detail, currentIndex, useStart: false);
    }

    return _extractStopForSegment(detail, currentIndex, useStart: false);
  }

  int? _findNextTransitSegmentIndex(RouteDetailResponse detail, int fromIndex) {
    for (var i = fromIndex + 1; i < detail.segments.length; i++) {
      final segment = detail.segments[i];
      if (segment.trafficType != 3) {
        return i;
      }
    }
    return null;
  }

  _StopTarget? _extractStopForSegment(
    RouteDetailResponse detail,
    int segmentIndex, {
    required bool useStart,
  }) {
    if (segmentIndex < 0 || segmentIndex >= detail.segments.length) {
      return null;
    }

    final segment = detail.segments[segmentIndex];
    final station = _resolveStationForSegment(segment, useStart: useStart);

    LatLng? position = _latLngFromStation(station);
    position ??= _latLngFromCoord(
      useStart ? segment.startY : segment.endY,
      useStart ? segment.startX : segment.endX,
    );

    final endpoints = position == null
        ? _resolveSegmentEndpoints(detail, segmentIndex)
        : null;
    if (position == null && endpoints != null) {
      position = _latLngFromCoord(
        useStart ? endpoints.$1 : endpoints.$3,
        useStart ? endpoints.$2 : endpoints.$4,
      );
    }

    if (position == null) {
      final args = _args;
      if (args != null) {
        final fallback = useStart ? args.start : args.destination;
        if (fallback.hasCoordinates) {
          position = LatLng(fallback.lat!, fallback.lng!);
        }
      }
    }

    if (position == null) {
      return null;
    }

    final name = _resolveStopName(
      segment,
      station,
      useStart: useStart,
    );

    return _StopTarget(
      name: name,
      position: position,
      segmentIndex: segmentIndex,
      trafficType: segment.trafficType,
      stationId: station?.stationId ?? segment.stationId,
    );
  }

  RouteStation? _resolveStationForSegment(
    RouteSegmentDetail segment, {
    required bool useStart,
  }) {
    if (segment.stations.isEmpty) {
      return null;
    }

    final targetName = useStart ? segment.startName : segment.endName;
    final normalizedTarget = RouteRealtimeAdapter.normalizeStationName(
      targetName,
    );
    if (normalizedTarget.isNotEmpty) {
      for (final station in segment.stations) {
        if (RouteRealtimeAdapter.normalizeStationName(station.name) ==
            normalizedTarget) {
          return station;
        }
      }
    }

    final ordered = [...segment.stations]
      ..sort((a, b) => a.index.compareTo(b.index));
    if (ordered.isEmpty) {
      return null;
    }
    return useStart ? ordered.first : ordered.last;
  }

  String _resolveStopName(
    RouteSegmentDetail segment,
    RouteStation? station, {
    required bool useStart,
  }) {
    final stationName = station?.name.trim();
    if (stationName != null && stationName.isNotEmpty) {
      return stationName;
    }

    final segmentName =
        (useStart ? segment.startName : segment.endName)?.trim();
    if (segmentName != null && segmentName.isNotEmpty) {
      return segmentName;
    }

    final lane = segment.laneName?.trim();
    if (lane != null && lane.isNotEmpty) {
      return lane;
    }

    return useStart ? 'Boarding stop' : 'Destination stop';
  }

  LatLng? _latLngFromStation(RouteStation? station) {
    if (station == null) {
      return null;
    }
    return _latLngFromCoord(station.y, station.x);
  }

  LatLng? _latLngFromCoord(double? lat, double? lng) {
    if (lat == null || lng == null) {
      return null;
    }
    if (!_isValidCoord(lat, lng)) {
      return null;
    }
    return LatLng(lat, lng);
  }

  bool _isValidCoord(double lat, double lng) {
    return lat >= 33.0 && lat <= 39.5 && lng >= 124.0 && lng <= 132.5;
  }

  bool _isSameStop(_StopTarget? a, _StopTarget? b) {
    if (identical(a, b)) {
      return true;
    }
    if (a == null || b == null) {
      return false;
    }
    if (a.stationId != null &&
        b.stationId != null &&
        a.stationId == b.stationId) {
      return true;
    }
    if (a.segmentIndex == b.segmentIndex && a.trafficType == b.trafficType) {
      final dist = _distanceMeters(
        _MapPoint(lat: a.position.latitude, lng: a.position.longitude),
        _MapPoint(lat: b.position.latitude, lng: b.position.longitude),
      );
      if (dist <= 8.0) {
        return true;
      }
    }
    return false;
  }

  void _triggerArUpdate(RouteDetailResponse detail, _StopTarget? target) {
    if (target == null) {
      return;
    }

    final routeManager = RouteManager.instance;
    if (!routeManager.isActive) {
      return;
    }

    final args = _args;
    if (args == null) {
      return;
    }

    final currentRoute = ModalRoute.of(context);
    if (currentRoute?.isCurrent ?? true) {
      return;
    }

    final steps = RouteManager.buildStepsFromDetail(
      detail: detail,
      start: args.start,
      destination: args.destination,
    );
    if (steps.isEmpty) {
      return;
    }

    final startIndex = _resolveArStartIndex(steps, target);
    routeManager.startRoute(steps, startIndex: startIndex, replace: true);
  }

  int _resolveArStartIndex(List<RouteStep> steps, _StopTarget? target) {
    if (steps.isEmpty) {
      return 0;
    }

    int? bestIndex;
    double bestDistance = double.infinity;

    if (target != null) {
      for (var i = 0; i < steps.length; i++) {
        final step = steps[i];
        if (step.segmentIndex != target.segmentIndex) {
          continue;
        }
        final dist = _distanceMeters(
          _MapPoint(
            lat: target.position.latitude,
            lng: target.position.longitude,
          ),
          _MapPoint(
            lat: step.position.latitude,
            lng: step.position.longitude,
          ),
        );
        if (dist < bestDistance) {
          bestDistance = dist;
          bestIndex = i;
        }
      }
    }

    if (bestIndex == null) {
      final fallbackSegmentIndex = _currentSegmentIndex;
      if (fallbackSegmentIndex != null) {
        for (var i = 0; i < steps.length; i++) {
          final step = steps[i];
          if (step.segmentIndex == fallbackSegmentIndex) {
            bestIndex = i;
            break;
          }
        }
      }
    }

    if (bestIndex == null) {
      for (var i = 0; i < steps.length; i++) {
        if (steps[i].stepType == StepType.AR_OUTDOOR) {
          bestIndex = i;
          break;
        }
      }
    }

    if (bestIndex == null) {
      bestIndex = 0;
    }

    return bestIndex;
  }

  _SegmentMatch? _matchSegmentForPosition(Position position) {
    final detail = _routeDetail;
    if (detail == null || _segmentMeterPaths.isEmpty) {
      return null;
    }

    final current = _MapPoint(lat: position.latitude, lng: position.longitude);
    double bestDistance = double.infinity;
    int bestIndex = -1;
    int bestPointIndex = 0;

    for (final entry in _segmentMeterPaths.entries) {
      final path = entry.value;
      if (path.points.length < 2) {
        continue;
      }
      final stride = (path.points.length / 2000).floor().clamp(1, 50).toInt();
      for (var i = 0; i < path.points.length; i += stride) {
        final dist = _distanceMeters(current, path.points[i]);
        if (dist < bestDistance) {
          bestDistance = dist;
          bestIndex = entry.key;
          bestPointIndex = i;
        }
      }
    }

    if (bestIndex < 0) {
      return null;
    }

    final bestPath = _segmentMeterPaths[bestIndex];
    if (bestPath == null || bestPath.points.isEmpty) {
      return null;
    }

    final start = (bestPointIndex - 120).clamp(0, bestPath.points.length - 1).toInt();
    final end = (bestPointIndex + 120).clamp(0, bestPath.points.length - 1).toInt();
    for (var i = start; i <= end; i++) {
      final dist = _distanceMeters(current, bestPath.points[i]);
      if (dist < bestDistance) {
        bestDistance = dist;
        bestPointIndex = i;
      }
    }

    if (bestDistance > _segmentMatchThresholdMeters) {
      return null;
    }

    final segment = detail.segments[bestIndex];
    final progressMeters = bestPointIndex * bestPath.stepMeters;
    final segmentLength = segment.distance > 0
        ? segment.distance
        : bestPath.totalMeters;
    final remaining = segmentLength > 0
        ? segmentLength - progressMeters
        : 0;
    final isNearEnd = remaining <= 12;
    final nextIndex = isNearEnd && bestIndex + 1 < detail.segments.length
        ? bestIndex + 1
        : bestIndex;
    final isWalking = segment.trafficType == 3;
    final nextIsWalking = nextIndex < detail.segments.length
        ? detail.segments[nextIndex].trafficType == 3
        : false;

    return _SegmentMatch(
      segmentIndex: bestIndex,
      nextSegmentIndex: nextIndex,
      progressMeters: progressMeters,
      distanceMeters: bestDistance,
      isWalking: isWalking,
      nextIsWalking: nextIsWalking,
    );
  }

  void _buildAllSegmentMeterPaths(RouteDetailResponse detail) {
    _segmentMeterPaths.clear();
    for (var i = 0; i < detail.segments.length; i++) {
      _buildSegmentMeterPath(i, detail.segments[i], force: true);
    }
  }

  void _buildSegmentMeterPath(
    int index,
    RouteSegmentDetail segment, {
    bool force = false,
  }) {
    if (!force && _segmentMeterPaths.containsKey(index)) {
      return;
    }

    final points = _resolveSegmentPoints(index, segment);
    if (points.length < 2) {
      _segmentMeterPaths[index] = _SegmentMeterPath(stepMeters: 1, points: points);
      return;
    }

    final dense = _interpolatePointsByMeters(points, stepMeters: 1);
    _segmentMeterPaths[index] = _SegmentMeterPath(stepMeters: 1, points: dense);
  }

  List<_MapPoint> _resolveSegmentPoints(int index, RouteSegmentDetail segment) {
    final detail = _routeDetail;
    if (detail == null) {
      return const [];
    }

    if (segment.trafficType == 3) {
      final args = _args;
      if (args != null && _isWalkingOnlyRoute(args.selectedRoute)) {
        if (_walkingGeoJson != null) {
          final points = _extractMapPointsFromWalkingGeoJson(_walkingGeoJson!);
          if (points.isNotEmpty) {
            return points;
          }
        }
      }

      final endpoints = _resolveSegmentEndpoints(detail, index);
      if (endpoints != null) {
        final segmentKey = _walkingSegmentKey(
          endpoints.$1,
          endpoints.$2,
          endpoints.$3,
          endpoints.$4,
        );
        final points = _walkingSegmentPaths[segmentKey];
        if (points != null && points.isNotEmpty) {
          return points;
        }
      }
    }

    if (segment.trafficType == 2 && _needsBusPathFallback(segment)) {
      final endpoints = _resolveSegmentEndpoints(detail, index);
      if (endpoints != null) {
        final segmentKey = _walkingSegmentKey(
          endpoints.$1,
          endpoints.$2,
          endpoints.$3,
          endpoints.$4,
        );
        final points = _busSegmentFallbackPaths[segmentKey];
        if (points != null && points.isNotEmpty) {
          return points;
        }
      }
    }

    return _segmentPointsFromDetailSegment(segment);
  }

  List<_MapPoint> _interpolatePointsByMeters(
    List<_MapPoint> source, {
    required int stepMeters,
  }) {
    if (source.length < 2) {
      return source;
    }

    final points = _dedupeMapPoints(source);
    if (points.length < 2) {
      return points;
    }

    final result = <_MapPoint>[points.first];
    var carry = 0.0;

    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final next = points[i];
      final segmentDistance = _distanceMeters(prev, next);
      if (segmentDistance <= 0) {
        continue;
      }

      var remaining = segmentDistance;
      var travelled = 0.0;
      var step = stepMeters - carry;

      while (remaining >= step) {
        travelled += step;
        final t = travelled / segmentDistance;
        result.add(_lerpMapPoint(prev, next, t));
        remaining -= step;
        step = stepMeters.toDouble();
      }

      carry = remaining;
    }

    final last = points.last;
    final tail = result.isNotEmpty ? result.last : null;
    if (tail == null ||
        (tail.lat - last.lat).abs() > 0.0000001 ||
        (tail.lng - last.lng).abs() > 0.0000001) {
      result.add(last);
    }

    return _dedupeMapPoints(result);
  }

  _MapPoint _lerpMapPoint(_MapPoint a, _MapPoint b, double t) {
    return _MapPoint(
      lat: a.lat + (b.lat - a.lat) * t,
      lng: a.lng + (b.lng - a.lng) * t,
    );
  }

  Future<void> _loadWalkingGeoJson() async {
    if (_walkingGeoJsonRequested || _walkingGeoJson != null) {
      return;
    }

    final args = _args;
    if (args == null) {
      return;
    }

    if (!args.start.hasCoordinates || !args.destination.hasCoordinates) {
      return;
    }

    _walkingGeoJsonRequested = true;
    try {
      final geoJson = await _routeApiService.searchWalkingRoute(
        start: args.start,
        destination: args.destination,
      );
      if (!mounted) {
        return;
      }
      _walkingGeoJson = geoJson;
      _syncRouteMap();
      if (_routeDetail != null && _routeDetail!.segments.isNotEmpty) {
        _buildSegmentMeterPath(0, _routeDetail!.segments.first, force: true);
        final current = _currentPosition;
        if (current != null) {
          _handlePositionUpdate(current);
        }
      }
    } catch (_) {
      _walkingGeoJsonRequested = false;
    }
  }

  Future<void> _loadWalkingGeoJsonForSegments(RouteDetailResponse detail) async {
    final args = _args;
    if (args == null) {
      return;
    }

    for (var i = 0; i < detail.segments.length; i++) {
      final segment = detail.segments[i];
      if (segment.trafficType != 3) {
        continue;
      }

      final endpoints = _resolveSegmentEndpoints(detail, i);
      if (endpoints == null) {
        continue;
      }

      final startLat = endpoints.$1;
      final startLng = endpoints.$2;
      final endLat = endpoints.$3;
      final endLng = endpoints.$4;

      final segmentKey = _walkingSegmentKey(startLat, startLng, endLat, endLng);
      if (_walkingSegmentPaths.containsKey(segmentKey) ||
          _walkingSegmentRequests.contains(segmentKey)) {
        continue;
      }

      _walkingSegmentRequests.add(segmentKey);

      try {
        final geoJson = await _routeApiService.searchWalkingRoute(
          start: RouteLocation(name: '도보 시작', lat: startLat, lng: startLng),
          destination: RouteLocation(name: '도보 종료', lat: endLat, lng: endLng),
        );

        if (!mounted) {
          return;
        }

        final points = _extractMapPointsFromWalkingGeoJson(geoJson);
        if (points.isNotEmpty) {
          _walkingSegmentPaths[segmentKey] = points;
          _buildSegmentMeterPath(i, segment, force: true);
          final current = _currentPosition;
          if (current != null) {
            _handlePositionUpdate(current);
          }
          _syncRouteMap();
        }
      } catch (_) {}
    }
  }

  Future<void> _loadBusFallbackGeoJsonForSegments(RouteDetailResponse detail) async {
    for (var i = 0; i < detail.segments.length; i++) {
      final segment = detail.segments[i];
      if (segment.trafficType != 2) {
        continue;
      }

      if (!_needsBusPathFallback(segment)) {
        continue;
      }

      final endpoints = _resolveSegmentEndpoints(detail, i);
      if (endpoints == null) {
        continue;
      }

      final segmentKey = _walkingSegmentKey(
        endpoints.$1,
        endpoints.$2,
        endpoints.$3,
        endpoints.$4,
      );

      if (_busSegmentFallbackPaths.containsKey(segmentKey) ||
          _busSegmentFallbackRequests.contains(segmentKey)) {
        continue;
      }

      _busSegmentFallbackRequests.add(segmentKey);

      try {
        final geoJson = await _routeApiService.searchWalkingRoute(
          start: RouteLocation(name: '버스 시작', lat: endpoints.$1, lng: endpoints.$2),
          destination: RouteLocation(name: '버스 종료', lat: endpoints.$3, lng: endpoints.$4),
        );

        if (!mounted) {
          return;
        }

        final points = _extractMapPointsFromWalkingGeoJson(geoJson);
        if (points.isNotEmpty) {
          _busSegmentFallbackPaths[segmentKey] = points;
          _buildSegmentMeterPath(i, segment, force: true);
          final current = _currentPosition;
          if (current != null) {
            _handlePositionUpdate(current);
          }
          _syncRouteMap();
        }
      } catch (_) {}
    }
  }

  Future<void> _loadLaneGraphicForSegments(RouteDetailResponse detail) async {
    for (var i = 0; i < detail.segments.length; i++) {
      final segment = detail.segments[i];
      if (segment.trafficType != 1 && segment.trafficType != 2) {
        continue;
      }

      final mapObject = segment.mapObject?.trim();
      if (mapObject == null || mapObject.isEmpty) {
        continue;
      }

      if (_laneGraphicPaths.containsKey(mapObject) ||
          _laneGraphicRequests.contains(mapObject)) {
        continue;
      }

      _laneGraphicRequests.add(mapObject);

      try {
        final laneGraphic = await _routeApiService.searchLaneGraphic(
          mapObject: mapObject,
        );

        if (!mounted) {
          return;
        }

        final points = _extractMapPointsFromLaneGraphic(laneGraphic);
        if (points.isNotEmpty) {
          _laneGraphicPaths[mapObject] = points;
        } else {
          _laneGraphicFailures.add(mapObject);
        }
        _syncRouteMap();
      } catch (_) {
        _laneGraphicFailures.add(mapObject);
        if (mounted) {
          _syncRouteMap();
        }
      }
    }
  }

  bool _needsBusPathFallback(RouteSegmentDetail segment) {
    if (segment.trafficType != 2) {
      return false;
    }

    final points = _segmentPointsFromDetailSegment(segment);
    if (points.length <= 2) {
      return true;
    }

    if (segment.stations.isEmpty && segment.distance >= 2500) {
      return true;
    }

    return false;
  }

  (double, double, double, double)? _resolveSegmentEndpoints(
    RouteDetailResponse detail,
    int index,
  ) {
    final args = _args;
    final segment = detail.segments[index];

    double? startLat = segment.startY;
    double? startLng = segment.startX;
    double? endLat = segment.endY;
    double? endLng = segment.endX;

    if ((startLat == null || startLng == null) && index > 0) {
      final prev = detail.segments[index - 1];
      startLat = prev.endY ?? startLat;
      startLng = prev.endX ?? startLng;
    }

    if ((endLat == null || endLng == null) && index + 1 < detail.segments.length) {
      final next = detail.segments[index + 1];
      endLat = next.startY ?? endLat;
      endLng = next.startX ?? endLng;
    }

    if ((startLat == null || startLng == null) && index == 0 && args?.start.hasCoordinates == true) {
      startLat = args!.start.lat;
      startLng = args.start.lng;
    }

    if ((endLat == null || endLng == null) && index == detail.segments.length - 1 && args?.destination.hasCoordinates == true) {
      endLat = args!.destination.lat;
      endLng = args.destination.lng;
    }

    if (startLat == null || startLng == null || endLat == null || endLng == null) {
      return null;
    }

    return (startLat, startLng, endLat, endLng);
  }

  String _walkingSegmentKey(double sy, double sx, double ey, double ex) {
    return '${sy.toStringAsFixed(6)},${sx.toStringAsFixed(6)}:${ey.toStringAsFixed(6)},${ex.toStringAsFixed(6)}';
  }

  List<_MapPoint> _extractMapPointsFromWalkingGeoJson(Map<String, dynamic> geoJson) {
    final features = geoJson['features'];
    if (features is! List) {
      return const [];
    }

    final result = <_MapPoint>[];
    for (final feature in features) {
      if (feature is! Map) {
        continue;
      }
      final geometry = feature['geometry'];
      if (geometry is! Map) {
        continue;
      }

      final geometryType = geometry['type'];
      final coordinates = geometry['coordinates'];

      if (geometryType == 'LineString' && coordinates is List) {
        for (final coord in coordinates) {
          final point = _toMapPointFromCoord(coord);
          if (point != null) {
            result.add(point);
          }
        }
      }

      if (geometryType == 'MultiLineString' && coordinates is List) {
        for (final line in coordinates) {
          if (line is! List) {
            continue;
          }
          for (final coord in line) {
            final point = _toMapPointFromCoord(coord);
            if (point != null) {
              result.add(point);
            }
          }
        }
      }
    }

    return _dedupeMapPoints(result);
  }

  List<_MapPoint> _extractMapPointsFromLaneGraphic(Map<String, dynamic> laneGraphic) {
    final result = <_MapPoint>[];
    final laneRoot = laneGraphic['result'];
    if (laneRoot is! Map) {
      return const [];
    }

    final lanes = _asMapList(laneRoot['lane']);
    if (lanes.isEmpty) {
      return const [];
    }

    for (final lane in lanes) {
      final sections = _asMapList(lane['section']);
      if (sections.isEmpty) {
        continue;
      }

      for (final section in sections) {
        final graphPos = _asMapList(section['graphPos']);
        if (graphPos.isEmpty) {
          continue;
        }

        for (final pos in graphPos) {
          final lng = _toDouble(pos['x'] ?? pos['lng'] ?? pos['lon']);
          final lat = _toDouble(pos['y'] ?? pos['lat']);
          if (lat == null || lng == null) {
            continue;
          }
          result.add(_MapPoint(lat: lat, lng: lng));
        }
      }
    }

    return _dedupeMapPoints(result);
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is List) {
      return value
          .whereType<Map>()
          .map((item) => item.cast<String, dynamic>())
          .toList();
    }
    if (value is Map) {
      return value.values
          .whereType<Map>()
          .map((item) => item.cast<String, dynamic>())
          .toList();
    }
    return const [];
  }

  _MapPoint? _toMapPointFromCoord(dynamic coord) {
    if (coord is! List || coord.length < 2) {
      return null;
    }
    final lng = _toDouble(coord[0]);
    final lat = _toDouble(coord[1]);
    if (lat == null || lng == null) {
      return null;
    }
    return _MapPoint(lat: lat, lng: lng);
  }

  double? _toDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value);
    }
    return null;
  }

  List<_MapLineSegment> _buildSegmentedMapPaths() {
    final detail = _routeDetail;
    if (detail == null) {
      return const [];
    }

    final result = <_MapLineSegment>[];
    var walkingSegmentIndex = 0;

    for (var i = 0; i < detail.segments.length; i++) {
      final segment = detail.segments[i];
      List<_MapPoint> points = const [];

      final mapObject = segment.mapObject?.trim();
      final hasLaneMapObject = mapObject != null && mapObject.isNotEmpty;
      if ((segment.trafficType == 1 || segment.trafficType == 2) &&
          hasLaneMapObject) {
        points = _laneGraphicPaths[mapObject] ?? const [];
      }

      final shouldUseBusFallback =
          segment.trafficType == 2 &&
          points.isEmpty &&
          _needsBusPathFallback(segment);

      if (segment.trafficType == 3 || shouldUseBusFallback) {
        final endpoints = _resolveSegmentEndpoints(detail, i);
        if (endpoints != null) {
          final segmentKey = _walkingSegmentKey(
            endpoints.$1,
            endpoints.$2,
            endpoints.$3,
            endpoints.$4,
          );
          if (segment.trafficType == 3) {
            points = _walkingSegmentPaths[segmentKey] ?? const [];
          } else {
            points = _busSegmentFallbackPaths[segmentKey] ?? const [];
          }
        }
      }

      if (points.isEmpty) {
        // lane graphic이 아직 로드되지 않았거나 실패한 경우에는 임시 폴백으로 끊김을 막는다.
        if ((segment.trafficType == 1 || segment.trafficType == 2) &&
            hasLaneMapObject &&
            !_laneGraphicFailures.contains(mapObject)) {
          points = _segmentPointsFromDetailSegment(segment);
        }
        if (shouldUseBusFallback) {
          // 보정 경로가 없는 장거리 버스 구간은 오답 직선을 그리지 않는다.
          continue;
        }
        points = _segmentPointsFromDetailSegment(segment);
      }

      points = _dedupeMapPoints(points);
      if (points.isEmpty) {
        continue;
      }

      final walkPaletteIndex = segment.trafficType == 3 ? walkingSegmentIndex++ : -1;
      final segmentColor = _segmentStrokeColor(segment.trafficType, walkPaletteIndex);
      final splitPaths = _splitSegmentPointsByGap(
        points,
        trafficType: segment.trafficType,
        segmentDistanceMeters: segment.distance,
      );

      for (final split in splitPaths) {
        result.add(
          _MapLineSegment(
            trafficType: segment.trafficType,
            color: segmentColor,
            points: split,
          ),
        );
      }
    }

    return result;
  }

  List<_MapPoint> _segmentPointsFromDetailSegment(RouteSegmentDetail segment) {
    final points = <_MapPoint>[];

    bool isValidCoord(double lat, double lng) {
      // 국내 대중교통 경로 기준으로 비정상 좌표를 필터링한다.
      return lat >= 33.0 && lat <= 39.5 && lng >= 124.0 && lng <= 132.5;
    }

    void addPoint(double lat, double lng) {
      if (isValidCoord(lat, lng)) {
        points.add(_MapPoint(lat: lat, lng: lng));
      }
    }

    if (segment.startY != null && segment.startX != null) {
      addPoint(segment.startY!, segment.startX!);
    }

    final orderedStations = [...segment.stations]
      ..sort((a, b) => a.index.compareTo(b.index));
    for (final station in orderedStations) {
      addPoint(station.y, station.x);
    }

    if (segment.endY != null && segment.endX != null) {
      addPoint(segment.endY!, segment.endX!);
    }

    return points;
  }

  List<List<_MapPoint>> _splitSegmentPointsByGap(
    List<_MapPoint> points, {
    required int trafficType,
    required int segmentDistanceMeters,
  }) {
    if (points.length < 2) {
      return <List<_MapPoint>>[points];
    }

    if (trafficType == 3) {
      // 도보는 이미 도로 기반 GeoJSON 경로를 쓰므로 분할하지 않는다.
      return <List<_MapPoint>>[points];
    }

    final avgGap = segmentDistanceMeters > 0
        ? segmentDistanceMeters / (points.length - 1)
        : 0.0;
    final thresholdMeters = avgGap > 0
        ? (avgGap * 4).clamp(1800, 8000).toDouble()
        : 3000.0;

    final chunks = <List<_MapPoint>>[];
    var current = <_MapPoint>[points.first];

    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final next = points[i];
      final gap = _distanceMeters(prev, next);

      if (gap > thresholdMeters && current.length >= 2) {
        chunks.add(current);
        current = <_MapPoint>[next];
      } else {
        current.add(next);
      }
    }

    if (current.length >= 2) {
      chunks.add(current);
    }

    return chunks.isEmpty ? <List<_MapPoint>>[points] : chunks;
  }

  double _distanceMeters(_MapPoint a, _MapPoint b) {
    const earthRadius = 6371000.0;
    final lat1 = _degToRad(a.lat);
    final lat2 = _degToRad(b.lat);
    final dLat = _degToRad(b.lat - a.lat);
    final dLng = _degToRad(b.lng - a.lng);

    final h =
        (sin(dLat / 2) * sin(dLat / 2)) +
        cos(lat1) * cos(lat2) * (sin(dLng / 2) * sin(dLng / 2));
    final c = 2 * atan2(sqrt(h), sqrt(1 - h));
    return earthRadius * c;
  }

  double _degToRad(double deg) => deg * (pi / 180.0);

  String _segmentStrokeColor(int trafficType, int walkIndex) {
    if (trafficType == 3) {
      if (walkIndex < 0) {
        return _walkingStrokePalette.first;
      }
      return _walkingStrokePalette[walkIndex % _walkingStrokePalette.length];
    }
    if (trafficType == 1) {
      return '#18A44A';
    }
    if (trafficType == 2) {
      return '#E04F5F';
    }
    return '#1F67D8';
  }

  List<_MapPoint> _buildRouteMapPoints() {
    final points = <_MapPoint>[];

    final segmented = _buildSegmentedMapPaths();
    if (segmented.isNotEmpty) {
      for (final segment in segmented) {
        points.addAll(segment.points);
      }
    }

    final start = _args?.start;
    if (start != null && start.hasCoordinates) {
      points.add(_MapPoint(lat: start.lat!, lng: start.lng!));
    }

    final destination = _args?.destination;
    if (destination != null && destination.hasCoordinates) {
      points.add(_MapPoint(lat: destination.lat!, lng: destination.lng!));
    }

    return _dedupeMapPoints(points);
  }

  List<_MapPoint> _dedupeMapPoints(List<_MapPoint> source) {
    final result = <_MapPoint>[];
    for (final point in source) {
      if (result.isEmpty) {
        result.add(point);
        continue;
      }
      final last = result.last;
      final isSameLat = (last.lat - point.lat).abs() < 0.00001;
      final isSameLng = (last.lng - point.lng).abs() < 0.00001;
      if (!isSameLat || !isSameLng) {
        result.add(point);
      }
    }
    return result;
  }

  Future<void> _loadRealtimeForDetail(RouteDetailResponse detail) async {
    if (_isRealtimeRefreshing) {
      return;
    }
    _isRealtimeRefreshing = true;

    try {
    for (var index = 0; index < detail.segments.length; index++) {
      final segment = detail.segments[index];
      if (segment.trafficType != 1 && segment.trafficType != 2) {
        continue;
      }
      await _loadRealtimeForSegment(index, segment);
    }
    } finally {
      _isRealtimeRefreshing = false;
    }
  }

  void _startRealtimePolling(RouteDetailResponse detail) {
    _realtimePollingTimer?.cancel();
    _realtimePollingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) {
        return;
      }
      _loadRealtimeForDetail(detail);
    });
  }

  List<String> _buildBusStationIdCandidates(RouteSegmentDetail segment) {
    final candidates = <String>[];
    final seen = <String>{};

    void addId(int? stationId) {
      if (stationId == null) {
        return;
      }
      final value = stationId.toString();
      if (value.isEmpty || !seen.add(value)) {
        return;
      }
      candidates.add(value);
    }

    addId(segment.stationId);

    // 우선순위 1: API가 준 대표 정류장 ID 하나면 대부분 충분하다.
    if (candidates.isNotEmpty) {
      return candidates;
    }

    final normalizedStart = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );

    for (final station in segment.stations) {
      if (RouteRealtimeAdapter.normalizeStationName(station.name) ==
          normalizedStart) {
        addId(station.stationId);
      }
    }

    // 우선순위 2: 출발 정류장 매칭 ID를 찾았으면 추가 후보 확장을 멈춘다.
    if (candidates.isNotEmpty) {
      return candidates;
    }

    // 우선순위 3: 예외 상황에서만 첫 번째 유효 정류장 1개만 fallback 사용.
    for (final station in segment.stations) {
      addId(station.stationId);
      if (candidates.isNotEmpty) {
        break;
      }
    }

    return candidates;
  }

  Future<RealtimePanelData> _resolveBusRealtimeData(
    RouteSegmentDetail segment,
  ) async {
    final stationIdCandidates = _buildBusStationIdCandidates(segment);

    if (kDebugMode) {
      debugPrint(
        '[BUS-RT] start lane=${segment.laneName} busId=${segment.busId} stationIds=${stationIdCandidates.join('|')}',
      );
    }

    if (stationIdCandidates.isEmpty) {
      if (kDebugMode) {
        debugPrint(
          '[BUS-RT] skip lane=${segment.laneName} reason=missing_station_id',
        );
      }
      return const RealtimePanelData.empty();
    }

    for (final stationId in stationIdCandidates) {
      final arrivals = await _routeApiService.searchBusArrival(
        stationId: stationId,
      );

      final panel = RouteRealtimeAdapter.buildBus(
        arrivals,
        laneName: segment.laneName,
      );

      if (kDebugMode) {
        final sample = arrivals.isNotEmpty
            ? arrivals.first
            : const <String, dynamic>{};
        final routeNames = arrivals
            .take(8)
            .map((e) => (e['routeNm'] ?? e['routeNo'] ?? '').toString())
            .where((e) => e.isNotEmpty)
            .join('|');
        debugPrint(
          '[BUS-RT] lane=${segment.laneName} stationId=$stationId count=${arrivals.length} matched=${panel.headline.isNotEmpty} routes=$routeNames sampleKeys=${sample.keys.take(10).join(',')}',
        );
      }

      if (panel.headline.isNotEmpty || panel.message != null) {
        return panel;
      }
    }

    return const RealtimePanelData.empty();
  }

  Future<void> _loadRealtimeForSegment(
    int index,
    RouteSegmentDetail segment,
  ) async {
    setState(() {
      _loadingRealtimeSegments.add(index);
    });

    try {
      RealtimePanelData data;
      if (segment.trafficType == 1) {
        final stationCandidates = RouteRealtimeAdapter.buildSubwayStationCandidates(segment);
        if (stationCandidates.isEmpty) {
          data = const RealtimePanelData.empty();
        } else {
          List<Map<String, dynamic>> arrivals = const [];
          String selectedStation = stationCandidates.first;
          for (final station in stationCandidates) {
            List<Map<String, dynamic>> fetched = const [];
            try {
              fetched = await _routeApiService.searchSubwayArrival(
                station: station,
              );
            } catch (_) {
              fetched = const [];
            }
            if (fetched.isNotEmpty) {
              arrivals = fetched;
              selectedStation = station;
              break;
            }
          }

          if (arrivals.isNotEmpty) {
            data = RouteRealtimeAdapter.buildSubwayFromArrival(arrivals);
          } else {
            final lineCandidates = RouteRealtimeAdapter.buildSubwayLineCandidates(
              segment.laneName,
            );
            if (lineCandidates.isEmpty) {
              data = const RealtimePanelData.empty();
            } else {
              List<Map<String, dynamic>> locations = const [];
              String selectedLine = lineCandidates.first;
              for (final line in lineCandidates) {
                List<Map<String, dynamic>> fetched = const [];
                try {
                  fetched = await _routeApiService.searchSubwayLocation(
                    line: line,
                  );
                } catch (_) {
                  fetched = const [];
                }
                if (fetched.isNotEmpty) {
                  locations = fetched;
                  selectedLine = line;
                  break;
                }
              }
              data = RouteRealtimeAdapter.buildSubwayFromLocations(
                locations,
                stationCandidates: stationCandidates,
                lineName: selectedLine,
                selectedStation: selectedStation,
              );
            }
          }
        }
      } else {
        data = await _resolveBusRealtimeData(segment);
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _realtimePanels[index] = data;
      });
    } catch (_) {
      if (kDebugMode) {
        debugPrint(
          '[BUS-RT] error lane=${segment.laneName} stationId=${segment.stationId} busId=${segment.busId}',
        );
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _realtimePanels[index] = const RealtimePanelData.empty();
      });
    } finally {
      if (!mounted) {
        return;
      }
      setState(() {
        _loadingRealtimeSegments.remove(index);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final args = _args;
    final selectedRoute = args?.selectedRoute;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('경로 상세', style: AppTextStyles.title16Bold),
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
          // 1. Full-screen map background
          Positioned.fill(
            child: _buildFullScreenMap(),
          ),

          // 2. Draggable Bottom Sheet for route details
          DraggableScrollableSheet(
            initialChildSize: 0.45,
            minChildSize: 0.2,
            maxChildSize: 0.9,
            snap: true,
            builder: (context, scrollController) {
              return Container(
                decoration: const BoxDecoration(
                  color: Color(0xFFF5F7FB),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 10,
                      offset: Offset(0, -2),
                    ),
                  ],
                ),
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    // Drag Handle
                    SliverToBoxAdapter(
                      child: Center(
                        child: Container(
                          margin: const EdgeInsets.only(top: 12, bottom: 12),
                          width: 40,
                          height: 5,
                          decoration: BoxDecoration(
                            color: Colors.grey[400],
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    // Main Content
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          if (selectedRoute != null)
                            _buildSummaryCard(selectedRoute, _routeDetail),
                          if (_isLoading)
                            const Padding(
                              padding: EdgeInsets.only(top: 40),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (_errorMessage != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 24),
                              child: Center(
                                child: Text(_errorMessage!, style: AppTextStyles.muted13),
                              ),
                            )
                          else
                            _buildVerticalTimeline(args),
                          SizedBox(height: 120 + bottomInset),
                        ]),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          // 3. Floating Action Button Container (Fixed at bottom)
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 10,
                      offset: Offset(0, -5),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: args == null
                      ? null
                      : () {
                          final routeManager = RouteManager.instance;
                          final destination = args.destination;

                          final detail = _routeDetail ??
                              (_isWalkingOnlyRoute(args.selectedRoute)
                                  ? _buildWalkingOnlyDetail(args.selectedRoute)
                                  : null);

                          if (detail != null) {
                            final steps = RouteManager.buildStepsFromDetail(
                              detail: detail,
                              start: args.start,
                              destination: destination,
                            );

                            if (steps.isNotEmpty) {
                              final startIndex =
                                  _resolveArStartIndex(steps, _destinationStop);
                              routeManager.startRoute(
                                steps,
                                startIndex: startIndex,
                                replace: false,
                              );
                              return;
                            }
                          }

                          final lat = destination.lat;
                          final lng = destination.lng;
                          if (lat != null && lng != null) {
                            routeManager.startRoute([
                              RouteStep(
                                type: TransportType.WALK,
                                stepType: StepType.AR_OUTDOOR,
                                title: destination.name,
                                position: LatLng(lat, lng),
                              ),
                              RouteStep(
                                type: TransportType.WALK,
                                stepType: StepType.DESTINATION,
                                title: destination.name,
                                position: LatLng(lat, lng),
                              ),
                            ], replace: false);
                            return;
                          }

                          Navigator.pushNamed(
                            context,
                            Routes.outdoorAr,
                            arguments: destination.name,
                          );
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    minimumSize: const Size(double.infinity, 56),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Icon(Icons.view_in_ar, color: Colors.white),
                      SizedBox(width: 10),
                      Text(
                        'AR 안내 시작',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFullScreenMap() {
    if (!_supportsKakaoMap || _kakaoApiKey.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      width: double.infinity,
      height: double.infinity,
      child: _routeMapController == null
          ? const Center(child: CircularProgressIndicator())
          : WebViewWidget(controller: _routeMapController!),
    );
  }

  Widget _buildSummaryCard(RoutePathSummary route, RouteDetailResponse? detail) {
    final totalTime = detail?.totalTime ?? route.totalTime;
    final totalFare = detail?.totalFare ?? route.totalFare;
    final now = DateTime.now();
    final departHour = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final departMinute = now.minute.toString().padLeft(2, '0');
    final departPeriod = now.hour < 12 ? '오전' : '오후';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '최적 경로',
            style: AppTextStyles.body13Bold.copyWith(color: AppColors.primaryBlue),
          ),
          const SizedBox(height: 8),
          Text(
            '시간 $totalTime분',
            style: AppTextStyles.title20Bold.copyWith(fontSize: 34),
          ),
          const SizedBox(height: 6),
          Text(
            '$departPeriod $departHour:$departMinute 출발 · ${_buildArrivalText(totalTime)}',
            style: AppTextStyles.body15Bold,
          ),
          const SizedBox(height: 4),
          Text(
            '요금 ${_formatFare(totalFare)} · 도보 ${detail?.totalWalk ?? route.totalWalk}m',
            style: AppTextStyles.muted13,
          ),
        ],
      ),
    );
  }

  Widget _buildVerticalTimeline(RouteDetailArguments? args) {
    final startName = args?.start.name ?? '출발지';
    final destinationName = args?.destination.name ?? '도착지';

    final segments = _routeDetail != null
        ? _routeDetail!.segments
            .map(
              (segment) => _TimelineSegment(
                trafficType: segment.trafficType,
                sectionTime: segment.sectionTime,
                distance: segment.distance,
                startName: segment.startName,
                endName: segment.endName,
                laneName: segment.laneName,
                stationId: segment.stationId,
              ),
            )
            .toList()
        : (args?.selectedRoute.segments ?? const <RouteSegmentSummary>[])
              .map(
                (segment) => _TimelineSegment(
                  trafficType: segment.trafficType,
                  sectionTime: segment.sectionTime,
                  distance: segment.distance,
                  startName: segment.startName,
                  endName: segment.endName,
                  laneName: segment.laneName,
                ),
              )
              .toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildNodeHeader(
            icon: Icons.my_location,
            color: const Color(0xFF22A06B),
            title: '출발',
            subtitle: startName,
            isFirst: true,
            isLast: segments.isEmpty,
            trafficType: 3,
          ),
          for (var index = 0; index < segments.length; index++)
            _buildSegmentCard(index, segments[index], isLast: index == segments.length - 1),
          _buildNodeHeader(
            icon: Icons.flag_rounded,
            color: const Color(0xFFE04F5F),
            title: '도착',
            subtitle: destinationName,
            isFirst: false,
            isLast: true,
            trafficType: 3,
          ),
        ],
      ),
    );
  }

  Widget _buildNodeHeader({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required bool isFirst,
    required bool isLast,
    required int trafficType,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 34,
            child: Column(
              children: [
                _buildConnector(
                  visible: !isFirst,
                  trafficType: trafficType,
                  height: 14,
                  color: color,
                ),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 2),
                  ),
                  child: Icon(icon, size: 14, color: color),
                ),
                _buildConnector(
                  visible: !isLast,
                  trafficType: trafficType,
                  height: 22,
                  color: color,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTextStyles.body15Bold),
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppTextStyles.muted13),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentCard(int index, _TimelineSegment segment, {required bool isLast}) {
    final realtime = _realtimePanels[index];
    final isRealtimeLoading = _loadingRealtimeSegments.contains(index);
    final isExpanded = _expandedSegments.contains(index);
    final canExpand = realtime != null && realtime.details.isNotEmpty;
    final segmentColor = RouteColors.getColor(segment.trafficType, segment.laneName ?? segment.startName);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSegmentTimelineRail(
            trafficType: segment.trafficType,
            color: segmentColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: segmentColor.withOpacity(0.16),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                   Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: segmentColor.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          _segmentTypeLabel(segment),
                          style: AppTextStyles.body13Bold.copyWith(
                            color: segmentColor,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${segment.sectionTime}분',
                        style: AppTextStyles.body15Bold,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _segmentTitle(segment),
                    style: AppTextStyles.body15Bold.copyWith(fontSize: 18),
                  ),
                  const SizedBox(height: 4),
                  Text(_segmentSubtitle(segment), style: AppTextStyles.muted13),
                  const SizedBox(height: 10),
                  if (isRealtimeLoading)
                    Text(
                      '실시간 정보를 불러오는 중...',
                      style: AppTextStyles.muted13.copyWith(fontSize: 12),
                    )
                  else if (realtime != null && (realtime.headline.isNotEmpty || realtime.message != null))
                    _buildRealtimeHeadline(realtime)
                  else
                    Text(
                      _fallbackRealtimeText(segment.trafficType),
                      style: AppTextStyles.muted13.copyWith(fontSize: 12),
                    ),
                  if (canExpand) ...[
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () {
                        setState(() {
                          if (isExpanded) {
                            _expandedSegments.remove(index);
                          } else {
                            _expandedSegments.add(index);
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isExpanded
                                  ? '상세 접기'
                                  : '상세 정보 더보기',
                              style: AppTextStyles.body13Bold.copyWith(
                                color: AppColors.primaryBlue,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              isExpanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              size: 18,
                              color: AppColors.primaryBlue,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isExpanded) _buildRealtimeDetailPanel(realtime),
                  ],
                  const SizedBox(height: 10),
                  _buildMicroCopy(segment),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentTimelineRail({
    required int trafficType,
    required Color color,
  }) {
    const railWidth = 34.0;
    const iconSize = 24.0;
    const iconTop = 14.0;
    const connectorWidth = 3.0;

    return SizedBox(
      width: railWidth,
      child: Stack(
        children: [
          Positioned(
            left: (railWidth - connectorWidth) / 2,
            top: 0,
            width: connectorWidth,
            height: iconTop,
            child: _buildConnector(
              visible: true,
              trafficType: trafficType,
              height: iconTop,
              color: color,
            ),
          ),
          Positioned(
            left: (railWidth - iconSize) / 2,
            top: iconTop,
            width: iconSize,
            height: iconSize,
            child: Container(
              width: iconSize,
              height: iconSize,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: color,
                  width: 2,
                ),
              ),
              child: Icon(
                RouteColors.getIcon(trafficType),
                size: 14,
                color: color,
              ),
            ),
          ),
          Positioned(
            left: (railWidth - connectorWidth) / 2,
            top: iconTop + iconSize,
            right: (railWidth - connectorWidth) / 2,
            bottom: 0,
            child: _buildConnector(
              visible: true,
              trafficType: trafficType,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRealtimeHeadline(RealtimePanelData realtime) {
    if (realtime.minutes != null || realtime.stops != null) {
      return RichText(
        text: TextSpan(
          style: AppTextStyles.body15Bold.copyWith(color: Colors.black87),
          children: [
            if (realtime.minutes != null)
              TextSpan(
                text: '${realtime.minutes}분',
                style: const TextStyle(color: Color(0xFFD64545)),
              ),
            if (realtime.minutes != null && realtime.stops != null)
              const TextSpan(text: ' '),
            if (realtime.stops != null)
              TextSpan(
                text: '${realtime.stops}정거장',
                style: const TextStyle(color: Color(0xFF99A1AD), fontWeight: FontWeight.normal),
              ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(
                text: ' · ${realtime.extraInfo}',
                style: const TextStyle(color: Colors.black87),
              ),
          ],
        ),
      );
    }

    if (realtime.message != null && realtime.message!.isNotEmpty) {
      return RichText(
        text: TextSpan(
          style: AppTextStyles.body15Bold.copyWith(color: Colors.black87),
          children: [
            TextSpan(
              text: realtime.message!,
              style: const TextStyle(color: Color(0xFFD64545)),
            ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(
                text: ' · ${realtime.extraInfo}',
                style: const TextStyle(color: Colors.black87),
              ),
          ],
        ),
      );
    }

    return Text(
      realtime.headline,
      style: AppTextStyles.body15Bold.copyWith(
        color: const Color(0xFFD64545),
      ),
    );
  }

  Widget _buildRealtimeDetailPanel(RealtimePanelData? realtime) {
    if (realtime == null || realtime.details.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(top: 8),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE0E8FA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in realtime.details)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(item, style: AppTextStyles.muted13),
            ),
        ],
      ),
    );
  }

  Widget _buildMicroCopy(_TimelineSegment segment) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F6FA),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lightbulb_outline_rounded, size: 16, color: Color(0xFF6B7280)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _microCopyText(segment),
              style: AppTextStyles.muted13.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnector({
    required bool visible,
    required int trafficType,
    double? height,
    Color? color,
  }) {
    final resolvedHeight = height;

    if (!visible) {
      if (resolvedHeight != null) {
        return SizedBox(height: resolvedHeight);
      }
      return const SizedBox.expand();
    }

    if (trafficType == 3) {
      Widget dottedConnector = LayoutBuilder(
        builder: (context, constraints) {
          final dynamicHeight = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : 0.0;
          final effectiveHeight = resolvedHeight ?? dynamicHeight;
          final dotCount = (effectiveHeight / 6).floor().clamp(2, 14);

          return Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(
              dotCount,
              (_) => Container(
                width: 3,
                height: 3,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFFBBC2CC),
                ),
              ),
            ),
          );
        },
      );

      if (resolvedHeight != null) {
        dottedConnector = SizedBox(height: resolvedHeight, child: dottedConnector);
      }
      return dottedConnector;
    }

    final line = Center(
      child: Container(
        width: 3,
        height: resolvedHeight ?? double.infinity,
        decoration: BoxDecoration(
          color: color ?? const Color(0xFFBBC2CC),
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );

    if (resolvedHeight != null) {
      return SizedBox(height: resolvedHeight, child: line);
    }
    return line;
  }

  String _buildArrivalText(int durationMinutes) {
    final arrival = DateTime.now().add(Duration(minutes: durationMinutes));
    final period = arrival.hour < 12 ? '오전' : '오후';
    final hour = arrival.hour % 12 == 0 ? 12 : arrival.hour % 12;
    final minute = arrival.minute.toString().padLeft(2, '0');
    return '$period $hour:$minute 도착';
  }

  String _formatFare(int fare) {
    final numberText = fare.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
    return '$numberText원';
  }

  String _segmentTypeLabel(_TimelineSegment segment) {
    return TransitLabels.buildModeLabel(
      segment.trafficType,
      segment.laneName,
    );
  }

  String _segmentTitle(_TimelineSegment segment) {
    if (segment.trafficType == 3) {
      return '도보 ${segment.sectionTime}분';
    }

    final lane = (segment.laneName ?? '').trim();
    if (lane.isNotEmpty) {
      return lane;
    }
    return segment.trafficType == 1 ? '지하철 이동' : '버스 이동';
  }

  String _segmentSubtitle(_TimelineSegment segment) {
    final start = (segment.startName ?? '').trim();
    final end = (segment.endName ?? '').trim();

    if (segment.trafficType == 3) {
      if (start.isNotEmpty && end.isNotEmpty) {
        return '$start -> $end · ${segment.distance}m';
      }
      return '${segment.distance}m 이동';
    }

    if (start.isNotEmpty && end.isNotEmpty) {
      return '$start 승차 -> $end 하차';
    }
    return '${segment.distance}m 이동';
  }

  String _fallbackRealtimeText(int trafficType) {
    if (trafficType == 1) {
      return '실시간 도착 정보 없음';
    }
    if (trafficType == 2) {
      return '버스 도착 정보 없음';
    }
    return '도보 구간';
  }

  String _microCopyText(_TimelineSegment segment) {
    if (segment.trafficType == 1) {
      final exitHint = _quickExitHint(segment.endName);
      return '빠른 하차 $exitHint · 내리는 문 ${_doorSideHint(segment.endName)}';
    }
    if (segment.trafficType == 2) {
      return '하차 전 한 정거장 전에 출구 방향을 확인하면 환승이 더 빨라집니다.';
    }
    if (segment.distance >= 500) {
      return '도보 이동이 길어요. 횡단보도 신호와 인도 방향을 먼저 확인하세요.';
    }
    return '짧은 도보 구간입니다. 다음 승차 지점을 미리 확인하세요.';
  }

  String _quickExitHint(String? baseText) {
    final seed = (baseText ?? '').runes.fold<int>(0, (sum, code) => sum + code);
    const options = ['1-1', '2-4', '5-2', '7-1'];
    return options[seed % options.length];
  }

  String _doorSideHint(String? baseText) {
    final seed = (baseText ?? '').runes.fold<int>(1, (sum, code) => sum * 31 + code);
    return seed.isEven ? '오른쪽' : '왼쪽';
  }

}

class _TimelineSegment {
  const _TimelineSegment({
    required this.trafficType,
    required this.sectionTime,
    required this.distance,
    this.startName,
    this.endName,
    this.laneName,
    this.stationId,
  });

  final int trafficType;
  final int sectionTime;
  final int distance;
  final String? startName;
  final String? endName;
  final String? laneName;
  final int? stationId;
}

class _MapPoint {
  const _MapPoint({required this.lat, required this.lng});

  final double lat;
  final double lng;
}

class _MapLineSegment {
  const _MapLineSegment({
    required this.trafficType,
    required this.color,
    required this.points,
  });

  final int trafficType;
  final String color;
  final List<_MapPoint> points;
}

class _SegmentMeterPath {
  const _SegmentMeterPath({required this.stepMeters, required this.points});

  final int stepMeters;
  final List<_MapPoint> points;

  int get totalMeters =>
      points.isEmpty ? 0 : (points.length - 1) * stepMeters;
}

class _SegmentMatch {
  const _SegmentMatch({
    required this.segmentIndex,
    required this.nextSegmentIndex,
    required this.progressMeters,
    required this.distanceMeters,
    required this.isWalking,
    required this.nextIsWalking,
  });

  final int segmentIndex;
  final int nextSegmentIndex;
  final int progressMeters;
  final double distanceMeters;
  final bool isWalking;
  final bool nextIsWalking;
}

class _StopTarget {
  const _StopTarget({
    required this.name,
    required this.position,
    required this.segmentIndex,
    required this.trafficType,
    this.stationId,
  });

  final String name;
  final LatLng position;
  final int segmentIndex;
  final int trafficType;
  final int? stationId;
}
