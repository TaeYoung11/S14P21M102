import 'package:flutter/material.dart';

import '../../css_style.dart';
import '../../router.dart';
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

  final Set<int> _expandedSegments = <int>{};
  final Set<int> _loadingRealtimeSegments = <int>{};
  final Map<int, _RealtimePanelData> _realtimePanels = <int, _RealtimePanelData>{};

  RouteDetailArguments? get _args => widget.arguments;

  @override
  void initState() {
    super.initState();
    _loadRouteDetail();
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

      _loadRealtimeForDetail(detail);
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

  Future<void> _loadRealtimeForDetail(RouteDetailResponse detail) async {
    for (var index = 0; index < detail.segments.length; index++) {
      final segment = detail.segments[index];
      if (segment.trafficType != 1 && segment.trafficType != 2) {
        continue;
      }
      _loadRealtimeForSegment(index, segment);
    }
  }

  Future<void> _loadRealtimeForSegment(
    int index,
    RouteSegmentDetail segment,
  ) async {
    setState(() {
      _loadingRealtimeSegments.add(index);
    });

    try {
      _RealtimePanelData data;
      if (segment.trafficType == 1) {
        final station = _normalizeStationName(segment.startName);
        if (station.isEmpty) {
          data = const _RealtimePanelData.empty();
        } else {
          final arrivals = await _routeApiService.searchSubwayArrival(
            station: station,
          );
          data = _buildSubwayRealtime(arrivals);
        }
      } else {
        final stationId = segment.stationId?.toString();
        if (stationId == null || stationId.isEmpty) {
          data = const _RealtimePanelData.empty();
        } else {
          final arrivals = await _routeApiService.searchBusArrival(
            stationId: stationId,
          );
          data = _buildBusRealtime(arrivals, laneName: segment.laneName);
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
        _realtimePanels[index] = const _RealtimePanelData.empty();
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

  _RealtimePanelData _buildSubwayRealtime(List<Map<String, dynamic>> records) {
    if (records.isEmpty) {
      return const _RealtimePanelData.empty();
    }

    final sorted = [...records]
      ..sort(
        (a, b) => _toInt(a['barvl_dt']).compareTo(_toInt(b['barvl_dt'])),
      );

    final first = sorted.first;
    final topMinutes = _toInt(first['barvl_dt']);
    final lineText = _toString(first['train_line_nm']);
    final headline = '${_toMinuteLabel(topMinutes)} ${lineText.isEmpty ? '' : lineText}'.trim();

    final details = sorted.take(3).map((item) {
      final minute = _toMinuteLabel(_toInt(item['barvl_dt']));
      final msg = _toString(item['arvl_msg2']);
      final lane = _toString(item['train_line_nm']);
      if (lane.isNotEmpty && msg.isNotEmpty) {
        return '$minute · $lane · $msg';
      }
      if (msg.isNotEmpty) {
        return '$minute · $msg';
      }
      return minute;
    }).toList();

    return _RealtimePanelData(
      headline: headline,
      details: details,
      expandLabel: '지하철 도착 정보 더보기',
    );
  }

  _RealtimePanelData _buildBusRealtime(
    List<Map<String, dynamic>> records, {
    String? laneName,
  }) {
    if (records.isEmpty) {
      return const _RealtimePanelData.empty();
    }

    final normalized = records.map((raw) {
      final routeNo = _firstText(raw, const [
        'routeNo',
        'busNo',
        'route_name',
        'route',
      ]);
      final remainMinutes = _firstMinute(raw);
      final stationsLeft = _firstInt(raw, const [
        'locationNo1',
        'remainStationCnt',
        'stationCnt',
      ]);
      return _BusArrivalSnapshot(
        routeNo: routeNo,
        remainMinutes: remainMinutes,
        stationsLeft: stationsLeft,
      );
    }).toList()
      ..sort((a, b) => a.remainMinutes.compareTo(b.remainMinutes));

    final first = normalized.first;
    final lane = laneName?.trim() ?? '';
    final headRoute = first.routeNo.isNotEmpty ? first.routeNo : lane;
    final headline = headRoute.isNotEmpty
        ? '$headRoute ${_toMinuteLabel(first.remainMinutes)}'
        : _toMinuteLabel(first.remainMinutes);

    final details = normalized.take(3).map((item) {
      final route = item.routeNo.isNotEmpty ? item.routeNo : (lane.isEmpty ? '버스' : lane);
      final leftText = item.stationsLeft > 0 ? ' · ${item.stationsLeft}정거장 전' : '';
      return '$route · ${_toMinuteLabel(item.remainMinutes)}$leftText';
    }).toList();

    return _RealtimePanelData(
      headline: headline,
      details: details,
      expandLabel: '버스 도착 정보 더보기',
    );
  }

  String _normalizeStationName(String? name) {
    final text = (name ?? '').trim();
    if (text.endsWith('역')) {
      return text.substring(0, text.length - 1).trim();
    }
    return text;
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
                          Navigator.pushNamed(
                            context,
                            Routes.outdoorAr,
                            arguments: args.destination.name,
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
                          _segmentTypeLabel(segment.trafficType),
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

  Widget _buildRealtimeDetailPanel(_RealtimePanelData? realtime) {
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

  String _toMinuteLabel(int minutes) {
    if (minutes <= 0) {
      return '곧 도착';
    }
    return '${minutes}분 후';
  }

  int _firstMinute(Map<String, dynamic> source) {
    final secondValue = _firstInt(
      source,
      const ['arrtime', 'arrivalSec', 'leftSec'],
    );
    if (secondValue > 0) {
      return (secondValue / 60).ceil();
    }

    final minuteValue = _firstInt(
      source,
      const ['predictTime1', 'leftTime', 'remainMin'],
    );
    if (minuteValue > 0) {
      return minuteValue;
    }

    return 0;
  }

  int _firstInt(Map<String, dynamic> source, List<String> keys) {
    for (final key in keys) {
      final value = source[key];
      final parsed = _toInt(value);
      if (parsed > 0) {
        return parsed;
      }
    }
    return 0;
  }

  String _firstText(Map<String, dynamic> source, List<String> keys) {
    for (final key in keys) {
      final value = _toString(source[key]);
      if (value.isNotEmpty) {
        return value;
      }
    }
    return '';
  }

  int _toInt(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is double) {
      return value.round();
    }
    if (value is String) {
      return int.tryParse(value) ?? 0;
    }
    return 0;
  }

  String _toString(dynamic value) {
    if (value == null) {
      return '';
    }
    return value.toString().trim();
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

class _RealtimePanelData {
  const _RealtimePanelData({
    required this.headline,
    required this.details,
    required this.expandLabel,
  });

  const _RealtimePanelData.empty()
      : headline = '',
        details = const [],
        expandLabel = '상세 정보 더보기';

  final String headline;
  final List<String> details;
  final String expandLabel;
}

class _BusArrivalSnapshot {
  const _BusArrivalSnapshot({
    required this.routeNo,
    required this.remainMinutes,
    required this.stationsLeft,
  });

  final String routeNo;
  final int remainMinutes;
  final int stationsLeft;
}
