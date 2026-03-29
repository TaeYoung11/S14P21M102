import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_compass/flutter_compass.dart';

import '../../css_style.dart';
import 'models/indoor_demo_models.dart';
import 'widgets/ar_marker_widget.dart';
import 'services/ar_camera_manager.dart';

class IndoorArDemoScreen extends StatefulWidget {
  const IndoorArDemoScreen({super.key});

  @override
  State<IndoorArDemoScreen> createState() => _IndoorArDemoScreenState();
}

class _IndoorArDemoScreenState extends State<IndoorArDemoScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  // Navigation Data
  final List<ArPathPoint> _path = List.from(IndoorArDemoData.defaultPath);
  int _targetIndex = 1; // 0번은 시작점, 1번이 첫 목표(15m 지점)
  bool _isStarted = false;

  // Camera State
  CameraController? _cameraController;
  bool _cameraInitialized = false;
  bool _cameraPermissionDenied = false;
  bool _isInitializing = false;

  // Simulated State
  ArCoordinate _currentPos = const ArCoordinate(0, 0, 0);
  Timer? _simulationTimer;
  double _remainingDistance = 0.0;
  double _deviceHeading = 0.0; // 현재 스마트폰이 가리키는 방향 (도)
  double _initialHeading = 0.0; // 처음 앱을 켰을 때의 방향
  bool _hasInitialHeading = false; // 초기 방향 설정 여부
  StreamSubscription? _compassSubscription;

  // Projection Constants
  static const double _arVisualRangeMeters = 20.0;

  // Dark background color
  static const Color _darkBg = Color(0xFF0C1425);

  // Fade-in animation
  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _currentPos = _path[0].coordinate;
    WidgetsBinding.instance.addObserver(this);
    _calculateRemainingDistance();
    _prepareCamera();
    _initCompass();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _fadeController.forward();
  }

  void _initCompass() {
    _compassSubscription = FlutterCompass.events?.listen((event) {
      if (!mounted) return;
      final heading = event.heading ?? 0.0;

      setState(() {
        if (!_hasInitialHeading) {
          _initialHeading = heading;
          _hasInitialHeading = true;
        }
        // 초기 방향을 0.0으로 하여 상대적인 회전량만 계산
        _deviceHeading = heading - _initialHeading;
      });
    });
  }

  @override
  void dispose() {
    _simulationTimer?.cancel();
    _compassSubscription?.cancel();
    _fadeController.dispose();
    _stopCamera(immediate: true);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _prepareCamera();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stopCamera();
    }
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
    } catch (e) {
      debugPrint("Camera Manager Error: $e");
      if (mounted) setState(() => _cameraPermissionDenied = true);
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _stopCamera({bool immediate = false}) async {
    if (!_cameraInitialized) return;
    ArCameraManager.instance.release(this, immediate: immediate);
    _cameraController = null;
    if (mounted) setState(() => _cameraInitialized = false);
  }

  void _calculateRemainingDistance() {
    if (_targetIndex < _path.length) {
      _remainingDistance = _currentPos.distanceTo(
        _path[_targetIndex].coordinate,
      );
    } else {
      _remainingDistance = 0.0;
    }
  }

  void _continueNavigation() {
    if (_isStarted) return;
    setState(() {
      _isStarted = true;
    });

    _simulationTimer?.cancel();
    _simulationTimer = Timer.periodic(const Duration(milliseconds: 50), (
      timer,
    ) {
      if (!_isStarted) {
        timer.cancel();
        return;
      }

      if (_targetIndex >= _path.length) {
        _isStarted = false;
        timer.cancel();
        return;
      }

      final targetCoord = _path[_targetIndex].coordinate;
      final dx = targetCoord.x - _currentPos.x;
      final dy = targetCoord.y - _currentPos.y;
      final dz = targetCoord.z - _currentPos.z;
      final dist = math.sqrt(dx * dx + dy * dy + dz * dz);

      if (dist < 0.2) {
        // 0.2m 이내 목표 도달
        setState(() {
          _currentPos = targetCoord;
          // 여기서 멈춤 (사용자 터치 대기)
          _isStarted = false;
          timer.cancel();
          _calculateRemainingDistance();
        });
      } else {
        // 1m당 0.8초 (초당 1.25m, 50ms 프레임당 0.0625m) 이동 처리
        final stepDistance = (1.0 / 0.8) * 0.05; // speed(m/s) * dt(s)
        final moveRatio = (stepDistance / dist).clamp(0.0, 1.0);
        setState(() {
          _currentPos = ArCoordinate(
            _currentPos.x + dx * moveRatio,
            _currentPos.y + dy * moveRatio,
            _currentPos.z + dz * moveRatio,
          );
          _calculateRemainingDistance();
        });
      }
    });
  }

  void _onTargetReachedAndTapped() {
    // 만약 현재 시뮬레이션이 시작되지 않았고, 첫 화면(인덱스 1)이라면 인덱스 증가 없이 바로 시작
    if (!_isStarted && _targetIndex == 1 && _currentPos == _path[0].coordinate) {
        _continueNavigation();
        return;
    }

    if (_targetIndex < _path.length - 1) {
      setState(() {
        _targetIndex++;
        _calculateRemainingDistance();
        // 다음 구간 시작 시에도 정면(0.0)을 유지하도록 초기화
        _hasInitialHeading = false;
      });
      _continueNavigation();
    } else {
      setState(() {
        _targetIndex++;
        _isStarted = false;
        _remainingDistance = 0.0;
      });
    }
  }

  ({Offset offset, double perspective})? _projectCoordinate(
    ArCoordinate worldCoord,
    BoxConstraints constraints,
  ) {
    // 1. 현재 위치에서 타켓까지의 상대 벡터 계산
    final dx = worldCoord.x - _currentPos.x;
    final dz = worldCoord.z - _currentPos.z;

    // 2. 현재 이동 방향(진행 방향)을 계산
    final targetIndex = _targetIndex < _path.length ? _targetIndex : _path.length - 1;
    final prevIndex = (targetIndex > 0) ? targetIndex - 1 : 0;

    final pathDX = _path[targetIndex].coordinate.x - _path[prevIndex].coordinate.x;
    final pathDZ = _path[targetIndex].coordinate.z - _path[prevIndex].coordinate.z;

    // 진행 방향의 각도 (라디안)
    final pathAngle = math.atan2(pathDX, pathDZ);

    // 2.5. 스마트폰의 실제 회전(나침반) 반영
    // 초기 방향 대비 상대적 회전량(도)을 라디안으로 변환
    final deviceRotationRad = _deviceHeading * (math.pi / 180.0);

    // 3. 상대 벡터를 회전 보정 (카메라가 진행 방향 정면을 보고 있다고 가정)
    // 회전 변환 (2D Rotation Matrix)
    // 사용자가 오른쪽으로 돌리면(heading 증가), 물체는 왼쪽으로 이동해야 함
    final angle = pathAngle - deviceRotationRad;

    final localX = dx * math.cos(angle) - dz * math.sin(angle);
    final localZ = dx * math.sin(angle) + dz * math.cos(angle);

    // 타겟이 현재 진행 방향의 뒤쪽에 있다면 렌더링 안함
    if (localZ < 0.1) return null;

    final centerX = constraints.maxWidth / 2;
    // 시야 범위에 따른 좌우 화면 보정
    final normalizedX = (localX / (_arVisualRangeMeters * 0.4)).clamp(-2.0, 2.0);
    // 거리에 대한 Z 깊이 보정 (0.0=직앞 ~ 1.0=멀리)
    // 3.0m 제한을 풀고 0.1m(거의 발밑)부터 투영 가능하게 하여 경로가 길게 보이도록 함
    final effectiveZ = localZ.clamp(0.1, _arVisualRangeMeters);
    final normalizedZ = (effectiveZ / _arVisualRangeMeters);

    // 스크린 Y 지정: 거리에 따라 수평선(0.45) ~ 바닥(0.95) 사이를 비선형적으로 매핑
    final horizonY = constraints.maxHeight * 0.45;
    final bottomY = constraints.maxHeight * 0.95;

    // 거리에 따른 원근 팩터 (가까울수록 큼)
    final perspective = 1.0 / (1.0 + (normalizedZ * 5.0));

    final screenX = centerX + normalizedX * (constraints.maxWidth * 0.5) * perspective;
    
    // Y좌표 계산 개선: Z가 0에 가까울수록 bottomY에 가깝게 하여 경로가 발밑에서 시작되도록 함
    // (기존의 perspective * 0.4 보정값을 제거하고 전체 범위를 사용)
    final distRatio = math.pow(1.0 - normalizedZ, 1.5); // 거리에 따른 가속도 보정
    final screenY = horizonY + (bottomY - horizonY) * distRatio;

    return (offset: Offset(screenX, screenY), perspective: perspective.clamp(0.1, 1.0));
  }

  Widget _buildArTargetIndicator() {
    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
    // 1. 현재 소스와 타겟 지점 사이의 지점들(인터폴레이션) 포함하여 경로 생성
    // (리본이 너무 짧아서 안 보이는 현상 방지 및 부드러운 굴곡을 위해 세분화)
    final List<ArCoordinate> pathCoords = [_currentPos];
    
    // 현재 단계의 타겟까지 상세 보간 포인트 추가
    if (_targetIndex < _path.length) {
      final targetCoord = _path[_targetIndex].coordinate;
      final dist = _currentPos.distanceTo(targetCoord);
      if (dist > 1.0) {
        int steps = (dist / 1.5).floor().clamp(1, 10);
        for (int j = 1; j <= steps; j++) {
          double t = j / (steps + 1);
          pathCoords.add(ArCoordinate(
            _currentPos.x + (targetCoord.x - _currentPos.x) * t,
            _currentPos.y,
            _currentPos.z + (targetCoord.z - _currentPos.z) * t,
          ));
        }
      }
      pathCoords.add(targetCoord);
    }
    
    // 이후 경로들 추가
    for (int i = _targetIndex + 1; i < _path.length; i++) {
        pathCoords.add(_path[i].coordinate);
    }

            final List<_ArProjectedPoint> projectedPoints = [];
            for (final coord in pathCoords) {
              final proj = _projectCoordinate(coord, constraints);
              if (proj != null) {
                projectedPoints.add(_ArProjectedPoint(proj.offset, proj.perspective));
              }
            }

            final List<Widget> arElements = [];

            // 2. 경로 리본 그리기 (Outdoor AR 스타일)
            if (projectedPoints.length >= 2) {
              arElements.add(
                CustomPaint(
                  painter: _ArPathPainter(
                    points: projectedPoints,
                    strokeColor: const Color(0xFF2196F3), // 파란색 테마
                    baseWidth: 40.0,
                  ),
                  child: const SizedBox.expand(),
                ),
              );
            }

            // 3. 타겟 마커 그리기 (ArMarkerWidget)
            if (_targetIndex < _path.length) {
              final isLastTarget = _targetIndex == _path.length - 1;
              final targetPoint = _path[_targetIndex];
              final targetProj = _projectCoordinate(
                targetPoint.coordinate,
                constraints,
              );

              if (targetProj != null) {
                arElements.add(
                  Positioned(
                    left: targetProj.offset.dx - 100,
                    top:
                        targetProj.offset.dy -
                        120 * targetProj.perspective * 1.5,
                    width: 200,
                    child: ArMarkerWidget(
                      title: isLastTarget ? targetPoint.label : "",
                      distance: _remainingDistance,
                      scale: targetProj.perspective * 1.5,
                      color: const Color(0xFF2196F3),
                    ),
                  ),
                );
              }
            }

            return Stack(children: arElements);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _darkBg,
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: GestureDetector(
          onTap: () {
            if (!_isStarted && _targetIndex < _path.length) {
              _onTargetReachedAndTapped();
            }
          },
          behavior: HitTestBehavior.opaque,
          child: Stack(
            children: [
              _buildCameraView(),
              _buildArTargetIndicator(),
              _buildHudOverlay(),
              SafeArea(child: _buildTopBar()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCameraView() {
    if (_cameraPermissionDenied) {
      return Container(
        color: _darkBg,
        child: const Center(
          child: Text('카메라 권한 필요', style: AppTextStyles.white16),
        ),
      );
    }

    if (_cameraInitialized &&
        _cameraController != null &&
        _cameraController!.value.isInitialized) {
      return SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: _cameraController!.value.previewSize!.height,
            height: _cameraController!.value.previewSize!.width,
            child: CameraPreview(_cameraController!),
          ),
        ),
      );
    }

    return Container(
      color: _darkBg,
      child: const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
    );
  }

  Widget _buildTopBar() {
    const finalDestination = '지하철 문';
    final targetName = _targetIndex < _path.length
        ? _path[_targetIndex].label
        : '도착 완료!';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: _darkBg.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(14),
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: _darkBg.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '최종 목적지: $finalDestination',
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '목표: $targetName',
                    style: const TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHudOverlay() {
    final distanceText = _targetIndex < _path.length
        ? '${_remainingDistance.toStringAsFixed(0)}m'
        : '0m';
    final stopLabel = _targetIndex < _path.length
        ? _path[_targetIndex].label
        : '안내 종료 (도착)';

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: _darkBg.withValues(alpha: 0.85),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
            ),
            border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.15))),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          gradient: AppGradients.primary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.near_me_rounded, color: Colors.white, size: 18),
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
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          stopLabel,
                          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_targetIndex >= _path.length)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            gradient: AppGradients.emerald,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle_rounded, size: 14, color: Colors.white),
                              SizedBox(width: 4),
                              Text('도착', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                            ],
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            gradient: AppGradients.primary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.directions_walk_rounded, size: 14, color: Colors.white),
                              SizedBox(width: 4),
                              Text('도보', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.15)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8.0)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < points.length - 1; i++) {
      _drawRoadSegment(canvas, points[i], points[i + 1], shadowPaint, widthMultiplier: 1.1);
    }

    final glowPaint = Paint()
      ..color = strokeColor.withValues(alpha: 0.15)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12.0)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < points.length - 1; i++) {
      _drawRoadSegment(canvas, points[i], points[i + 1], glowPaint, widthMultiplier: 1.4);
    }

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

    // 2. 중앙 점선/실선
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

    // 3. 방향 화살표
    for (var i = 0; i < points.length - 1; i++) {
      _drawDirectionalArrows(canvas, points[i], points[i + 1]);
    }
  }

  void _drawRoadSegment(Canvas canvas, _ArProjectedPoint p1, _ArProjectedPoint p2, Paint paint, {double widthMultiplier = 1.0}) {
    final dir = p2.offset - p1.offset;
    if (dir.distance < 0.1) return;

    final w1 = baseWidth * p1.scale * widthMultiplier;
    final w2 = baseWidth * p2.scale * widthMultiplier;

    final angle = math.atan2(dir.dy, dir.dx);
    final perpAngle = angle + math.pi / 2;

    final p1Left = p1.offset + Offset(math.cos(perpAngle) * w1, math.sin(perpAngle) * w1);
    final p1Right = p1.offset - Offset(math.cos(perpAngle) * w1, math.sin(perpAngle) * w1);
    final p2Left = p2.offset + Offset(math.cos(perpAngle) * w2, math.sin(perpAngle) * w2);
    final p2Right = p2.offset - Offset(math.cos(perpAngle) * w2, math.sin(perpAngle) * w2);

    final roadPath = Path()
      ..moveTo(p1Left.dx, p1Left.dy)
      ..lineTo(p2Left.dx, p2Left.dy)
      ..lineTo(p2Right.dx, p2Right.dy)
      ..lineTo(p1Right.dx, p1Right.dy)
      ..close();

    canvas.drawPath(roadPath, paint);
  }

  void _drawDirectionalArrows(Canvas canvas, _ArProjectedPoint start, _ArProjectedPoint end) {
    final diff = end.offset - start.offset;
    final distance = diff.distance;
    if (distance < 30) return;

    final arrowPaint = Paint()..color = Colors.white..style = PaintingStyle.fill;
    final arrowBorderPaint = Paint()..color = strokeColor..style = PaintingStyle.stroke..strokeWidth = 2.0;

    final unit = diff / distance;
    final numArrows = (distance / 40).floor().clamp(1, 6);

    for (var j = 1; j <= numArrows; j++) {
      final t = j / (numArrows + 1);
      final pos = start.offset + diff * t;
      final scale = start.scale + (end.scale - start.scale) * t;
      _drawArrowHead(canvas, pos, unit, scale, arrowPaint, arrowBorderPaint);
    }
  }

  void _drawArrowHead(Canvas canvas, Offset center, Offset direction, double scale, Paint fillPaint, Paint borderPaint) {
    final arrowSize = 16.0 * scale;
    if (arrowSize < 4) return;
    final angle = math.atan2(direction.dy, direction.dx);

    final path = Path();
    path.moveTo(center.dx + math.cos(angle) * arrowSize * 1.3, center.dy + math.sin(angle) * arrowSize * 1.3);
    path.lineTo(center.dx + math.cos(angle + 2.4) * arrowSize, center.dy + math.sin(angle + 2.4) * arrowSize);
    path.lineTo(center.dx + math.cos(angle + math.pi) * arrowSize * 0.4, center.dy + math.sin(angle + math.pi) * arrowSize * 0.4);
    path.lineTo(center.dx + math.cos(angle - 2.4) * arrowSize, center.dy + math.sin(angle - 2.4) * arrowSize);
    path.close();

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _ArPathPainter old) => true;
}
