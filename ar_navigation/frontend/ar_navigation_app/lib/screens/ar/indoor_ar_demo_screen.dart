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
    // 타겟에 가까워져도 화면 아래로 완전히 사라지지 않도록 최소 거리(3m) 기준 유지
    final effectiveZ = localZ.clamp(3.0, _arVisualRangeMeters);
    final normalizedZ = (effectiveZ / _arVisualRangeMeters);

    // 스크린 Y 지정 (수평선 0.45 ~ 바닥 0.95 사이 보간)
    final horizonY = constraints.maxHeight * 0.45;
    final bottomY = constraints.maxHeight * 0.95;

    // 거리에 따른 원근 팩터 (가까울수록 큼)
    final perspective = 1.0 / (1.0 + (normalizedZ * 5.0));

    final screenX = centerX + normalizedX * (constraints.maxWidth * 0.5) * perspective;
    // Y축을 수평선에서 일정 범위 내로 제한하여 타겟 도달 시 화면 정중앙 쪽에 머물게 함
    final screenY = horizonY + (bottomY - horizonY) * (perspective * 0.4);

    return (offset: Offset(screenX, screenY), perspective: perspective.clamp(0.1, 1.0));
  }

  List<Widget> _buildPathArrows(BoxConstraints constraints) {
    List<Widget> arrows = [];
    List<ArCoordinate> segments = [_currentPos];
    for (int i = _targetIndex; i < _path.length; i++) {
      segments.add(_path[i].coordinate);
    }

    for (int i = 0; i < segments.length - 1; i++) {
      final start = segments[i];
      final end = segments[i + 1];
      double distance = start.distanceTo(end);
      if (distance < 0.5) continue;

      int arrowCount = (distance / 2.0).floor();
      for (int j = 1; j <= arrowCount; j++) {
        double t = j / (arrowCount + 1);
        ArCoordinate interp = ArCoordinate(
          start.x + (end.x - start.x) * t,
          start.y,
          start.z + (end.z - start.z) * t,
        );

        final proj = _projectCoordinate(interp, constraints);
        if (proj != null && proj.perspective > 0.05) {
          // 구간의 방향(segmentAngle)과 현재 진행 방향(pathAngle)의 차이를 계산하여 화살표가 꺾이게 표시
          final segmentDX = end.x - start.x;
          final segmentDZ = end.z - start.z;
          final segmentAngle = math.atan2(segmentDX, segmentDZ);

          // 현재 구간에서는 화살표가 정면(0도)을 바라보게 하고,
          // 다음 구간(꺾이는 구간)의 화살표만 해당 방향으로 꺾어줌

          // 현재 진행을 위해 사용 중인 pathAngle 계산
          final targetIdx = _targetIndex < _path.length ? _targetIndex : _path.length - 1;
          final prevIdx = (targetIdx > 0) ? targetIdx - 1 : 0;
          final pathAngle = math.atan2(
              _path[targetIdx].coordinate.x - _path[prevIdx].coordinate.x,
              _path[targetIdx].coordinate.z - _path[prevIdx].coordinate.z
          );

          final arrowLocalAngle = segmentAngle - pathAngle;
          final arrowRotation = arrowLocalAngle;

          arrows.add(
            Positioned(
              left: proj.offset.dx - (24 * proj.perspective),
              top: proj.offset.dy - (24 * proj.perspective),
              child: Opacity(
                opacity: (proj.perspective * 1.5).clamp(0.2, 1.0),
                child: Transform.rotate(
                  angle: arrowRotation,
                  child: Icon(
                    Icons.arrow_upward_rounded,
                    color: const Color(0xFF2196F3),
                    size: 48 * proj.perspective,
                    shadows: [Shadow(color: const Color(0xFF2196F3).withValues(alpha: 0.5), blurRadius: 8)],
                  ),
                ),
              ),
            ),
          );
        }
      }
    }
    return arrows;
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
    final finalDestination = '지하철 문';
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

  Widget _buildArTargetIndicator() {
    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            List<Widget> arElements = [];

            // 화살표 그리기
            arElements.addAll(_buildPathArrows(constraints));

            // 타겟 마커 그리기 (중간 지점은 라벨 없이 핀만, 마지막만 라벨 표시)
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
                      // 마지막 지점인 '지하철 문'일 때만 라벨 타이틀 표시
                      title: isLastTarget ? targetPoint.label : "",
                      distance: _remainingDistance,
                      scale: targetProj.perspective * 1.5,
                      color: AppColors.primaryBlue,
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
