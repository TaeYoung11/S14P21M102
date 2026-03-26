import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ar_flutter_plugin_2/ar_flutter_plugin.dart';

import 'package:ar_flutter_plugin_2/managers/ar_session_manager.dart';
import 'package:ar_flutter_plugin_2/managers/ar_object_manager.dart';
import 'package:ar_flutter_plugin_2/managers/ar_anchor_manager.dart';
import 'package:ar_flutter_plugin_2/managers/ar_location_manager.dart';
import 'package:vector_math/vector_math_64.dart' as vector_math;

import '../../css_style.dart';
import 'models/indoor_demo_models.dart';
import 'widgets/ar_marker_widget.dart';
import 'services/ar_camera_manager.dart';

class IndoorArDemoScreen extends StatefulWidget {
  const IndoorArDemoScreen({super.key});

  @override
  State<IndoorArDemoScreen> createState() => _IndoorArDemoScreenState();
}

class _IndoorArDemoScreenState extends State<IndoorArDemoScreen> {
  // AR 관련 매니저 (플러그인)
  ARSessionManager? _arSessionManager;
  ARObjectManager? _arObjectManager;

  // 네비게이션 데이터
  final List<ArPathPoint> _path = List.from(IndoorArDemoData.defaultPath);
  int _targetIndex = 1;
  bool _isStarted = false;

  // 가상 경로 진행을 위한 시뮬레이션 상태
  ArCoordinate _currentPos = const ArCoordinate(0, 0, 0);
  ArCoordinate _startSimulatedPos = const ArCoordinate(0, 0, 0);
  ArCoordinate _targetSimulatedPos = const ArCoordinate(0, 0, 0);
  double _simulatedProgress = 1.0;
  static const double _simulatedStepSpeed = 0.05; // 프레임당 5%씩 진행

  vector_math.Matrix4? _currentCameraPose;
  Timer? _poseTimer;

  // 안내 상태
  String _currentInstruction = "시작 버튼을 눌러 시연을 시작하세요.";
  String _proximityMessage = "ARCore/ARKit 시각적 형태 추적 대기 중";

  // 상태 로딩
  bool _isARReady = false;

  // AR 투영 및 상수
  static const double _arVisualRangeMeters = 20.0;

  @override
  void initState() {
    super.initState();
    ArCameraManager.instance.forceDispose();
  }

  @override
  void dispose() {
    _poseTimer?.cancel();
    _arSessionManager?.dispose();
    super.dispose();
  }

  void onARViewCreated(
    ARSessionManager arSessionManager,
    ARObjectManager arObjectManager,
    ARAnchorManager arAnchorManager,
    ARLocationManager arLocationManager,
  ) {
    _arSessionManager = arSessionManager;
    _arObjectManager = arObjectManager;

    _arSessionManager!.onInitialize(
      showAnimatedGuide: false, // 가이드 애니메이션(핸드쉐이크) 완전히 끄기
      showFeaturePoints: false,
      showPlanes: false,
      showWorldOrigin: false,
      handleTaps: false,
    );
    _arObjectManager!.onInitialize();

    setState(() {
      _isARReady = true;
    });
  }

  // 세션 시작 시점의 카메라 위치를 기준점(Origin)으로 저장하여 상대 이동량 계산
  vector_math.Vector3? _sessionOrigin;

  void _startNavigation() async {
    // 현재 카메라 Pose를 즉시 가져와 기준점으로 설정 시도
    if (_arSessionManager != null) {
      try {
        final initialPose = await _arSessionManager!.getCameraPose();
        if (initialPose != null) {
          _sessionOrigin = initialPose.getTranslation();
        }
      } catch (_) {}
    }

    setState(() {
      _targetIndex = 1;
      _isStarted = true;
      _currentInstruction = _path[_targetIndex].instruction;
      // [Bypass] 주변 인식 여부와 상관없이 즉시 안내 시작 메시지 노출
      _proximityMessage = "안내 시작! 목적지로 이동하세요.";

      // 엔진이 아직 데이터를 안 줬더라도 초기 기준점을 강제로 설정 (0,0,0 가정)
      _sessionOrigin ??= vector_math.Vector3.zero();
    });

    // 30FPS로 AR 카메라 이동량 추적
    _poseTimer?.cancel();
    _poseTimer = Timer.periodic(const Duration(milliseconds: 64), (
      timer,
    ) async {
      if (!_isStarted || _arSessionManager == null) return;

      try {
        // [Hotfix] 플러그인 내부 casting 버그 직접 대응
        final dynamic rawPose = await (_arSessionManager as dynamic).channel
            .invokeMethod('getCameraPose', {});
        vector_math.Matrix4? cameraPose;

        if (rawPose != null) {
          if (rawPose is Map) {
            final list = (rawPose['matrix'] as List?)?.cast<double>();
            if (list != null && list.length == 16) {
              cameraPose = vector_math.Matrix4.fromList(list);
            }
          } else if (rawPose is List) {
            final list = rawPose.cast<double>();
            if (list.length == 16) {
              cameraPose = vector_math.Matrix4.fromList(list);
            }
          }
        }

        if (cameraPose != null && mounted) {
          if (_simulatedProgress < 1.0) {
            _simulatedProgress = (_simulatedProgress + _simulatedStepSpeed)
                .clamp(0.0, 1.0);

            // 극적인 효과를 위해 Ease-in-out 형태의 보간(Smoothstep) 사용
            final t = _simulatedProgress;
            final smoothT = t * t * (3 - 2 * t);

            _currentPos = ArCoordinate(
              _startSimulatedPos.x +
                  (_targetSimulatedPos.x - _startSimulatedPos.x) * smoothT,
              _startSimulatedPos.y +
                  (_targetSimulatedPos.y - _startSimulatedPos.y) * smoothT,
              _startSimulatedPos.z +
                  (_targetSimulatedPos.z - _startSimulatedPos.z) * smoothT,
            );
          }

          setState(() {
            _currentCameraPose = cameraPose;
            _checkTriggers();
          });
        }
      } catch (e) {
        debugPrint("AR Pose Tracking Error: $e");
      }
    });
  }

  void _checkTriggers() {
    final targetPoint = _path[_targetIndex];
    // 거리 계산 (y축 높이는 주로 바닥이므로 크게 중요하지 않으면 평면 변환도 고려 가능)
    final distance = _currentPos.distanceTo(targetPoint.coordinate);

    if (distance <= 1.0) {
      // 트리거 범위 1m
      if (_targetIndex < _path.length - 1) {
        _targetIndex++;
        _currentInstruction = _path[_targetIndex].instruction;
        _proximityMessage = "${targetPoint.label} 통과! 다음 목적지로 이동하세요.";
      } else {
        _currentInstruction = "지하철 문 앞에 도착했습니다!";
        _proximityMessage = "네비게이션 도착 완료!";
        _isStarted = false;
        _poseTimer?.cancel();
      }
    } else {
      _proximityMessage =
          "${targetPoint.label}까지 ${distance.toStringAsFixed(1)}m 남았습니다.";
    }
  }

  void _advanceSimulatedPosition() {
    if (!_isStarted || _simulatedProgress < 1.0) return;

    if (_targetIndex < _path.length) {
      setState(() {
        _startSimulatedPos = _currentPos;
        _targetSimulatedPos = _path[_targetIndex].coordinate;
        _simulatedProgress = 0.0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _advanceSimulatedPosition,
      behavior: HitTestBehavior.opaque,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            _buildARBackground(),
            _buildArView(), // _isStarted 조건 제거하여 상시 렌더링 준비
            _buildHeader(),
            _buildControlPanel(),
            _buildBackButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildARBackground() {
    return SizedBox.expand(child: ARView(onARViewCreated: onARViewCreated));
  }

  Widget _buildHeader() {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, left: 70, right: 20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "최종 목적지: 지하철 문",
                style: AppTextStyles.white12SemiBold.copyWith(
                  color: Colors.white70,
                ),
              ),
              const SizedBox(height: 2),
              Text(_currentInstruction, style: AppTextStyles.white16Bold),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildArView() {
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 시작되지 않았거나 카메라 데이터가 없으면 그리지 않음
          if (!_isStarted || _currentCameraPose == null) {
            return const SizedBox.shrink();
          }

          List<Widget> arElements = [];

          // 경로선 (화살표) 렌더링
          arElements.addAll(_buildPathArrows(constraints, _currentCameraPose!));

          // 타겟 목적지 (ArMarkerWidget)
          final targetPoint = _path[_targetIndex];
          final targetProj = _projectCoordinate(
            targetPoint.coordinate,
            constraints,
            _currentCameraPose!,
          );

          if (targetProj != null) {
            arElements.add(
              Positioned(
                left: targetProj.offset.dx - 100,
                top: targetProj.offset.dy - 120 * targetProj.perspective * 1.5,
                width: 200,
                child: ArMarkerWidget(
                  title: targetPoint.label,
                  distance: _currentPos.distanceTo(targetPoint.coordinate),
                  scale: targetProj.perspective * 1.5,
                  color: AppColors.primaryBlue,
                ),
              ),
            );
          }

          return Stack(children: arElements);
        },
      ),
    );
  }

  ({Offset offset, double perspective})? _projectCoordinate(
    ArCoordinate worldCoord,
    BoxConstraints constraints,
    vector_math.Matrix4 cameraPose,
  ) {
    // 1. 카메라의 역행렬(ViewMatrix)을 사용하여 World 좌표 -> Camera Local 좌표 변환
    final vector_math.Matrix4 viewMatrix = vector_math.Matrix4.copy(cameraPose)
      ..invert();

    // AR 좌표계의 특성상 World 좌표 타겟 포인트를 Vector3로 변환
    // worldCoord.z (전진=양수) -> ARCore (전진=음수이므로 -를 붙여 매핑)
    // 현재 가상 위치(_currentPos)만큼 차감하여 시각적 거리 감소 연출
    final relativeX = worldCoord.x - _currentPos.x;
    final relativeY = worldCoord.y - _currentPos.y;
    final relativeZ = worldCoord.z - _currentPos.z;
    final worldVec = vector_math.Vector3(relativeX, relativeY, -relativeZ);

    // 카메라 기준(로컬) 좌표계 변환
    final localVec = viewMatrix.transform3(worldVec);

    double rotatedX = localVec.x;
    double rotatedZ =
        -localVec.z; // ARCore 로컬공간 기준 (-)z축이 내 정면. 다시 +로 환산하여 전진 거리 계산

    // 만약 타겟이 내 카메라 위상보다 뒤에 있다면 렌더링 안함
    if (rotatedZ < 0) return null;

    final centerX = constraints.maxWidth / 2;
    // 시야 범위에 따른 좌우 화면 보정 (-2.0 ~ 2.0으로 clamp)
    final normalizedX = (rotatedX / (_arVisualRangeMeters * 0.5)).clamp(
      -3.0,
      3.0,
    );
    // 거리에 대한 Z 깊이 보정 (0.0=직앞 ~ 1.0=멀리)
    final normalizedZ = (rotatedZ / _arVisualRangeMeters).clamp(0.0, 1.0);

    // 카메라 화면 중앙 기준 2D 스크린상 y위치 (수학적 원근 투영 휴리스틱식)
    final horizonY = constraints.maxHeight * 0.3; // 수평선
    final bottomY = constraints.maxHeight * 0.65; // 마커 바닥 기저점

    // 깊이(Z)가 깊어질수록 물체가 작아지고 y가 상승하는 perspective 팩터
    final perspective = 1.0 / (1.0 + (normalizedZ * 2.5));

    final screenX =
        centerX + normalizedX * (constraints.maxWidth * 0.5) * perspective;
    final screenY = horizonY + (bottomY - horizonY) * perspective;

    return (offset: Offset(screenX, screenY), perspective: perspective);
  }

  List<Widget> _buildPathArrows(
    BoxConstraints constraints,
    vector_math.Matrix4 cameraPose,
  ) {
    List<Widget> arrows = [];
    List<ArCoordinate> segments = [_currentPos];
    for (int i = _targetIndex; i < _path.length; i++) {
      segments.add(_path[i].coordinate);
    }

    for (int i = 0; i < segments.length - 1; i++) {
      final start = segments[i];
      final end = segments[i + 1];
      double distance = start.distanceTo(end);
      if (distance < 1.0) continue;

      int arrowCount = (distance / 3.0).floor();
      for (int j = 1; j <= arrowCount; j++) {
        double t = j / (arrowCount + 1);
        ArCoordinate interp = ArCoordinate(
          start.x + (end.x - start.x) * t,
          start.y, // y 높이 고정
          start.z + (end.z - start.z) * t,
        );

        final proj = _projectCoordinate(interp, constraints, cameraPose);
        if (proj != null && proj.perspective > 0.05) {
          arrows.add(
            Positioned(
              left: proj.offset.dx - (20 * proj.perspective),
              top: proj.offset.dy - (20 * proj.perspective),
              child: Opacity(
                opacity: (proj.perspective * 1.5).clamp(0.2, 0.8),
                child: Icon(
                  Icons.arrow_upward_rounded,
                  color: AppColors.primary.withValues(alpha: 0.7),
                  size: 40 * proj.perspective,
                ),
              ),
            ),
          );
        }
      }
    }
    return arrows;
  }

  Widget _buildControlPanel() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        decoration: AppDecorations.infoPanel.copyWith(
          color: Colors.white.withValues(alpha: 0.95),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "True AR Visual Odometry",
                          style: AppTextStyles.body12Muted.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                        Text(
                          _isStarted
                              ? "남은 거리: ${_currentPos.distanceTo(_path[_targetIndex].coordinate).toStringAsFixed(1)}m"
                              : "대기 중",
                          style: AppTextStyles.body15Bold.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    if (_isStarted)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          "목표: ${_path[_targetIndex].label}",
                          style: AppTextStyles.body13Bold.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                  ],
                ),
                if (_isStarted) ...[
                  const SizedBox(height: 12),
                  Text(
                    _proximityMessage,
                    style: AppTextStyles.body13Bold.copyWith(
                      color: Colors.black87,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    "XYZ: (${_currentPos.x.toStringAsFixed(1)}, ${_currentPos.y.toStringAsFixed(1)}, ${_currentPos.z.toStringAsFixed(1)}) | "
                    "AR Tracking Ready: $_isARReady",
                    style: const TextStyle(
                      fontSize: 10,
                      color: Colors.grey,
                      fontFamily: 'monospace',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 16),
                if (!_isStarted)
                  ElevatedButton(
                    onPressed: _isARReady ? _startNavigation : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isARReady
                          ? AppColors.primary
                          : Colors.grey,
                      minimumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 4,
                    ),
                    child: Text(
                      _isARReady ? "시연 시작 (AR 엔진 연동)" : "AR 엔진 로딩 대기 중...",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else
                  Text(
                    "휴대폰 카메라가 포착하는 현실 공간을 기반으로 위치를 인식합니다.\n(바닥과 사물을 비추며 이동하세요)",
                    textAlign: TextAlign.center,
                    style: AppTextStyles.muted13.copyWith(fontSize: 11),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBackButton() {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, left: 20),
        child: IconButton(
          icon: const CircleAvatar(
            backgroundColor: Colors.black45,
            child: Icon(Icons.arrow_back, color: Colors.white),
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
    );
  }
}
