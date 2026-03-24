import 'dart:async';

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';


import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../search/models/route_api_models.dart';
import '../search/models/route_ui_models.dart';
import '../search/services/route_realtime_loader.dart';
import 'models/route_step.dart';
import '../transport/subway_check_dialogs.dart';
import 'services/ar_camera_manager.dart';

/// 실내 AR 네비게이션 화면
/// 카메라 프리뷰 위에 AR 안내 화살표와 목적지 정보를 표시합니다.
class IndoorArScreen extends StatefulWidget {
  final String? entranceName; // 진입한 입구 이름
  final String? mode; // 'exit_transfer' 등 특정 안내 모드
  final RouteStep? routeStep; // route step for realtime data

  const IndoorArScreen({super.key, this.entranceName, this.mode, this.routeStep});

  @override
  State<IndoorArScreen> createState() => _IndoorArScreenState();
}

/// 실내 이동을 위한 세부 단계 모델
class IndoorSubStep {
  final String title;
  final String instruction;
  final IconData icon;
  final bool isActionRequired; // 사용자의 특정 행동(탑승 등)이 필요한지 여부

  const IndoorSubStep({
    required this.title,
    required this.instruction,
    required this.icon,
    this.isActionRequired = false,
  });
}

class _IndoorArScreenState extends State<IndoorArScreen>
    with WidgetsBindingObserver {
  CameraController? _cameraController;
  bool _isCameraInitialized = false;
  bool _cameraPermissionDenied = false;
  bool _isInitializing = false;
  bool _isSettingCamera = false;

  final RouteRealtimeLoader _realtimeLoader = RouteRealtimeLoader();
  RouteStep? _routeStep;
  RouteSegmentDetail? _routeSegment;
  Timer? _realtimeTimer;
  bool _isRealtimeLoading = false;
  RealtimePanelData? _realtimePanel;

  bool _isHandlingBack = false;
  String? _confirmedTarget; // 사용자가 확인한 최종 목적지(출구/역)

  // 실내 세부 단계 관리
  List<IndoorSubStep> _subSteps = [];
  int _currentSubStepIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _routeStep = widget.routeStep;
    _routeSegment = _routeStep?.segment;
    if (_routeSegment != null) {
      _loadRealtimePanel();
      _startRealtimePolling();
    }
    _prepareCamera();
    _initSubSteps();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeTimer?.cancel();
    _stopCamera(immediate: true); // 화면 Unmount 시 카메라 즉시 정리
    super.dispose();
  }

  void _startRealtimePolling() {
    _realtimeTimer?.cancel();
    _realtimeTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      _loadRealtimePanel();
    });
  }

  Future<void> _loadRealtimePanel() async {
    final segment = _routeSegment;
    if (segment == null) return;
    if (_isRealtimeLoading) return;

    setState(() => _isRealtimeLoading = true);
    try {
      final data = await _realtimeLoader.load(segment);
      if (!mounted) return;
      setState(() => _realtimePanel = data);
    } catch (_) {
      if (!mounted) return;
      setState(() => _realtimePanel = const RealtimePanelData.empty());
    } finally {
      if (mounted) {
        setState(() => _isRealtimeLoading = false);
      }
    }
  }

  Widget _buildRealtimeInline() {
    final realtime = _realtimePanel;
    if (_routeSegment == null) {
      return const SizedBox.shrink();
    }
    if (_isRealtimeLoading) {
      return Text(
        '\uC2E4\uC2DC\uAC04 \uB3C4\uCC29 \uC815\uBCF4\uB97C \uBD88\uB7EC\uC624\uB294 \uC911...',
        style: AppTextStyles.muted13,
      );
    }
    if (realtime == null ||
        (realtime.headline.isEmpty && realtime.message == null)) {
      return Text(
        '\uC2E4\uC2DC\uAC04 \uC815\uBCF4\uAC00 \uC544\uC9C1 \uC5C6\uC2B5\uB2C8\uB2E4.',
        style: AppTextStyles.muted13,
      );
    }

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF0F0),
            border: Border.all(color: const Color(0xFFFFCDCD)),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            '\uC2E4\uC2DC\uAC04',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Color(0xFFD64545),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(child: _buildRealtimeHeadlineText(realtime)),
      ],
    );
  }

  Widget _buildRealtimeHeadlineText(RealtimePanelData realtime) {
    if (realtime.minutes != null || realtime.stops != null) {
      return RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: AppTextStyles.body13Bold.copyWith(color: Colors.black87),
          children: [
            if (realtime.minutes != null)
              TextSpan(
                text: '${realtime.minutes}\uBD84 ',
                style: const TextStyle(color: Color(0xFFD64545)),
              ),
            if (realtime.stops != null)
              TextSpan(
                text: '${realtime.stops}\uC815\uAC70\uC7A5 \uC804',
                style: const TextStyle(
                  color: Color(0xFF99A1AD),
                  fontWeight: FontWeight.normal,
                ),
              ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(text: ' ? ${realtime.extraInfo}'),
          ],
        ),
      );
    }

    if (realtime.message != null && realtime.message!.isNotEmpty) {
      return Text(
        realtime.message!,
        style: AppTextStyles.body13Bold.copyWith(
          color: const Color(0xFFD64545),
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Text(
      realtime.headline,
      style: AppTextStyles.body13Bold.copyWith(
        color: const Color(0xFFD64545),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// Manage camera resources across app lifecycle.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _prepareCamera();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _realtimeTimer?.cancel();
      _stopCamera();
    }
  }

  void _initSubSteps() {
    final String initialTarget = _confirmedTarget ?? widget.entranceName ?? (widget.mode == 'exit_transfer' ? '출구' : '역');

    if (widget.mode == 'exit_transfer') {
      _subSteps = [
        IndoorSubStep(
          title: "출구 확인",
          instruction: "[$initialTarget] 안내가 맞는지 확인하세요",
          icon: Icons.help_outline_rounded,
          isActionRequired: true,
        ),
        const IndoorSubStep(
          title: "열차 하차",
          instruction: "열차에서 내려 승강장으로 이동하세요",
          icon: Icons.directions_subway_rounded,
        ),
        const IndoorSubStep(
          title: "계단/에스컬레이터 이동",
          instruction: "상층 대합실 방향 계단으로 이동하세요",
          icon: Icons.stairs_rounded,
        ),
        const IndoorSubStep(
          title: "개찰구 통과",
          instruction: "나가는 곳 개찰구에 카드를 태그하세요",
          icon: Icons.confirmation_number_rounded,
          isActionRequired: true,
        ),
        IndoorSubStep(
          title: "$initialTarget 방향 이동",
          instruction: "안내 표지판을 따라 출구로 이동하세요",
          icon: Icons.exit_to_app_rounded,
        ),
      ];
    } else {
      _subSteps = [
        IndoorSubStep(
          title: "진입 확인",
          instruction: "[$initialTarget] 진입이 맞는지 확인하세요",
          icon: Icons.help_outline_rounded,
          isActionRequired: true,
        ),
        IndoorSubStep(
          title: "$initialTarget 진입",
          instruction: "지하철역 내부로 진입하세요",
          icon: Icons.login_rounded,
        ),
        const IndoorSubStep(
          title: "개찰구 이동",
          instruction: "지하 대합실 개찰구 방향으로 이동하세요",
          icon: Icons.layers_rounded,
        ),
        const IndoorSubStep(
          title: "개찰구 통과",
          instruction: "승강장 방향 개찰구에 카드를 태그하세요",
          icon: Icons.confirmation_number_rounded,
          isActionRequired: true,
        ),
        const IndoorSubStep(
          title: "승강장 이동",
          instruction: "열차 탑승을 위해 승강장으로 내려가세요",
          icon: Icons.stairs_rounded,
        ),
        const IndoorSubStep(
          title: "열차 대기",
          instruction: "안전하게 열차를 기다려주세요",
          icon: Icons.access_time_rounded,
          isActionRequired: true,
        ),
      ];
    }
  }

  IndoorSubStep get _currentSubStep => _subSteps[_currentSubStepIndex];

  /// 카메라 초기화 및 설정
  Future<void> _prepareCamera() async {
    if (_isInitializing || _isCameraInitialized) return;

    // 권한 확인 최적화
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
      // 프리뷰 즉시 표시를 위해 우선 상태 업데이트
      setState(() {
        _isCameraInitialized = true;
        _cameraPermissionDenied = false;
      });

      // 하드웨어 설정 최적화 (비동기 처리)
      _optimizeCameraSettings(force: true);
    } catch (e) {
      debugPrint("❌ Camera Manager Error: $e");
      if (mounted) setState(() => _cameraPermissionDenied = true);
    } finally {
      _isInitializing = false;
    }
  }

  /// 카메라 설정을 지속적 자동 모드로 최적화 (글자 인식 대응)
  Future<void> _optimizeCameraSettings({bool force = false}) async {
    if (_cameraController == null ||
        !_cameraController!.value.isInitialized ||
        _isSettingCamera) {
      return;
    }

    _isSettingCamera = true;
    try {
      // 자동 노출 모드 설정 (지속적으로 노출 조절)
      if (force || _cameraController!.value.exposureMode != ExposureMode.auto) {
        try {
          await _cameraController!.setExposureMode(ExposureMode.auto);
        } catch (_) {
          await _cameraController!
              .setExposureMode(ExposureMode.locked)
              .catchError((e) => null);
        }
      }

      // 자동 초점 모드 설정 (지속적으로 초점 조절)
      if (force || _cameraController!.value.focusMode != FocusMode.auto) {
        try {
          await _cameraController!.setFocusMode(FocusMode.auto);
        } catch (_) {
          await _cameraController!
              .setFocusMode(FocusMode.locked)
              .catchError((e) => null);
        }
      }
    } finally {
      _isSettingCamera = false;
    }
  }

  /// 카메라 자원 해제
  Future<void> _stopCamera({bool immediate = false}) async {
    if (!_isCameraInitialized) return;
    
    ArCameraManager.instance.release(this, immediate: immediate);
    _cameraController = null;
    if (mounted) setState(() => _isCameraInitialized = false);
  }

  /// 카메라 설정 재보정 (화면이 흐리거나 어두울 때 사용)
  Future<void> _refreshCamera() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return;
    }
    await _optimizeCameraSettings(force: true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _goBack();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            _buildCameraView(),
            _buildMiniMap(),
            SafeArea(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  _buildTopOverlay(),
                  _buildArArrow(),
                  _buildActionButtons(),
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: _buildInfoPanel(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 미니맵 오버레이 (실외와 동일한 스타일)
  Widget _buildMiniMap() {
    return Positioned(
      left: 16,
      bottom: 240,
      child: Container(
        width: 120,
        height: 120,
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white24, width: 1.5),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
        ),
        child: const ClipRRect(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          child: Center(
            child: Icon(Icons.map_outlined, color: Colors.white38, size: 30),
          ),
        ),
      ),
    );
  }

  Future<void> _goBack() async {
    if (_isHandlingBack) return;
    _isHandlingBack = true;
    try {
      await _stopCamera();
      if (!mounted) return;

      final routeManager = RouteManager.instance;
      if (routeManager.isActive) {
        await routeManager.previousStep();
        return;
      }

      Navigator.pop(context);
    } finally {
      if (mounted) _isHandlingBack = false;
    }
  }

  /// 상단 안내 오버레이 (목적지 정보 표시)
  Widget _buildTopOverlay() {
    final routeManager = RouteManager.instance;
    final finalDestination = routeManager.isActive && routeManager.steps.isNotEmpty
        ? routeManager.steps.last.title
        : 'Destination';

    return Positioned(
      top: 10,
      left: 20,
      right: 20,
      child: Row(
        children: [
          IconButton(
            icon: const CircleAvatar(
              backgroundColor: Colors.white24,
              child: Icon(Icons.arrow_back, color: Colors.white),
            ),
            onPressed: _goBack,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: AppDecorations.notice.copyWith(
                color: Colors.black.withValues(alpha: 0.7),
                border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.5), width: 1.5),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(_currentSubStep.icon,
                        color: AppColors.primary, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _currentSubStep.title,
                          style: AppTextStyles.white16Bold,
                        ),
                        Text(
                          '최종 목적지: $finalDestination',
                          style: AppTextStyles.white12SemiBold.copyWith(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _currentSubStep.instruction,
                          style: AppTextStyles.white12SemiBold.copyWith(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 화면 중앙 AR 방향 지시 화살표
  Widget _buildArArrow() => Center(
    child: Icon(
      Icons.navigation_rounded,
      size: 120,
      color: AppColors.primary.withValues(alpha: 0.9),
      shadows: const [Shadow(color: Colors.black45, blurRadius: 15)],
    ),
  );

  /// 우측 상단 유틸리티 버튼 (카메라 재설정 등)
  Widget _buildActionButtons() => Positioned(
    top: 80,
    right: 20, // Adjusted from 130 to 80 for SafeArea
    child: Column(
      children: [
        FloatingActionButton.small(
          heroTag: "refresh_cam_indoor",
          onPressed: _refreshCamera,
          backgroundColor: Colors.black.withValues(alpha: 0.5),
          child: const Icon(
            Icons.refresh_rounded,
            color: Colors.white,
            size: 20,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.black38,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            "카메라 재설정",
            style: TextStyle(color: Colors.white, fontSize: 9),
          ),
        ),
      ],
    ),
  );

  /// 카메라 프리뷰 렌더링
  Widget _buildCameraView() {
    if (_cameraPermissionDenied) return _errorView('카메라 권한이 필요합니다');

    // [Stability] 전환 중에는 카메라 뷰를 리스트에서 제거하여 네이티브 렌더링 중단
    if (RouteManager.instance.isNavigating) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    if (_isCameraInitialized &&
        _cameraController != null &&
        _cameraController!.value.isInitialized) {
      return GestureDetector(
        onTap: _refreshCamera,
        child: SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: _cameraController!.value.previewSize!.height,
              height: _cameraController!.value.previewSize!.width,
              child: CameraPreview(_cameraController!),
            ),
          ),
        ),
      );
    }
    return const Center(
      child: CircularProgressIndicator(color: AppColors.primary),
    );
  }

  /// 하단 목적지 정보 및 제어 패널
  Widget _buildInfoPanel() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        decoration: AppDecorations.infoPanel,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 현재 진행률 인디케이터
              _buildProgressIndicator(),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (RouteManager.instance.isActive)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '총 남은 거리: ${RouteManager.instance.remainingTotalDistance}m',
                              style: AppTextStyles.muted13.copyWith(fontSize: 10),
                            ),
                          ),
                        Text(
                          widget.mode == 'exit_transfer' ? '역내 이동 중' : '역 진입 중',
                          style: AppTextStyles.body12Muted,
                        ),
                        Text(
                          _confirmedTarget ?? widget.entranceName ?? '지하철역 안내',
                          style: AppTextStyles.title20Bold,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: _onMainActionPressed,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _currentSubStep.isActionRequired
                          ? const Color(0xFFD64545)
                          : AppColors.primary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 2,
                    ),
                    child: Text(
                      _currentSubStepIndex < _subSteps.length - 1
                          ? (_currentSubStep.isActionRequired ? '확인 완료' : '다음 단계')
                          : (widget.mode == 'exit_transfer' ? '안내 종료' : '탑승 확인'),
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              if (_routeSegment != null) ...[
                const SizedBox(height: 12),
                _buildRealtimeInline(),
              ],
              if (widget.mode == 'exit_transfer') ...[
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _QuickGuideItem(
                      icon: Icons.exit_to_app,
                      label: '1번 출구',
                      onTap: () => _startSpecificGuidance('잠실역 1번 출구 안내'),
                    ),
                    _QuickGuideItem(
                      icon: Icons.edit_note_rounded,
                      label: '출구 입력',
                      onTap: _showManualExitInput,
                    ),
                    _QuickGuideItem(
                      icon: Icons.sync,
                      label: '8호선 환승',
                      onTap: () => _startSpecificGuidance('8호선 환승 안내'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );

  /// 실외 모드 전환을 위한 로딩 화면으로 이동
  void _goToOutdoorLoading() async {
    await _stopCamera();
    if (!mounted) return;

    Navigator.pushReplacementNamed(
      context,
      '/loading_outdoor',
      arguments: "실외 모드로 전환 중...",
    );
  }

  /// 수동 출구 입력 다이얼로그
  void _showManualExitInput() {
    final TextEditingController controller = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text("출구 직접 입력", style: AppTextStyles.body15Bold),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("이동하실 출구 번호를 입력해 주세요.", style: AppTextStyles.muted13),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                hintText: "예: 3번 출구",
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("취소", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(context);
                _startSpecificGuidance("잠실역 ${controller.text.trim()} 안내");
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text("확인", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  /// 목적지(출구/역) 확인 다이얼로그
  void _showTargetConfirmDialog() {
    final targetType = widget.mode == 'exit_transfer' ? '출구' : '역';
    final currentTarget = _confirmedTarget ?? widget.entranceName ?? '지정된 곳';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text("$targetType 확인", style: AppTextStyles.body15Bold),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("현재 [$currentTarget] 로 안내 중입니다.", style: AppTextStyles.muted13),
            const SizedBox(height: 8),
            const Text("이 곳으로 계속 안내할까요?", style: TextStyle(fontSize: 14)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _showManualExitInput();
            },
            child: const Text("아니오 (직접 입력)", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() {
                _confirmedTarget = currentTarget;
                _initSubSteps(); // 타겟 확정 후 단계 텍스트 갱신
                _currentSubStepIndex++;
              });
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text("네, 맞아요", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  /// 특정 지점으로의 안내 시작
  void _startSpecificGuidance(String target) {
    setState(() {
      _confirmedTarget = target;
      _initSubSteps();
      _currentSubStepIndex = 1; // 확인 완료 후 다음 단계로
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("[$target] 로의 AR 안내를 시작합니다."),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  /// 메인 액션 버튼(다음 단계/확인) 클릭 처리
  void _onMainActionPressed() async {
    // 첫 단계에서 목적지 확인 처리
    if (_currentSubStepIndex == 0 && _confirmedTarget == null) {
      _showTargetConfirmDialog();
      return;
    }

    if (_currentSubStepIndex < _subSteps.length - 1) {
      setState(() {
        _currentSubStepIndex++;
      });
      // 단계 전환 알림 (시뮬레이션 느낌 강화)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("성공적으로 ${_subSteps[_currentSubStepIndex - 1].title}를 완료했습니다."),
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.only(bottom: 120, left: 24, right: 24),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      return;
    }

    // 모든 하위 단계 완료 시
    final routeManager = RouteManager.instance;
    if (routeManager.isActive) {
      debugPrint('🏁 [IndoorArScreen] Last sub-step finished. Moving to next route step.');
      await _stopCamera(); // nextStep 내부에서 forceDispose unawaited 호출하므로 여기선 기본 release
      if (!mounted) return;
      await routeManager.nextStep();
      return;
    }

    if (widget.mode == 'exit_transfer') {
      _goToOutdoorLoading();
    } else {
      _showBoardingConfirmDialog();
    }
  }

  /// 하단 진행률 인디케이터
  Widget _buildProgressIndicator() {
    return Row(
      children: List.generate(_subSteps.length, (index) {
        bool isDone = index < _currentSubStepIndex;
        bool isCurrent = index == _currentSubStepIndex;

        return Expanded(
          child: Container(
            height: 4,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: isDone
                  ? AppColors.primary
                  : (isCurrent
                      ? AppColors.primary.withValues(alpha: 0.4)
                      : Colors.grey.withValues(alpha: 0.2)),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
      }),
    );
  }

  /// 열차 탑승 확인 다이얼로그 표시
  void _showBoardingConfirmDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => SubwayCheckDialog(
        title: "탑승 확인",
        content: "열차에 안전하게 탑승하셨나요?\n탑승 확인 시 열차 이동 안내로 전환됩니다.",
        onConfirm: () async {
          debugPrint('🏁 [Subway-Check] Boarding confirmed by user.');
          Navigator.pop(context);
          await _stopCamera(immediate: true); // 비-AR 화면(상태창)으로 가므로 즉시 정리
          if (!mounted) return;
          if (this.context.mounted) {
            Navigator.pushReplacementNamed(this.context, '/subway_status');
          }
        },
        onCancel: () => Navigator.pop(context),
      ),
    );
  }

  Widget _errorView(String msg) => Container(
    color: Colors.black,
    child: Center(
      child: Text(msg, style: const TextStyle(color: Colors.white)),
    ),
  );
}

/// 하단 퀵 가이드 아이템 위젯
class _QuickGuideItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickGuideItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            CircleAvatar(
              backgroundColor: AppColors.primary.withValues(alpha: 0.1),
              child: Icon(icon, color: AppColors.primary, size: 20),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
