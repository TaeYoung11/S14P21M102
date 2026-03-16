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
import 'utils/route_colors.dart';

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

  Future<void> _syncRouteMap() async {
    if (!_isRouteMapReady || _routeMapController == null) {
      return;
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

  List<_MapPoint> _buildRouteMapPoints() {
    final points = <_MapPoint>[];

    final start = _args?.start;
    if (start != null && start.hasCoordinates) {
      points.add(_MapPoint(lat: start.lat!, lng: start.lng!));
    }

    final detail = _routeDetail;
    if (detail != null) {
      for (final segment in detail.segments) {
        if (segment.startY != null && segment.startX != null) {
          points.add(_MapPoint(lat: segment.startY!, lng: segment.startX!));
        }
        for (final station in segment.stations) {
          points.add(_MapPoint(lat: station.y, lng: station.x));
        }
        if (segment.endY != null && segment.endX != null) {
          points.add(_MapPoint(lat: segment.endY!, lng: segment.endX!));
        }
      }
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
    if (segment.trafficType == 3) {
      return const SizedBox.shrink();
    }

    final realtime = _realtimePanels[index];
    final isRealtimeLoading = _loadingRealtimeSegments.contains(index);
    final isExpanded = _expandedSegments.contains(index);
    final canExpand = realtime != null && realtime.details.isNotEmpty;
    final segmentColor = RouteColors.getColor(segment.trafficType, segment.laneName ?? segment.startName);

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
                  color: segmentColor,
                ),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: segmentColor,
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    RouteColors.getIcon(segment.trafficType),
                    size: 14,
                    color: segmentColor,
                  ),
                ),
                _buildConnector(
                  visible: !isLast,
                  trafficType: segment.trafficType,
                  height: 28,
                  color: segmentColor,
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
                          _segmentTypeLabel(segment.trafficType),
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
                  else if (realtime != null && realtime.headline.isNotEmpty)
                    Text(
                      realtime.headline,
                      style: AppTextStyles.body15Bold.copyWith(
                        color: const Color(0xFFD64545),
                      ),
                    )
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
                    AnimatedCrossFade(
                      duration: const Duration(milliseconds: 180),
                      crossFadeState: isExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      firstChild: const SizedBox.shrink(),
                      secondChild: _buildRealtimeDetailPanel(realtime),
                    ),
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
    Color? color,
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
        color: color ?? const Color(0xFFBBC2CC),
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

  String _segmentTypeLabel(int trafficType) {
    switch (trafficType) {
      case 1:
        return '지하철';
      case 2:
        return '버스';
      default:
        return '도보';
    }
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
