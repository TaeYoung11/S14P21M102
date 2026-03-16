import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../css_style.dart';
import '../../router.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/route_step.dart';
import '../ar/models/step_type.dart';
import '../ar/models/transport_type.dart';
import 'models/route_api_models.dart';
import 'services/route_api_service.dart';

class RouteDetailScreen extends StatefulWidget {
  const RouteDetailScreen({super.key, this.arguments});

  final RouteDetailArguments? arguments;

  @override
  State<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends State<RouteDetailScreen> {
  final RouteApiService _routeApiService = RouteApiService();

  RouteDetailResponse? _routeDetail;
  String? _errorMessage;
  bool _isLoading = true;

  RouteDetailArguments? get _args => widget.arguments;

  @override
  void initState() {
    super.initState();
    _loadRouteDetail();
  }

  Future<void> _loadRouteDetail() async {
    // 상세 API는 선택된 path_index와 양쪽 좌표가 모두 있어야 조회 가능하다.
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

  @override
  Widget build(BuildContext context) {
    final args = _args;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final selectedRoute = args?.selectedRoute;

    return Scaffold(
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
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selectedRoute != null) ...[
                  Text('추천 경로', style: AppTextStyles.muted13),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        '${selectedRoute.totalTime}분',
                        style: AppTextStyles.title20Bold.copyWith(
                          color: AppColors.primaryBlue,
                          fontSize: 28,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _buildArrivalText(selectedRoute.totalTime),
                        style: AppTextStyles.body15Bold,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '요금 ${_formatFare(selectedRoute.totalFare)} · 도보 ${selectedRoute.totalWalk}m',
                    style: AppTextStyles.muted13,
                  ),
                  const SizedBox(height: 20),
                ],
                if (_isLoading)
                  const Center(child: CircularProgressIndicator())
                else ...[
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(_errorMessage!, style: AppTextStyles.muted13),
                    ),
                  ..._buildTimeline(args),
                ],
                SizedBox(height: 120 + bottomInset),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(20),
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

  List<Widget> _buildTimeline(RouteDetailArguments? args) {
    // 상세 조회 실패 시에도 사용자 경험을 유지하기 위해 요약 구간으로 폴백 렌더링한다.
    final widgets = <Widget>[];
    final startName = args?.start.name ?? '출발지';
    final destinationName = args?.destination.name ?? '도착지';

    widgets.add(
      _buildTimelineStep(
        icon: Icons.my_location,
        iconColor: Colors.grey,
        title: '출발',
        description: startName,
        isFirst: true,
      ),
    );

    if (_routeDetail != null) {
      for (var index = 0; index < _routeDetail!.segments.length; index++) {
        final segment = _routeDetail!.segments[index];
        widgets.add(
          _buildTimelineStep(
            icon: _segmentIcon(segment.trafficType),
            iconColor: _segmentColor(segment.trafficType),
            title: _segmentTitle(
              trafficType: segment.trafficType,
              laneName: segment.laneName,
              sectionTime: segment.sectionTime,
            ),
            description: _segmentDescription(
              trafficType: segment.trafficType,
              startName: segment.startName,
              endName: segment.endName,
              distance: segment.distance,
            ),
          ),
        );
      }
    } else if (args != null) {
      for (var index = 0; index < args.selectedRoute.segments.length; index++) {
        final segment = args.selectedRoute.segments[index];
        widgets.add(
          _buildTimelineStep(
            icon: _segmentIcon(segment.trafficType),
            iconColor: _segmentColor(segment.trafficType),
            title: _segmentTitle(
              trafficType: segment.trafficType,
              laneName: segment.laneName,
              sectionTime: segment.sectionTime,
            ),
            description: _segmentDescription(
              trafficType: segment.trafficType,
              startName: segment.startName,
              endName: segment.endName,
              distance: segment.distance,
            ),
          ),
        );
      }
    }

    widgets.add(
      _buildTimelineStep(
        icon: Icons.location_on,
        iconColor: Colors.red,
        title: '도착',
        description: destinationName,
        isLast: true,
      ),
    );

    return widgets;
  }

  String _buildArrivalText(int durationMinutes) {
    // 현재 시각 기준 도착 예정 시각을 계산해 상단 헤더에 표시한다.
    final arrival = DateTime.now().add(Duration(minutes: durationMinutes));
    final period = arrival.hour < 12 ? '오전' : '오후';
    final hour = arrival.hour % 12 == 0 ? 12 : arrival.hour % 12;
    final minute = arrival.minute.toString().padLeft(2, '0');
    return '$period $hour:$minute 도착 예정';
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
        return Icons.directions_subway;
      case 2:
        return Icons.directions_bus;
      default:
        return Icons.directions_walk;
    }
  }

  Color _segmentColor(int trafficType) {
    switch (trafficType) {
      case 1:
        return AppColors.primary;
      case 2:
        return AppColors.primaryBlue;
      default:
        return AppColors.primary;
    }
  }

  String _segmentTitle({
    required int trafficType,
    required String? laneName,
    required int sectionTime,
  }) {
    switch (trafficType) {
      case 1:
        return laneName?.trim().isNotEmpty == true ? laneName!.trim() : '지하철';
      case 2:
        return laneName?.trim().isNotEmpty == true
            ? '버스 ${laneName!.trim()}'
            : '버스';
      default:
        return '도보 ${sectionTime}분';
    }
  }

  String _segmentDescription({
    required int trafficType,
    required String? startName,
    required String? endName,
    required int distance,
  }) {
    if (trafficType == 3) {
      if (startName != null && endName != null) {
        return '$startName -> $endName · ${distance}m';
      }
      return '${distance}m 이동';
    }

    final startText = startName?.trim().isNotEmpty == true
        ? startName!.trim()
        : '출발';
    final endText = endName?.trim().isNotEmpty == true ? endName!.trim() : '도착';
    return '$startText 승차 -> $endText 하차';
  }

  Widget _buildTimelineStep({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String description,
    bool isFirst = false,
    bool isLast = false,
  }) {
    return IntrinsicHeight(
      child: Row(
        children: [
          Column(
            children: [
              Container(
                width: 2,
                height: 10,
                color: isFirst ? Colors.transparent : Colors.grey.shade300,
              ),
              Icon(icon, color: iconColor, size: 24),
              Expanded(
                child: Container(
                  width: 2,
                  color: isLast ? Colors.transparent : Colors.grey.shade300,
                ),
              ),
            ],
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                Text(title, style: AppTextStyles.body15Bold),
                Text(description, style: AppTextStyles.muted13),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
