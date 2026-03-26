import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';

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
    with WidgetsBindingObserver {
  // Navigation Data
  final List<ArPathPoint> _path = List.from(IndoorArDemoData.defaultPath);
  int _targetIndex = 1;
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

  // Projection Constants
  static const double _arVisualRangeMeters = 20.0;

  @override
  void initState() {
    super.initState();
    _currentPos = _path[0].coordinate;
    WidgetsBinding.instance.addObserver(this);
    _calculateRemainingDistance();
    _prepareCamera();
  }

  @override
  void dispose() {
    _simulationTimer?.cancel();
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
    if (_targetIndex < _path.length - 1) {
      setState(() {
        _targetIndex++;
        _calculateRemainingDistance();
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
    // 현재 _targetIndex를 향해 가고 있으므로, (직전 지점 -> 현재 목표 지점) 벡터가 정면임
    final targetIndex = _targetIndex < _path.length ? _targetIndex : _path.length - 1;
    final prevIndex = (targetIndex > 0) ? targetIndex - 1 : 0;
    
    final pathDX = _path[targetIndex].coordinate.x - _path[prevIndex].coordinate.x;
    final pathDZ = _path[targetIndex].coordinate.z - _path[prevIndex].coordinate.z;
    
    // 진행 방향의 각도 (라디안)
    // atan2(x, z)는 z축 기준의 각도를 반환
    final forwardAngle = math.atan2(pathDX, pathDZ);

    // 3. 상대 벡터를 현재 진행 방향 기준으로 회전 (Local Coordinate로 변환)
    // 카메라가 항상 진행 방향을 정면으로 보고 있다고 가정 (Rotation Matrix 적용)
    // 정면(Local Z) = dx * sin(A) + dz * cos(A)
    // 좌우(Local X) = dx * cos(A) - dz * sin(A)
    final localX = dx * math.cos(forwardAngle) - dz * math.sin(forwardAngle);
    final localZ = dx * math.sin(forwardAngle) + dz * math.cos(forwardAngle);

    // 타겟이 현재 진행 방향의 뒤쪽에 있다면 렌더링 안함
    if (localZ < 0.1) return null;

    final centerX = constraints.maxWidth / 2;
    // 시야 범위에 따른 좌우 화면 보정
    final normalizedX = (localX / (_arVisualRangeMeters * 0.4)).clamp(-2.0, 2.0);
    // 거리에 대한 Z 깊이 보정 (0.0=직앞 ~ 1.0=멀리)
    final normalizedZ = (localZ / _arVisualRangeMeters).clamp(0.0, 1.0);

    // 스크린 Y 지정
    final horizonY = constraints.maxHeight * 0.45;
    final bottomY = constraints.maxHeight * 0.95;

    // 깊이(Z)가 깊어질수록 물체가 작아지고 y가 상승하는 perspective 팩터
    final perspective = 1.0 / (1.0 + (normalizedZ * 4.0));

    final screenX = centerX + normalizedX * (constraints.maxWidth * 0.5) * perspective;
    final screenY = horizonY + (bottomY - horizonY) * perspective;

    return (offset: Offset(screenX, screenY), perspective: perspective);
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
          arrows.add(
            Positioned(
              left: proj.offset.dx - (24 * proj.perspective),
              top: proj.offset.dy - (24 * proj.perspective),
              child: Opacity(
                opacity: (proj.perspective * 1.5).clamp(0.2, 1.0),
                child: Icon(
                  Icons.arrow_upward_rounded,
                  color: AppColors.primary.withValues(alpha: 0.8),
                  size: 48 * proj.perspective,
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
      backgroundColor: Colors.black,
      body: GestureDetector(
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
      color: Colors.black,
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: const BoxDecoration(
              color: Colors.white24,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              splashRadius: 20,
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '최종 목적지: $finalDestination',
                  style: AppTextStyles.white16Bold,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '목표: $targetName',
                  style: AppTextStyles.white12SemiBold.copyWith(
                    color: Colors.white70,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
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

            // 타겟 마커 그리기
            if (_targetIndex < _path.length) {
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
                      title: targetPoint.label,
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

    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 220),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white24),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10)],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.near_me_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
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
                  style: AppTextStyles.white12SemiBold.copyWith(
                    color: Colors.white,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                if (_targetIndex >= _path.length)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'ARRIVED',
                      style: TextStyle(
                        color: Colors.green,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.1,
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'WALK',
                      style: TextStyle(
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
}
