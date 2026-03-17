import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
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

class RouteDetailScreen extends StatefulWidget {
  const RouteDetailScreen({super.key, this.arguments});

  final RouteDetailArguments? arguments;

  @override
  State<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends State<RouteDetailScreen> {
  final RouteApiService _routeApiService = RouteApiService();
  final bool _supportsKakaoMap = !kIsWeb;

  RouteDetailResponse? _routeDetail;
  String? _errorMessage;
  bool _isLoading = true;
  bool _isRouteMapReady = false;
  String _kakaoApiKey = '';
  WebViewController? _routeMapController;
  Timer? _realtimePollingTimer;
  bool _isRealtimeRefreshing = false;
  bool _walkingGeoJsonRequested = false;
  Map<String, dynamic>? _walkingGeoJson;
  final Map<String, List<_MapPoint>> _walkingSegmentPaths = <String, List<_MapPoint>>{};
  final Set<String> _walkingSegmentRequests = <String>{};
  static const List<String> _walkingStrokePalette = <String>[
    '#6B788A',
    '#7E8DA1',
    '#8A97A8',
    '#5F6E82',
  ];

  final Set<int> _expandedSegments = <int>{};
  final Set<int> _loadingRealtimeSegments = <int>{};
  final Map<int, RealtimePanelData> _realtimePanels = <int, RealtimePanelData>{};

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
    super.dispose();
  }

  Future<void> _initializeRouteMap() async {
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
      final walkingDetail = _buildWalkingOnlyDetail(args.selectedRoute);
      setState(() {
        _routeDetail = walkingDetail;
        _isLoading = false;
      });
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

      _loadWalkingGeoJsonForSegments(detail);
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

      final endpoints = _resolveWalkingSegmentEndpoints(detail, i);
      if (endpoints == null) {
        continue;
      }

      final startLat = endpoints.$1;
      final startLng = endpoints.$2;
      final endLat = endpoints.$3;
      final endLng = endpoints.$4;

      final segmentKey = _walkingSegmentKey(startLat, startLng, endLat, endLng);
      if (_walkingSegmentPaths.containsKey(segmentKey) || _walkingSegmentRequests.contains(segmentKey)) {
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
          _syncRouteMap();
        }
      } catch (_) {
      }
    }
  }

  (double, double, double, double)? _resolveWalkingSegmentEndpoints(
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

      if (segment.trafficType == 3) {
        final endpoints = _resolveWalkingSegmentEndpoints(detail, i);
        if (endpoints != null) {
          final segmentKey = _walkingSegmentKey(
            endpoints.$1,
            endpoints.$2,
            endpoints.$3,
            endpoints.$4,
          );
          points = _walkingSegmentPaths[segmentKey] ?? const [];
        }
      }

      if (points.isEmpty) {
        points = _segmentPointsFromDetailSegment(segment);
      }

      points = _dedupeMapPoints(points);
      if (points.isEmpty) {
        continue;
      }

      final walkPaletteIndex = segment.trafficType == 3 ? walkingSegmentIndex++ : -1;
      result.add(
        _MapLineSegment(
          trafficType: segment.trafficType,
          color: _segmentStrokeColor(segment.trafficType, walkPaletteIndex),
          points: points,
        ),
      );
    }

    return result;
  }

  List<_MapPoint> _segmentPointsFromDetailSegment(RouteSegmentDetail segment) {
    final points = <_MapPoint>[];
    if (segment.startY != null && segment.startX != null) {
      points.add(_MapPoint(lat: segment.startY!, lng: segment.startX!));
    }
    for (final station in segment.stations) {
      points.add(_MapPoint(lat: station.y, lng: station.x));
    }
    if (segment.endY != null && segment.endX != null) {
      points.add(_MapPoint(lat: segment.endY!, lng: segment.endX!));
    }
    return points;
  }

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
        final stationId = segment.stationId?.toString();
        if (stationId == null || stationId.isEmpty) {
          data = const RealtimePanelData.empty();
        } else {
          final arrivals = await _routeApiService.searchBusArrival(
            stationId: stationId,
          );
          data = RouteRealtimeAdapter.buildBus(arrivals, laneName: segment.laneName);
        }
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _realtimePanels[index] = data;
      });
    } catch (_) {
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
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildRouteMapCard(),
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
              ],
            ),
          ),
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

                          // Step 기반 내비게이션 활성화(최소 경로: 도보 AR → 도착 화면).
                          // 목적지 좌표가 없는 경우에는 기존 방식(단일 화면)으로 fallback.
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

  Widget _buildRouteMapCard() {
    if (!_supportsKakaoMap || _kakaoApiKey.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      height: 220,
      margin: const EdgeInsets.only(bottom: 16),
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
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: _routeMapController == null
                ? const Center(child: CircularProgressIndicator())
                : WebViewWidget(controller: _routeMapController!),
          ),
          Positioned(
            left: 12,
            top: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.92),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '경로 미리보기',
                style: AppTextStyles.body13Bold.copyWith(color: AppColors.primaryBlue),
              ),
            ),
          ),
        ],
      ),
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

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 34,
            child: Column(
              children: [
                _buildConnector(
                  visible: true,
                  trafficType: segment.trafficType,
                  height: 14,
                ),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _segmentColor(segment.trafficType),
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    _segmentIcon(segment.trafficType),
                    size: 14,
                    color: _segmentColor(segment.trafficType),
                  ),
                ),
                _buildConnector(
                  visible: !isLast,
                  trafficType: segment.trafficType,
                  height: 28,
                ),
              ],
            ),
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
                  color: _segmentColor(segment.trafficType).withOpacity(0.16),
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
                          color: _segmentColor(segment.trafficType).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          _segmentTypeLabel(segment),
                          style: AppTextStyles.body13Bold.copyWith(
                            color: _segmentColor(segment.trafficType),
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
                                  : (realtime?.expandLabel ?? '상세 정보 더보기'),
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
    required double height,
  }) {
    if (!visible) {
      return SizedBox(height: height);
    }

    if (trafficType == 3) {
      return SizedBox(
        height: height,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: List.generate(
            (height / 4).floor().clamp(2, 8),
            (_) => Container(
              width: 3,
              height: 3,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFBBC2CC),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 3,
      height: height,
      decoration: BoxDecoration(
        color: _segmentColor(trafficType),
        borderRadius: BorderRadius.circular(99),
      ),
    );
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

  IconData _segmentIcon(int trafficType) {
    switch (trafficType) {
      case 1:
        return Icons.directions_subway_rounded;
      case 2:
        return Icons.directions_bus_rounded;
      default:
        return Icons.directions_walk_rounded;
    }
  }

  Color _segmentColor(int trafficType) {
    switch (trafficType) {
      case 1:
        return const Color(0xFF18A44A);
      case 2:
        return const Color(0xFFE04F5F);
      default:
        return const Color(0xFF99A1AD);
    }
  }

  String _segmentTypeLabel(_TimelineSegment segment) {
    final trafficType = segment.trafficType;
    final lane = (segment.laneName ?? '').trim();

    if (trafficType == 1) {
      final lineName = _extractSubwayLineName(lane);
      final service = _extractServiceType(lane);
      if (lineName.isNotEmpty && service.isNotEmpty) {
        return '$lineName / $service';
      }
      if (lineName.isNotEmpty) {
        return lineName;
      }
      if (service.isNotEmpty) {
        return '지하철 / $service';
      }
      return '지하철';
    }

    if (trafficType == 2) {
      final service = _extractServiceType(lane);
      if (service.isNotEmpty) {
        return '버스 / $service';
      }
      return '버스';
    }

    return '도보';
  }

  String _extractSubwayLineName(String lane) {
    if (lane.isEmpty) {
      return '';
    }

    final numbered = RegExp(r'(?:[1-9]|1[0-2])호선').firstMatch(lane)?.group(0);
    if (numbered != null) {
      return numbered;
    }

    const knownLines = [
      '경의중앙선',
      '수인분당선',
      '신분당선',
      '공항철도',
      '경춘선',
      '경강선',
      '서해선',
      '우이신설선',
      '신림선',
      '인천 1호선',
      '인천 2호선',
    ];

    for (final line in knownLines) {
      if (lane.contains(line)) {
        return line;
      }
    }

    return '';
  }

  String _extractServiceType(String lane) {
    if (lane.contains('직행')) {
      return '직행';
    }
    if (lane.contains('급행')) {
      return '급행';
    }
    if (lane.contains('특급')) {
      return '특급';
    }
    if (lane.contains('광역')) {
      return '광역';
    }
    if (lane.contains('간선')) {
      return '간선';
    }
    if (lane.contains('지선')) {
      return '지선';
    }
    if (lane.contains('순환')) {
      return '순환';
    }
    if (lane.contains('마을')) {
      return '마을';
    }
    return '';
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
