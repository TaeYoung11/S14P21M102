import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

/// 오버레이 윈도우 진입점 (백그라운드에서 2D 미니 네비게이션 표시)
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: OverlayNavigationWidget(),
  ));
}

/// 백그라운드 오버레이 2D 네비게이션 위젯
class OverlayNavigationWidget extends StatefulWidget {
  const OverlayNavigationWidget({super.key});

  @override
  State<OverlayNavigationWidget> createState() =>
      _OverlayNavigationWidgetState();
}

class _OverlayNavigationWidgetState extends State<OverlayNavigationWidget> {
  // 내비게이션 상태
  double _currentLat = 0;
  double _currentLng = 0;
  double _destLat = 0;
  double _destLng = 0;
  double _heading = 0;
  double _remainingDistance = 0;
  String _targetName = '';
  String _modeLabel = '';
  String _totalRemaining = '';
  List<Map<String, double>> _routePoints = [];

  @override
  void initState() {
    super.initState();
    FlutterOverlayWindow.overlayListener.listen(_handleOverlayData);
  }

  void _handleOverlayData(dynamic data) {
    if (data == null) return;
    try {
      final Map<String, dynamic> parsed =
          data is String ? jsonDecode(data) : Map<String, dynamic>.from(data);

      setState(() {
        _currentLat = (parsed['currentLat'] as num?)?.toDouble() ?? _currentLat;
        _currentLng = (parsed['currentLng'] as num?)?.toDouble() ?? _currentLng;
        _destLat = (parsed['destLat'] as num?)?.toDouble() ?? _destLat;
        _destLng = (parsed['destLng'] as num?)?.toDouble() ?? _destLng;
        _heading = (parsed['heading'] as num?)?.toDouble() ?? _heading;
        _remainingDistance =
            (parsed['remainingDistance'] as num?)?.toDouble() ?? _remainingDistance;
        _targetName = (parsed['targetName'] as String?) ?? _targetName;
        _modeLabel = (parsed['modeLabel'] as String?) ?? _modeLabel;
        _totalRemaining =
            (parsed['totalRemaining'] as String?) ?? _totalRemaining;

        if (parsed['routePoints'] != null) {
          final list = parsed['routePoints'] as List;
          _routePoints = list
              .map((e) => {
                    'lat': (e['lat'] as num).toDouble(),
                    'lng': (e['lng'] as num).toDouble(),
                  })
              .toList();
        }
      });
    } catch (e) {
      debugPrint('[Overlay] 데이터 파싱 오류: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: GestureDetector(
        onTap: () async {
          // 탭하면 오버레이를 닫고 앱으로 복귀
          await FlutterOverlayWindow.closeOverlay();
        },
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
            border: Border.all(color: const Color(0xFF0351C1), width: 1.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 상단 정보 바
                _buildInfoBar(),
                // 2D 미니맵
                Expanded(child: _buildMiniMapView()),
                // 하단 거리 정보
                _buildDistanceBar(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      color: const Color(0xFF0351C1),
      child: Row(
        children: [
          Icon(_modeIcon, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _targetName.isNotEmpty ? _targetName : '안내 중...',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _modeLabel,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  IconData get _modeIcon {
    switch (_modeLabel) {
      case 'BUS':
        return Icons.directions_bus;
      case 'SUBWAY':
        return Icons.subway;
      default:
        return Icons.directions_walk;
    }
  }

  Widget _buildMiniMapView() {
    return CustomPaint(
      painter: _OverlayMapPainter(
        currentLat: _currentLat,
        currentLng: _currentLng,
        destLat: _destLat,
        destLng: _destLng,
        heading: _heading,
        routePoints: _routePoints,
      ),
      child: const SizedBox.expand(),
    );
  }

  Widget _buildDistanceBar() {
    final distText = _remainingDistance.isFinite && !_remainingDistance.isNaN
        ? _formatDistance(_remainingDistance)
        : '계산 중...';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      color: Colors.grey[100],
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Icon(Icons.near_me_rounded, color: Color(0xFF0351C1), size: 14),
              const SizedBox(width: 4),
              Text(
                distText,
                style: const TextStyle(
                  color: Color(0xFF0351C1),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          if (_totalRemaining.isNotEmpty)
            Text(
              '전체 $_totalRemaining',
              style: TextStyle(
                color: Colors.grey[600],
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }

  String _formatDistance(double meters) {
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1)}km';
    }
    return '${meters.toStringAsFixed(0)}m';
  }
}

/// 2D 미니맵을 커스텀 페인팅으로 그리는 페인터
class _OverlayMapPainter extends CustomPainter {
  final double currentLat;
  final double currentLng;
  final double destLat;
  final double destLng;
  final double heading;
  final List<Map<String, double>> routePoints;

  const _OverlayMapPainter({
    required this.currentLat,
    required this.currentLng,
    required this.destLat,
    required this.destLng,
    required this.heading,
    required this.routePoints,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 배경
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF0F4F8),
    );

    if (currentLat == 0 && currentLng == 0) return;

    // 모든 포인트를 수집하여 바운딩 박스 계산
    final allPoints = <Map<String, double>>[];
    allPoints.add({'lat': currentLat, 'lng': currentLng});
    if (destLat != 0 && destLng != 0) {
      allPoints.add({'lat': destLat, 'lng': destLng});
    }
    allPoints.addAll(routePoints);

    if (allPoints.length < 2) {
      // 현재 위치만 표시
      _drawCurrentPosition(canvas, size, size.center(Offset.zero));
      return;
    }

    double minLat = double.infinity, maxLat = -double.infinity;
    double minLng = double.infinity, maxLng = -double.infinity;
    for (final p in allPoints) {
      final lat = p['lat']!;
      final lng = p['lng']!;
      if (lat < minLat) minLat = lat;
      if (lat > maxLat) maxLat = lat;
      if (lng < minLng) minLng = lng;
      if (lng > maxLng) maxLng = lng;
    }

    // 패딩 추가
    final latPad = (maxLat - minLat) * 0.15 + 0.0005;
    final lngPad = (maxLng - minLng) * 0.15 + 0.0005;
    minLat -= latPad;
    maxLat += latPad;
    minLng -= lngPad;
    maxLng += lngPad;

    final latRange = maxLat - minLat;
    final lngRange = maxLng - minLng;

    Offset toScreen(double lat, double lng) {
      final x = ((lng - minLng) / lngRange) * size.width;
      final y = ((maxLat - lat) / latRange) * size.height;
      return Offset(x, y);
    }

    // 경로 그리기
    if (routePoints.length >= 2) {
      final routePath = Path();
      final first = toScreen(routePoints[0]['lat']!, routePoints[0]['lng']!);
      routePath.moveTo(first.dx, first.dy);
      for (var i = 1; i < routePoints.length; i++) {
        final p = toScreen(routePoints[i]['lat']!, routePoints[i]['lng']!);
        routePath.lineTo(p.dx, p.dy);
      }

      // 경로 그림자
      canvas.drawPath(
        routePath,
        Paint()
          ..color = const Color(0xFF0351C1).withValues(alpha: 0.15)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      // 경로 본체
      canvas.drawPath(
        routePath,
        Paint()
          ..color = const Color(0xFF0351C1).withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 목적지 마커
    if (destLat != 0 && destLng != 0) {
      final destPos = toScreen(destLat, destLng);
      // 외부 원
      canvas.drawCircle(
        destPos,
        8,
        Paint()..color = Colors.red.withValues(alpha: 0.3),
      );
      // 내부 점
      canvas.drawCircle(
        destPos,
        4,
        Paint()..color = Colors.red,
      );
      // 핀 아이콘 대체 - 작은 십자
      canvas.drawLine(
        destPos + const Offset(-5, 0),
        destPos + const Offset(5, 0),
        Paint()
          ..color = Colors.red
          ..strokeWidth = 1.5,
      );
      canvas.drawLine(
        destPos + const Offset(0, -5),
        destPos + const Offset(0, 5),
        Paint()
          ..color = Colors.red
          ..strokeWidth = 1.5,
      );
    }

    // 현재 위치
    final currentPos = toScreen(currentLat, currentLng);
    _drawCurrentPosition(canvas, size, currentPos);
  }

  void _drawCurrentPosition(Canvas canvas, Size size, Offset pos) {
    // 방향 표시 (heading 기반 삼각형)
    final headingRad = -heading * math.pi / 180;

    // 바깥 원 (정확도 표시)
    canvas.drawCircle(
      pos,
      14,
      Paint()..color = const Color(0xFF0351C1).withValues(alpha: 0.12),
    );

    // 방향 삼각형
    final triPath = Path();
    const triSize = 10.0;
    triPath.moveTo(
      pos.dx + math.sin(headingRad) * triSize * 1.5,
      pos.dy - math.cos(headingRad) * triSize * 1.5,
    );
    triPath.lineTo(
      pos.dx + math.sin(headingRad + 2.5) * triSize,
      pos.dy - math.cos(headingRad + 2.5) * triSize,
    );
    triPath.lineTo(
      pos.dx + math.sin(headingRad - 2.5) * triSize,
      pos.dy - math.cos(headingRad - 2.5) * triSize,
    );
    triPath.close();
    canvas.drawPath(triPath, Paint()..color = const Color(0xFF0351C1));

    // 중앙 점
    canvas.drawCircle(
      pos,
      5,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      pos,
      4,
      Paint()..color = const Color(0xFF0351C1),
    );
  }

  @override
  bool shouldRepaint(covariant _OverlayMapPainter old) {
    return currentLat != old.currentLat ||
        currentLng != old.currentLng ||
        heading != old.heading ||
        destLat != old.destLat ||
        routePoints.length != old.routePoints.length;
  }
}
