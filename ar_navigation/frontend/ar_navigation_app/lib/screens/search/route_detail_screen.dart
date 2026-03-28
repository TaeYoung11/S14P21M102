import 'dart:convert';
import 'dart:async';

import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../../router.dart';
import '../home/map/kakao_map_html.dart';
import 'models/route_api_models.dart';
import 'models/route_ui_models.dart';
import 'services/route_api_service.dart';
import 'services/route_realtime_adapter.dart';
import 'services/route_mapping_adapter.dart';
import 'services/route_mapping_loader.dart';
import 'utils/route_colors.dart';

class RouteDetailScreen extends StatefulWidget {
  const RouteDetailScreen({super.key, this.arguments});

  final RouteDetailArguments? arguments;

  @override
  State<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends State<RouteDetailScreen>
    with SingleTickerProviderStateMixin {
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
  bool _isInitialRealtimeLoading = false;
  bool _isRealtimeRefreshing = false;
  final Map<int, List<MapPoint>> _segmentMapPaths = <int, List<MapPoint>>{};
  static const List<String> _walkingStrokePalette = <String>[
    '#0315E8',
    '#0315E8',
    '#0315E8',
  ];

  final Set<int> _expandedSegments = <int>{}; // 경유지 목록 토글
  final Set<int> _expandedArrivals = <int>{}; // 실시간 도착 더보기 토글
  final Set<int> _loadingRealtimeSegments = <int>{};
  final Map<int, RealtimePanelData> _realtimePanels =
      <int, RealtimePanelData>{};
  static const Duration _initialRealtimeLoadTimeout = Duration(seconds: 8);
  bool _isStartingGuidance = false;

  // 방향(나침반) + 현재 위치 동기화 상태
  StreamSubscription<CompassEvent>? _compassSubscription;
  StreamSubscription<Position>? _positionSubscription;
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  ScrollController? _innerScrollController;
  double? _lastHeadingSent;
  final ValueNotifier<double> _headingNotifier = ValueNotifier<double>(0);
  late final AnimationController _headingAnimationController;
  Animation<double>? _headingAnimation;
  double _animatedHeading = 0;
  double? _filteredHeadingSin;
  double? _filteredHeadingCos;
  static const double _headingLowPassAlpha = 0.35;

  RouteDetailArguments? get _args => widget.arguments;

  @override
  void initState() {
    super.initState();
    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    _headingAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onHeadingAnimationTick);
    _headingNotifier.addListener(_onHeadingValueChanged);
    _startCompassTracking();
    _startLocationTracking();

    if (_supportsKakaoMap && _kakaoApiKey.isNotEmpty) {
      _initializeRouteMap();
    }
    _loadRouteDetail();
  }

  @override
  void dispose() {
    _realtimePollingTimer?.cancel();
    _compassSubscription?.cancel();
    _positionSubscription?.cancel();
    _headingNotifier.removeListener(_onHeadingValueChanged);
    _headingNotifier.dispose();
    _headingAnimationController
      ..removeListener(_onHeadingAnimationTick)
      ..dispose();
    _sheetController.dispose();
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
        _syncHeadingToMap();
      },
    );
    controller.addJavaScriptChannel('MapError', onMessageReceived: (_) {});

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
      await _loadRouteMappingPaths(walkingDetail);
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
        _isInitialRealtimeLoading = true;
      });

      await _loadRouteMappingPaths(detail);

      try {
        await _loadRealtimeForDetail(
          detail,
        ).timeout(_initialRealtimeLoadTimeout);
      } catch (_) {
      } finally {
        if (mounted) {
          setState(() {
            _isInitialRealtimeLoading = false;
          });
        }
      }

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
    final args = _args;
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
            // X: 경도(lng), Y: 위도(lat)
            startX: args?.start.lng,
            startY: args?.start.lat,
            endX: args?.destination.lng,
            endY: args?.destination.lat,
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
    // 로딩 중이거나 고정밀 경로 정보를 구성 중이라면(0.3~1초),
    // 직선 폴백이 그려져서 깜빡이는 현상을 방지하기 위해 로드가 끝날 때까지 대기.
    final detail = _routeDetail;
    if (detail != null &&
        _segmentMapPaths.isEmpty &&
        detail.segments.isNotEmpty) {
      return;
    }

    final segmented = _buildSegmentedMapPaths();
    if (segmented.isNotEmpty) {
      try {
        // 경로 상세 화면에서는 '출발/도착' 라벨을 표시하도록 설정
        await _routeMapController!.runJavaScript(
          'window.__setMarkerLabelsVisible(true);',
        );

        final encodedSegments = jsonEncode(
          segmented
              .map(
                (segment) => <String, dynamic>{
                  'trafficType': segment.trafficType,
                  'color': segment.color,
                  'laneName': segment.laneName,
                  'startName': segment.startName,
                  'points': segment.points
                      .map(
                        (point) => <String, double>{
                          'lat': point.lat,
                          'lng': point.lng,
                        },
                      )
                      .toList(),
                },
              )
              .toList(),
        );
        await _routeMapController!.runJavaScript(
          'window.__drawSegmentedRoute($encodedSegments);',
        );
        return;
      } catch (_) {}
    }

    final points = _buildRouteMapPoints();
    if (points.isEmpty) {
      return;
    }

    try {
      final encodedPoints = jsonEncode(
        points
            .map(
              (point) => <String, double>{'lat': point.lat, 'lng': point.lng},
            )
            .toList(),
      );
      await _routeMapController!.runJavaScript(
        'window.__drawRoute($encodedPoints);',
      );
    } catch (_) {}
  }

  Future<void> _loadRouteMappingPaths(RouteDetailResponse detail) async {
    final loader = RouteMappingLoader(api: _routeApiService);

    try {
      final updatedSegments = await loader.loadDetailedSegments(
        detail,
        start: _args?.start,
        destination: _args?.destination,
      );

      if (mounted) {
        setState(() {
          _routeDetail = detail.copyWith(segments: updatedSegments);
          // 맵 동기화를 위한 폴백 필드 업데이트
          for (var i = 0; i < updatedSegments.length; i++) {
            if (updatedSegments[i].pathPoints != null &&
                updatedSegments[i].pathPoints!.isNotEmpty) {
              _segmentMapPaths[i] = updatedSegments[i].pathPoints!;
            }
          }
          _syncRouteMap();
        });
      }
    } catch (e) {
      debugPrint('[RouteDetail] _loadRouteMappingPaths 에러: $e');
    }
  }

  List<_MapLineSegment> _buildSegmentedMapPaths() {
    final detail = _routeDetail;
    if (detail == null) return const [];

    final result = <_MapLineSegment>[];
    var walkingSegmentIndex = 0;

    for (var i = 0; i < detail.segments.length; i++) {
      final segment = detail.segments[i];
      final points =
          _segmentMapPaths[i] ??
          RouteMappingAdapter.extractFromSegmentNodes(segment);

      if (points.isEmpty) continue;

      final walkPaletteIndex = segment.trafficType == 3
          ? walkingSegmentIndex++
          : -1;
      final segmentColor = _segmentStrokeColor(segment, walkPaletteIndex);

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
            laneName: segment.laneName,
            startName: segment.startName,
            points: split
                .map((p) => _MapPoint(lat: p.lat, lng: p.lng))
                .toList(),
          ),
        );
      }
    }

    return result;
  }

  List<List<MapPoint>> _splitSegmentPointsByGap(
    List<MapPoint> points, {
    required int trafficType,
    required int segmentDistanceMeters,
  }) {
    if (points.length < 2) {
      return <List<MapPoint>>[points];
    }

    if (trafficType == 3) {
      // 도보는 이미 도로 기반 GeoJSON 경로를 쓰므로 분할하지 않는다.
      return <List<MapPoint>>[points];
    }

    final avgGap = segmentDistanceMeters > 0
        ? segmentDistanceMeters / (points.length - 1)
        : 0.0;
    final thresholdMeters = avgGap > 0
        ? (avgGap * 4).clamp(1800, 8000).toDouble()
        : 3000.0;

    final chunks = <List<MapPoint>>[];
    var current = <MapPoint>[points.first];

    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final next = points[i];
      final gap = RouteMappingAdapter.distanceMeters(prev, next);

      if (gap > thresholdMeters && current.length >= 2) {
        chunks.add(current);
        current = <MapPoint>[next];
      } else {
        current.add(next);
      }
    }

    if (current.length >= 2) {
      chunks.add(current);
    }

    return chunks.isEmpty ? <List<MapPoint>>[points] : chunks;
  }

  String _segmentStrokeColor(RouteSegmentDetail segment, int walkIndex) {
    if (segment.trafficType == 3) {
      if (walkIndex < 0) {
        return _walkingStrokePalette.first;
      }
      return _walkingStrokePalette[walkIndex % _walkingStrokePalette.length];
    }

    // RouteColors를 통해 노선/버스 타입별 색상을 가져온다.
    final color = RouteColors.getColor(segment.trafficType, segment.laneName);
    return '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
  }

  List<_MapPoint> _buildRouteMapPoints() {
    final points = <_MapPoint>[];

    for (final segmentPoints in _segmentMapPaths.values) {
      points.addAll(
        segmentPoints.map((p) => _MapPoint(lat: p.lat, lng: p.lng)),
      );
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
      final futures = <Future<void>>[];
      for (var index = 0; index < detail.segments.length; index++) {
        final segment = detail.segments[index];
        if (segment.trafficType != 1 && segment.trafficType != 2) {
          continue;
        }
        futures.add(_loadRealtimeForSegment(index, segment));
      }
      if (futures.isNotEmpty) {
        await Future.wait(futures);
        _syncBusLocationsToMap(detail);
      }
    } finally {
      _isRealtimeRefreshing = false;
    }
  }

  Future<void> _syncBusLocationsToMap(RouteDetailResponse detail) async {
    if (!_isRouteMapReady || _routeMapController == null) return;

    final busSegments = detail.segments
        .where((s) => s.trafficType == 2 && s.busId != null)
        .toList();
    if (busSegments.isEmpty) return;

    final allLocations = <Map<String, dynamic>>[];
    for (final segment in busSegments) {
      if (segment.busId == null) continue;
      try {
        final locations = await _routeApiService.searchBusLocation(
          busId: segment.busId.toString(),
        );
        allLocations.addAll(locations);
      } catch (e) {
        debugPrint('[RouteDetail] 버스 위치 조회 실패: $e');
      }
    }

    if (mounted) {
      if (allLocations.isNotEmpty) {
        final encoded = jsonEncode(allLocations);
        await _routeMapController!.runJavaScript(
          'window.__drawBusLocations($encoded);',
        );
      } else {
        // 데이터가 없으면 기존 버스 마커 제거를 위해 빈 리스트 전달
        await _routeMapController!.runJavaScript(
          'window.__drawBusLocations([]);',
        );
      }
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

  List<MapEntry<String, String?>> _buildBusStationCandidates(
    RouteSegmentDetail segment,
  ) {
    final candidates = <MapEntry<String, String?>>[];
    final seen = <String>{};

    void addCandidate(int? stationId, String? localStationId) {
      if (stationId == null || stationId == 0) return;
      final stationValue = stationId.toString();
      final localValue = localStationId?.trim();
      final dedupeKey = '$stationValue|${localValue ?? ''}';
      if (seen.add(dedupeKey)) {
        candidates.add(MapEntry(stationValue, localValue));
      }
    }

    // 1. 세그먼트의 시작 정류장 정보가 있다면 최우선
    addCandidate(segment.stationId, segment.localStationId);

    // 2. stations 리스트에서 시작 정류장 이름과 일치하는 항목 검색 (백엔드 매칭 오류 대비)
    final startName = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );
    if (startName.isNotEmpty) {
      for (final station in segment.stations) {
        if (RouteRealtimeAdapter.normalizeStationName(station.name) ==
            startName) {
          addCandidate(station.stationId, station.localStationId);
          break; // 가장 먼저 매칭되는 하나만 추가
        }
      }
    }

    // 3. (옵션) 만약 아무 매칭이 없으면 첫 번째 정류장 시도
    if (candidates.isEmpty && segment.stations.isNotEmpty) {
      final first = segment.stations.first;
      addCandidate(first.stationId, first.localStationId);
    }

    return candidates;
  }

  Future<RealtimePanelData> _resolveBusRealtimeData(
    RouteSegmentDetail segment,
  ) async {
    final stationCandidates = _buildBusStationCandidates(segment);
    final fallbackLocalStationId = _resolveLocalStationId(segment);
    final localRouteId = _resolveLocalRouteId(segment);

    if (kDebugMode) {
      debugPrint(
        '[BUS-RT] start lane=${segment.laneName} busId=${segment.busId} localRouteId=${localRouteId ?? '-'} localStationId=${fallbackLocalStationId ?? '-'} stationPairs=${stationCandidates.map((entry) => '${entry.key}:${entry.value ?? '-'}').join('|')}',
      );
    }

    if (stationCandidates.isEmpty) {
      if (kDebugMode) {
        debugPrint(
          '[BUS-RT] skip lane=${segment.laneName} reason=missing_station_id',
        );
      }
      return const RealtimePanelData.empty();
    }

    for (final candidate in stationCandidates) {
      final stationId = candidate.key;
      final localStationId = candidate.value ?? fallbackLocalStationId;
      final arrivals = await _routeApiService.searchBusArrival(
        stationId: stationId,
        localStationId: localStationId,
        localRouteId: localRouteId,
      );

      final panel = RouteRealtimeAdapter.buildBus(
        arrivals,
        laneName: segment.laneName,
      );

      if (kDebugMode) {
        final arrivalIds = panel.details
            .map((d) {
              final parts = d.split('@@');
              return parts.isNotEmpty ? parts.first : '-';
            })
            .join('|');

        debugPrint(
          '[BUS-RT] lane=${segment.laneName} stationId=$stationId count=${arrivals.length} matched=${panel.headline.isNotEmpty} details=$arrivalIds',
        );
        debugPrint('[BUS-RT] Raw Arrival Data: ${jsonEncode(arrivals)}');
      }

      if (panel.headline.isNotEmpty || panel.message != null) {
        return panel;
      }
    }

    return const RealtimePanelData.empty();
  }

  String? _resolveLocalStationId(RouteSegmentDetail segment) {
    final fromSegment = segment.localStationId?.trim();
    if (fromSegment != null && fromSegment.isNotEmpty) {
      return fromSegment;
    }

    final normalizedStart = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );

    for (final station in segment.stations) {
      if (RouteRealtimeAdapter.normalizeStationName(station.name) !=
          normalizedStart) {
        continue;
      }
      final candidate = station.localStationId?.trim();
      if (candidate != null && candidate.isNotEmpty) {
        return candidate;
      }
    }

    for (final station in segment.stations) {
      final candidate = station.localStationId?.trim();
      if (candidate != null && candidate.isNotEmpty) {
        return candidate;
      }
    }

    return null;
  }

  String? _resolveLocalRouteId(RouteSegmentDetail segment) {
    final candidate = segment.busLocalId?.trim();
    if (candidate == null || candidate.isEmpty) {
      return null;
    }
    return candidate;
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
        final stationCandidates =
            RouteRealtimeAdapter.buildSubwayStationCandidates(segment);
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
            data = RouteRealtimeAdapter.buildSubwayFromArrival(
              arrivals,
              targetStationNames: RouteRealtimeAdapter.buildFutureStationNames(
                segment,
                selectedStation,
              ),
            );
          } else {
            final lineCandidates =
                RouteRealtimeAdapter.buildSubwayLineCandidates(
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
      if (mounted) {
        setState(() {
          _loadingRealtimeSegments.remove(index);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final args = _args;
    final selectedRoute = args?.selectedRoute;
    // final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('경로 상세', style: AppTextStyles.title20Bold),
        backgroundColor: Colors.white.withValues(alpha: 0.9),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: Center(
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF64748B).withValues(alpha: 0.12),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A), size: 22),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          // 1. Full-screen map background
          Positioned.fill(child: _buildFullScreenMap()),

          // 2. Draggable Bottom Sheet for route details
          DraggableScrollableSheet(
            controller: _sheetController,
            initialChildSize: 0.45,
            minChildSize: 0.2,
            maxChildSize: 0.9,
            snap: true,
            builder: (context, scrollController) {
              _innerScrollController = scrollController;
              return Container(
                decoration: BoxDecoration(
                  color: AppColors.scaffoldBg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF64748B).withValues(alpha: 0.10),
                      blurRadius: 20,
                      offset: const Offset(0, -4),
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
                          margin: const EdgeInsets.only(top: 14, bottom: 14),
                          width: 52,
                          height: 5,
                          decoration: BoxDecoration(
                            color: AppColors.mutedLight,
                            borderRadius: BorderRadius.circular(99),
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
                          if (_isLoading || _isInitialRealtimeLoading)
                            Padding(
                              padding: const EdgeInsets.only(top: 40),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CircularProgressIndicator(
                                      color: AppColors.primary,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      _isLoading
                                          ? '경로를 불러오는 중입니다.'
                                          : '실시간 정보를 불러오는 중입니다.',
                                      style: AppTextStyles.muted14.copyWith(fontSize: 15),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (_errorMessage != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 24),
                              child: Center(
                                child: Text(
                                  _errorMessage!,
                                  style: AppTextStyles.muted14.copyWith(fontSize: 15),
                                ),
                              ),
                            )
                          else
                            _buildVerticalTimeline(args),
                          const SizedBox(height: 32),
                        ]),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF64748B).withValues(alpha: 0.08),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: (args == null || _isStartingGuidance)
                    ? null
                    : AppGradients.primary,
                color: (args == null || _isStartingGuidance) ? AppColors.mutedLight : null,
                borderRadius: BorderRadius.circular(20),
                boxShadow: (args == null || _isStartingGuidance)
                    ? []
                    : [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.3),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
              ),
              child: ElevatedButton(
                onPressed: (args == null || _isStartingGuidance)
                    ? null
                    : () async {
                        setState(() => _isStartingGuidance = true);
                        try {
                          final routeManager = RouteManager.instance;
                          final destination = args.destination;
                          var routeDetail = _routeDetail;
                          if (routeDetail == null || routeDetail.segments.any(
                            (s) => s.pathPoints == null || s.pathPoints!.isEmpty,
                          )) {
                            await _loadRouteDetail();
                            if (!mounted) return;
                            routeDetail = _routeDetail;
                          }

                          if (routeDetail != null &&
                              routeDetail.segments.isNotEmpty) {
                            final steps = RouteMappingAdapter.buildRouteSteps(
                              routeDetail.segments,
                              destinationName: destination.name,
                            );
                            routeManager.startJourney(
                              steps,
                              routeDetail.segments,
                              replace: false,
                            );
                          } else {
                            // 폴백
                            Navigator.pushNamed(
                              this.context,
                              Routes.outdoorAr,
                              arguments: destination.name,
                            );
                          }
                        } finally {
                          if (mounted) {
                            setState(() => _isStartingGuidance = false);
                          }
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  disabledBackgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  minimumSize: const Size(double.infinity, 60),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  elevation: 0,
                ),
                child: _isStartingGuidance
                    ? const SizedBox(
                        height: 26,
                        width: 26,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.view_in_ar, color: Colors.white, size: 26),
                          SizedBox(width: 8),
                          Text(
                            'AR 안내 시작',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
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

  Widget _buildSummaryCard(
    RoutePathSummary route,
    RouteDetailResponse? detail,
  ) {
    final totalTime = detail?.totalTime ?? route.totalTime;
    final totalFare = detail?.totalFare ?? route.totalFare;
    final now = DateTime.now();
    final departHour = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final departMinute = now.minute.toString().padLeft(2, '0');
    final departPeriod = now.hour < 12 ? '오전' : '오후';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(22),
      decoration: AppDecorations.cardElevated(radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              gradient: AppGradients.primary,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              '최적 경로',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '시간 $totalTime분',
            style: AppTextStyles.title24Bold,
          ),
          const SizedBox(height: 8),
          Text(
            '$departPeriod $departHour:$departMinute 출발 · ${_buildArrivalText(totalTime)}',
            style: AppTextStyles.body15Bold.copyWith(fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            '요금 ${_formatFare(totalFare)} · 도보 ${detail?.totalWalk ?? route.totalWalk}m',
            style: AppTextStyles.muted14,
          ),
        ],
      ),
    );
  }

  Widget _buildVerticalTimeline(RouteDetailArguments? args) {
    if (args == null) return const SizedBox.shrink();

    final nonNullArgs = args;
    final startName = nonNullArgs.start.name;
    final destinationName = nonNullArgs.destination.name;

    final segments = _routeDetail != null
        ? _routeDetail!.segments.asMap().entries.map((entry) {
            final index = entry.key;
            final segment = entry.value;

            // 정류장 ID 보정 (서울 arsId 우선순위 적용 및 환승 지점 간 ID 공유)
            String? resolvedArsId = segment.arsId;
            if (resolvedArsId == null && segment.stations.isNotEmpty) {
              resolvedArsId = segment.stations.first.arsId;
            }
            // 환승 지점 보정: 이전 세그먼트의 하차 정류장과 현재 승차 정류장 명칭이 같으면 서울 ID 차용
            if (resolvedArsId == null && index > 0) {
              final prev = _routeDetail!.segments[index - 1];
              final prevName = RouteRealtimeAdapter.normalizeStationName(
                prev.endName,
              );
              final currentName = RouteRealtimeAdapter.normalizeStationName(
                segment.startName,
              );
              if (prevName == currentName && prevName.isNotEmpty) {
                resolvedArsId = prev.stations.isNotEmpty
                    ? prev.stations.last.arsId
                    : null;
              }
            }

            String? resolvedEndArsId = segment.stations.isNotEmpty
                ? segment.stations.last.arsId
                : null;
            // 다음 세그먼트의 승차 정류장 명칭이 같으면 거기서 서울 ID를 가져와 채움
            if (resolvedEndArsId == null &&
                index < _routeDetail!.segments.length - 1) {
              final next = _routeDetail!.segments[index + 1];
              final nextName = RouteRealtimeAdapter.normalizeStationName(
                next.startName,
              );
              final currentEndName = RouteRealtimeAdapter.normalizeStationName(
                segment.endName,
              );
              if (nextName == currentEndName && nextName.isNotEmpty) {
                resolvedEndArsId = next.arsId;
                if (resolvedEndArsId == null && next.stations.isNotEmpty) {
                  resolvedEndArsId = next.stations.first.arsId;
                }
              }
            }

            // 폴백용 로컬 ID (서울 ID가 없을 때만 사용됨)
            String? resolvedLocalId = segment.localStationId;
            if (resolvedLocalId == null && segment.stations.isNotEmpty) {
              resolvedLocalId = segment.stations.first.localStationId;
            }

            String? resolvedEndLocalId;
            if (segment.stations.isNotEmpty) {
              resolvedEndLocalId = segment.stations.last.localStationId;
            }

            // 환승 여부 판단
            bool isTransfer = false;
            if (segment.trafficType == 3 &&
                index > 0 &&
                index < _routeDetail!.segments.length - 1) {
              final prev = _routeDetail!.segments[index - 1].trafficType;
              final next = _routeDetail!.segments[index + 1].trafficType;
              if ((prev == 1 || prev == 2) && (next == 1 || next == 2)) {
                isTransfer = true;
              }
            }

            // 출구 정보 분석
            String? displayExitName;
            if (segment.trafficType == 3) {
              if (index == 0 && _routeDetail!.segments.length > 1) {
                final next = _routeDetail!.segments[index + 1];
                if (next.trafficType == 1 &&
                    (next.startExitNo ?? '').isNotEmpty) {
                  displayExitName = next.startExitNo;
                }
              } else if (index > 0) {
                final prev = _routeDetail!.segments[index - 1];
                if (prev.trafficType == 1 &&
                    (prev.endExitNo ?? '').isNotEmpty) {
                  displayExitName = prev.endExitNo;
                }
              }
              if ((segment.startExitNo ?? '').isNotEmpty) {
                displayExitName = segment.startExitNo;
              }
            } else {
              displayExitName = segment.startExitNo;
            }

            return _TimelineSegment(
              trafficType: segment.trafficType,
              sectionTime: segment.sectionTime,
              distance: segment.distance,
              startName: segment.startName,
              endName: segment.endName,
              laneName: segment.laneName,
              stationId: segment.stationId,
              localStationId: resolvedLocalId,
              arsId: resolvedArsId,
              endLocalStationId: resolvedEndLocalId,
              endArsId: resolvedEndArsId,
              stations: segment.stations,
              startX: segment.startX,
              startY: segment.startY,
              endX: segment.endX,
              endY: segment.endY,
              startExitNo: segment.startExitNo,
              endExitNo: segment.endExitNo,
              isTransfer: isTransfer,
              displayExitName: displayExitName,
            );
          }).toList()
        : (nonNullArgs.selectedRoute.segments.asMap().entries).map((entry) {
            final segment = entry.value;
            return _TimelineSegment(
              trafficType: segment.trafficType,
              sectionTime: segment.sectionTime,
              distance: segment.distance,
              startName: segment.startName,
              endName: segment.endName,
              laneName: segment.laneName,
              startX: segment.startX,
              startY: segment.startY,
              endX: segment.endX,
              endY: segment.endY,
              startExitNo: segment.startExitNo,
              endExitNo: segment.endExitNo,
            );
          }).toList();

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
            lat: nonNullArgs.start.lat,
            lng: nonNullArgs.start.lng,
          ),
          for (var index = 0; index < segments.length; index++)
            _buildSegmentCard(
              index,
              segments[index],
              isLast: index == segments.length - 1,
            ),
          _buildNodeHeader(
            icon: Icons.flag_rounded,
            color: const Color(0xFFE04F5F),
            title: '도착',
            subtitle: destinationName,
            isFirst: false,
            isLast: true,
            trafficType: 3,
            lat: nonNullArgs.destination.lat,
            lng: nonNullArgs.destination.lng,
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
    double? lat,
    double? lng,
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
              child: InkWell(
                onTap: (lat != null && lng != null)
                    ? () {
                        _sheetController.animateTo(
                          0.2,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOut,
                        );
                        _innerScrollController?.animateTo(
                          0.0,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOut,
                        );
                        _routeMapController?.runJavaScript(
                          'window.__moveTo($lat, $lng, 3);',
                        );
                      }
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(title, style: AppTextStyles.body15Bold),
                        if (lat != null && lng != null) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.location_on_outlined,
                            size: 14,
                            color: Colors.black38,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTextStyles.muted13),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentCard(
    int index,
    _TimelineSegment segment, {
    required bool isLast,
  }) {
    final realtime = _realtimePanels[index];
    final isExpanded = _expandedSegments.contains(index);
    final segmentColor = RouteColors.getColor(
      segment.trafficType,
      segment.laneName ?? segment.startName,
    );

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
              margin: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Boarding Stop Info (Only for transit)
                  if (segment.trafficType == 1 || segment.trafficType == 2) ...[
                    _buildStopHeader(
                      name: _formatStationName(
                        segment.startName ?? '승차 정류장',
                        segment.trafficType,
                      ),
                      id: segment.arsId ?? segment.localStationId,
                      type: '승차',
                      isAlighting: false,
                      x: segment.startX,
                      y: segment.startY,
                      exitName: segment.startExitNo,
                      infoText: segment.trafficType == 1
                          ? '빠른 하차 ${_quickExitHint(segment.endName)}'
                          : null,
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 2. Segment Content Box (Real-time and Details)
                  if (segment.trafficType != 3) ...[
                    if (_loadingRealtimeSegments.contains(index))
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 4),
                        child: Text(
                          '실시간 정보를 불러오는 중...',
                          style: AppTextStyles.muted13.copyWith(fontSize: 12),
                        ),
                      ),
                    _buildRealtimeArrivalCard(
                      realtime ?? const RealtimePanelData.empty(),
                      segmentColor,
                      trafficType: segment.trafficType,
                      segmentIndex: index,
                    ),
                  ] else
                    _buildWalkingInfo(segment),

                  // 3. Intermediate Stops (Collapsible)
                  if (segment.trafficType != 3 &&
                      segment.stations.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _buildIntermediateStopsRow(index, segment, isExpanded),
                    if (isExpanded)
                      _buildIntermediateStopsList(
                        segment.stations,
                        segmentColor,
                      ),
                  ],

                  // 4. Alighting Stop Info (Only for transit)
                  if (segment.trafficType == 1 || segment.trafficType == 2) ...[
                    const SizedBox(height: 16),
                    _buildStopHeader(
                      name: _formatStationName(
                        segment.endName ?? '하차 정류장',
                        segment.trafficType,
                      ),
                      id: segment.endArsId ?? segment.endLocalStationId,
                      type: '하차',
                      isAlighting: true,
                      x: segment.endX,
                      y: segment.endY,
                      exitName: segment.endExitNo,
                      infoText: segment.trafficType == 1
                          ? '내리는 문 ${_doorSideHint(segment.endName)}'
                          : null,
                    ),
                  ],

                  // 5. Micro Copy (Tip) - Only for non-subway
                  if (segment.trafficType != 1) ...[
                    const SizedBox(height: 16),
                    _buildMicroCopy(segment),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStopHeader({
    required String name,
    String? id,
    required String type,
    required bool isAlighting,
    double? x,
    double? y,
    String? exitName,
    String? infoText,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    name,
                    style: AppTextStyles.body15Bold.copyWith(fontSize: 18),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    type,
                    style: AppTextStyles.muted13.copyWith(fontSize: 14),
                  ),
                ],
              ),
              if (infoText != null && infoText.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                  child: Text(
                    infoText,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF4B5563),
                    ),
                  ),
                ),
              if (id != null && id.isNotEmpty && _isPhysicalStopId(id))
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    id,
                    style: AppTextStyles.muted13.copyWith(
                      fontSize: 14,
                      color: AppColors.primaryBlue.withValues(alpha: 0.8),
                    ),
                  ),
                ),
            ],
          ),
        ),
        InkWell(
          onTap: (x != null && y != null)
              ? () {
                  _sheetController.animateTo(
                    0.2,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                  _innerScrollController?.animateTo(
                    0.0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                  _routeMapController?.runJavaScript(
                    'window.__moveTo($y, $x, 3);',
                  );
                }
              : null,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.05),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.location_on_outlined,
              size: 20,
              color: (x != null && y != null)
                  ? AppColors.primaryBlue
                  : Colors.black26,
            ),
          ),
        ),
      ],
    );
  }

  /// arsId 형식인지 확인 (사용자에게 보여주는 정류장 번호: 숫자 6자리 이하)
  bool _isPhysicalStopId(String id) {
    final numeric = RegExp(r'^\d+$');
    if (!numeric.hasMatch(id)) return false;
    return id.length <= 9;
  }

  Widget _buildWalkingInfo(_TimelineSegment segment) {
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8EAF0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(
            Icons.directions_walk_rounded,
            size: 20,
            color: Color(0xFF4B5563),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              children: [
                if (segment.displayExitName != null &&
                    segment.displayExitName!.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryBlue,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      segment.displayExitName!.replaceAll('출구', '').trim(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    '번 출구',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryBlue,
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else if (segment.isTransfer) ...[
                  const Text(
                    '환승 도보 ',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryBlue,
                    ),
                  ),
                ],
                Text(
                  '${segment.distance}m · ${segment.sectionTime}분',
                  style: AppTextStyles.muted13.copyWith(
                    fontSize: 15,
                    color: const Color(0xFF1A1A2E),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIntermediateStopsRow(
    int index,
    _TimelineSegment segment,
    bool isExpanded,
  ) {
    final stopCount = segment.stations.isNotEmpty
        ? segment.stations.length - 1
        : 0;
    final time = segment.sectionTime;
    final hasIntermediate = segment.stations.length > 2;

    return InkWell(
      onTap: hasIntermediate
          ? () {
              setState(() {
                if (isExpanded) {
                  _expandedSegments.remove(index);
                } else {
                  _expandedSegments.add(index);
                }
              });
            }
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Text(
              '$stopCount개 정류장 이동 · $time분',
              style: AppTextStyles.muted13.copyWith(fontSize: 14),
            ),
            if (hasIntermediate) ...[
              const SizedBox(width: 4),
              Icon(
                isExpanded
                    ? Icons.keyboard_arrow_up
                    : Icons.keyboard_arrow_down,
                size: 18,
                color: Colors.black45,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildIntermediateStopsList(
    List<RouteStation> stations,
    Color segmentColor,
  ) {
    // 경유 정류장 목록은 승차 역을 제외하고 그 이후의 모든 역(하차 역 포함)을 표시한다.
    // 이는 'n개 정류장 이동'이라는 문구와 실제 표시되는 목록의 개수를 일치시키기 위함입니다.
    final displayStations = stations.length > 1
        ? stations.sublist(1)
        : <RouteStation>[];
    if (displayStations.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 8, left: 4),
      padding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: segmentColor.withValues(alpha: 0.3),
            width: 2,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: displayStations.map((station) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Text(
                  station.name,
                  style: AppTextStyles.muted13.copyWith(color: Colors.black87),
                ),
                if (station.arsId != null && station.arsId!.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(
                    station.arsId!,
                    style: AppTextStyles.muted13.copyWith(
                      fontSize: 11,
                      color: AppColors.primaryBlue.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ],
            ),
          );
        }).toList(),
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
                border: Border.all(color: color, width: 2),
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
      final String minStr = realtime.minutes != null ? '${realtime.minutes}분' : '';
      final String stopStr = realtime.stops != null ? '${realtime.stops}정거장 전' : '';
      final String connector = (minStr.isNotEmpty && stopStr.isNotEmpty) ? ' · ' : '';

      return RichText(
        text: TextSpan(
          style: AppTextStyles.body15Bold.copyWith(color: Colors.black87),
          children: [
            TextSpan(
              text: '$minStr$connector$stopStr',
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
      style: AppTextStyles.body15Bold.copyWith(color: const Color(0xFFD64545)),
    );
  }

  Widget _buildRealtimeArrivalCard(
    RealtimePanelData realtime,
    Color segmentColor, {
    int trafficType = 2,
    int segmentIndex = -1,
  }) {
    final isBus = trafficType == 2;
    final isEmptyBus = isBus && realtime.details.isEmpty;
    final isEmptySubway =
        !isBus && realtime.headline.isEmpty && realtime.message == null;

    // 버스: 정보 없음 플레이스홀더 카드 표시
    if (isEmptyBus || isEmptySubway) {
      return Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE8EAF0)),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: Colors.grey.shade400),
            const SizedBox(width: 8),
            Text(
              '노선 정보 없음',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
            ),
          ],
        ),
      );
    }

    final isExpanded = _expandedArrivals.contains(segmentIndex);
    final hasDetails = realtime.details.isNotEmpty;
    final label = isBus ? '버스 도착 정보 더보기' : '지하철 도착 정보 더보기';

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8EAF0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasDetails) ...[
            ...(isExpanded ? realtime.details : realtime.details.take(2)).map((
              rawDetail,
            ) {
              final isBus = trafficType == 2;

              if (isBus) {
                final parts = rawDetail.split('@@');
                final fullRoute = parts.isNotEmpty ? parts[0] : rawDetail;
                String statusText = parts.length > 1 ? parts[1] : '';
                final congestion = parts.length > 2 ? parts[2] : '';

                // statusText 정리
                statusText = statusText.replaceAll('정거장 ', '정거장 · ');

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: segmentColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          fullRoute.replaceAll(' ', ''),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          statusText,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1A1A2E),
                          ),
                        ),
                      ),
                      if (congestion.isNotEmpty)
                        () {
                          final isLow = congestion.contains('여유');
                          final isMid = congestion.contains('보통');
                          final isHigh = congestion.contains('혼잡');

                          final bgColor = isLow
                              ? const Color(0xFFE6F4EA)
                              : (isMid
                                    ? const Color(0xFFE8F0FE)
                                    : (isHigh
                                          ? const Color(0xFFFCE8E6)
                                          : const Color(0xFFF0F2F5)));
                          final textColor = isLow
                              ? const Color(0xFF1E8E3E)
                              : (isMid
                                    ? const Color(0xFF1A73E8)
                                    : (isHigh
                                          ? const Color(0xFFD93025)
                                          : const Color(0xFF6B7280)));

                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              congestion,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: textColor,
                              ),
                            ),
                          );
                        }(),
                    ],
                  ),
                );
              } else {
                // Subway
                final isHighlight =
                    rawDetail.contains('곧 도착') ||
                    rawDetail.contains('도착') ||
                    rawDetail.contains('진입') ||
                    rawDetail.contains('당역');

                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.subway,
                        size: 16,
                        color: Color(0xFF99A1AD),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          rawDetail.replaceAll(' / ', ' · '),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isHighlight
                                ? const Color(0xFFD64545)
                                : const Color(0xFF1A1A2E),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }
            }),
            // 더보기 버튼
            if (realtime.details.length > 2) ...[
              const Divider(height: 1, color: Color(0xFFF0F2F5)),
              const SizedBox(height: 10),
              InkWell(
                onTap: segmentIndex >= 0
                    ? () {
                        setState(() {
                          if (isExpanded) {
                            _expandedArrivals.remove(segmentIndex);
                          } else {
                            _expandedArrivals.add(segmentIndex);
                          }
                        });
                      }
                    : null,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      isExpanded ? '닫기' : label,
                      style: const TextStyle(
                        color: Color(0xFF4A90D9),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_right,
                      size: 16,
                      color: const Color(0xFF4A90D9),
                    ),
                  ],
                ),
              ),
            ],
          ] else ...[
            // 상세 없을 때: 헤드라인만
            _buildRealtimeHeadline(realtime),
            if ((realtime.extraInfo ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                realtime.extraInfo!,
                style: AppTextStyles.muted13.copyWith(fontSize: 12),
              ),
            ],
          ],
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
          const Icon(
            Icons.lightbulb_outline_rounded,
            size: 16,
            color: Color(0xFF6B7280),
          ),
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
        dottedConnector = SizedBox(
          height: resolvedHeight,
          child: dottedConnector,
        );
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

  double _normalizeHeading(double value) {
    final normalized = value % 360;
    return normalized < 0 ? normalized + 360 : normalized;
  }

  double _interpolateShortestPath(double from, double to) {
    final delta = ((to - from + 540) % 360) - 180;
    return from + delta;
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

  void _onHeadingAnimationTick() {
    final animated = _headingAnimation?.value;
    if (animated == null) {
      return;
    }
    final normalized = _normalizeHeading(animated);
    _animatedHeading = normalized;
    _headingNotifier.value = normalized;
  }

  void _animateHeadingTo(double targetHeading) {
    final begin = _animatedHeading;
    final end = _interpolateShortestPath(begin, targetHeading);

    _headingAnimation = Tween<double>(begin: begin, end: end).animate(
      CurvedAnimation(
        parent: _headingAnimationController,
        curve: Curves.linear,
      ),
    );

    _headingAnimationController
      ..stop()
      ..reset()
      ..forward();
  }

  void _onHeadingValueChanged() {
    _syncHeadingToMapWith(_headingNotifier.value);
  }

  void _startCompassTracking() {
    final stream = FlutterCompass.events;
    if (stream == null) {
      return;
    }

    _compassSubscription = stream.listen((event) {
      final heading = event.heading;
      if (heading == null) {
        return;
      }

      final normalizedRaw = _normalizeHeading(heading);
      final filtered = _applyHeadingLowPass(normalizedRaw);
      _animateHeadingTo(filtered);
    });
  }

  void _startLocationTracking() {
    _positionSubscription =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 3, // 3미터 이동 시마다 위치 갱신
          ),
        ).listen((position) {
          if (!mounted) return;
          _syncLocationToMap(position);
        });
  }

  Future<void> _syncHeadingToMap() async {
    await _syncHeadingToMapWith(_headingNotifier.value);
  }

  Future<void> _syncHeadingToMapWith(double heading) async {
    if (!_isRouteMapReady || _routeMapController == null) {
      return;
    }

    if (_lastHeadingSent != null) {
      final diff = (heading - _lastHeadingSent!).abs();
      final wrappedDiff = diff > 180 ? 360 - diff : diff;
      if (wrappedDiff < 0.25) {
        return;
      }
    }

    try {
      _lastHeadingSent = heading;
      await _routeMapController!.runJavaScript(
        'window.__setHeading($heading);',
      );
    } catch (_) {}
  }

  Future<void> _syncLocationToMap(Position position) async {
    if (!_isRouteMapReady || _routeMapController == null) {
      return;
    }
    try {
      await _routeMapController!.runJavaScript(
        'window.__updateMyLocation(${position.latitude}, ${position.longitude});',
      );
    } catch (_) {}
  }

  String _doorSideHint(String? baseText) {
    if (baseText == null) return '오른쪽';
    final seed = baseText.runes.fold<int>(1, (sum, code) => sum * 31 + code);
    return seed.isEven ? '오른쪽' : '왼쪽';
  }

  String _formatStationName(String name, int trafficType) {
    if (trafficType != 1) return name;
    if (name.endsWith('역')) return name;
    // . 이 포함된 경우 (예: 강남. 신분당) 처리
    final cleanName = name.split('.')[0].trim();
    if (cleanName.endsWith('역')) return cleanName;
    return '$cleanName역';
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
    this.localStationId,
    this.arsId,
    this.endLocalStationId,
    this.endArsId,
    this.stations = const [],
    this.startX,
    this.startY,
    this.endX,
    this.endY,
    this.startExitNo,
    this.endExitNo,
    this.isTransfer = false,
    this.displayExitName,
  });

  final int trafficType;
  final int sectionTime;
  final int distance;
  final String? startName;
  final String? endName;
  final String? laneName;
  final int? stationId;
  final String? localStationId;
  final String? arsId;
  final String? endLocalStationId;
  final String? endArsId;
  final List<RouteStation> stations;
  final double? startX;
  final double? startY;
  final double? endX;
  final double? endY;
  final String? startExitNo;
  final String? endExitNo;
  final bool isTransfer;
  final String? displayExitName;
}

class _MapPoint {
  const _MapPoint({required this.lat, required this.lng});

  final double lat;
  final double lng;

  Map<String, double> toJson() => {'lat': lat, 'lng': lng};
}

class _MapLineSegment {
  const _MapLineSegment({
    required this.trafficType,
    required this.color,
    required this.points,
    this.laneName,
    this.startName,
  });

  final int trafficType;
  final String color;
  final List<_MapPoint> points;
  final String? laneName;
  final String? startName;

  Map<String, dynamic> toJson() => {
    'trafficType': trafficType,
    'color': color,
    'points': points,
    'laneName': laneName,
    'startName': startName,
  };
}
