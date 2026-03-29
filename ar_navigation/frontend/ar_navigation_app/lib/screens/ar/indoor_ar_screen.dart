import 'dart:async';

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';


import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../../utils/auto_scroll_text.dart';
import '../search/models/route_api_models.dart';
import '../search/models/route_ui_models.dart';
import '../search/services/route_realtime_loader.dart';
import 'models/route_step.dart';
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
  Timer? _autoAdvanceTimer;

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
    _startAutoAdvance();
  }

  void _startAutoAdvance() {
    _autoAdvanceTimer?.cancel();
    _autoAdvanceTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (!mounted) return;
      _onMainActionPressed();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeTimer?.cancel();
    _autoAdvanceTimer?.cancel();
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
    if (!mounted) return;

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
          title: "입구 확인",
          instruction: "[$initialTarget] 입구가 맞는지 안내를 진행 중입니다",
          icon: Icons.help_outline_rounded,
          isActionRequired: false,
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
            _buildArArrow(),
            _buildMiniMap(),
            SafeArea(
              child: Column(
                children: [
                  _buildTopOverlay(),
                  const Spacer(),
                  _buildInfoPanel(),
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
      bottom: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.8),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.layers_rounded, size: 10, color: Colors.white),
                SizedBox(width: 3),
                Text('실내', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          Container(
            width: 130,
            height: 130,
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
              border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3), width: 2),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 16, spreadRadius: 1),
                BoxShadow(color: AppColors.primary.withValues(alpha: 0.1), blurRadius: 24),
              ],
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(14),
                bottomLeft: Radius.circular(14),
                bottomRight: Radius.circular(14),
              ),
              child: const Center(
                child: Icon(Icons.map_outlined, color: Colors.white30, size: 36),
              ),
            ),
          ),
        ],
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.arrow_back, color: Colors.white, size: 22),
              onPressed: _goBack,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFF0C1425).withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: AppColors.primaryLight.withValues(alpha: 0.25), width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _currentSubStep.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '최종 목적지: $finalDestination',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _currentSubStep.instruction,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
              onPressed: _refreshCamera,
            ),
          ),
        ],
      ),
    );
  }

  /// 화면 중앙 AR 방향 지시 화살표 (펄스 글로우)
  Widget _buildArArrow() => Center(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 1500),
      builder: (context, value, child) {
        // 간단한 펄스 (sin wave)
        return child!;
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 외곽 펄스 링
          Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.primaryLight.withValues(alpha: 0.08),
                width: 1.5,
              ),
            ),
          ),
          // 메인 원
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.2), width: 2),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.15),
                  blurRadius: 24,
                  spreadRadius: 4,
                ),
              ],
            ),
          ),
          // 화살표 아이콘
          Icon(
            Icons.navigation_rounded,
            size: 80,
            color: AppColors.primary.withValues(alpha: 0.9),
            shadows: [
              Shadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 16),
              const Shadow(color: Colors.black38, blurRadius: 12),
            ],
          ),
        ],
      ),
    ),
  );

  /// 우측 상단 유틸리티 버튼 (카메라 재설정 등)
  /// Retained for potential future use; refresh button is now in _buildTopOverlay.
  // ignore: unused_element
  Widget _buildActionButtons() => Positioned(
    top: 80,
    right: 20,
    child: Column(
      children: [
        SizedBox(
          width: 44,
          height: 44,
          child: FloatingActionButton(
            heroTag: "refresh_cam_indoor",
            onPressed: _refreshCamera,
            backgroundColor: Colors.black.withValues(alpha: 0.5),
            elevation: 4,
            child: const Icon(
              Icons.refresh_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Text(
            "카메라 재설정",
            style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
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
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(24),
            topRight: Radius.circular(24),
          ),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 20, offset: const Offset(0, -4)),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 현재 진행률 인디케이터
              _buildProgressIndicator(),
              const SizedBox(height: 18),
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
                              style: AppTextStyles.muted14,
                            ),
                          ),
                        Text(
                          widget.mode == 'exit_transfer' ? '역내 이동 중' : '역 진입 중',
                          style: const TextStyle(fontSize: 15, color: AppColors.muted, fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 2),
                        AutoScrollText(
                          _confirmedTarget ?? widget.entranceName ?? '지하철역 안내',
                          style: AppTextStyles.title20Bold.copyWith(fontSize: 18),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: _currentSubStep.isActionRequired
                          ? const LinearGradient(colors: [Color(0xFFE05555), Color(0xFFD64545)])
                          : const LinearGradient(colors: [Color(0xFF5A7FE6), Color(0xFF2650C8)]),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: (_currentSubStep.isActionRequired
                              ? const Color(0xFFD64545)
                              : AppColors.primary).withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _onMainActionPressed,
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                          child: Text(
                            _currentSubStepIndex < _subSteps.length - 1
                                ? (_currentSubStep.isActionRequired ? '확인 완료' : '다음 단계')
                                : (widget.mode == 'exit_transfer' ? '안내 종료' : '탑승 확인'),
                            style: const TextStyle(
                                color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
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

  /// 메인 액션 버튼 처리 (자동 진행 시 동작)
  void _onMainActionPressed() async {
    // 자동 진행을 위해 타겟 미확인 시 자동 확정
    if (_currentSubStepIndex == 0 && _confirmedTarget == null) {
      setState(() {
        final initialTarget = widget.entranceName ?? (widget.mode == 'exit_transfer' ? '출구' : '역');
        _confirmedTarget = initialTarget;
        _initSubSteps(); // 타겟 확정 후 단계 텍스트 갱신
        _currentSubStepIndex++;
      });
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
    _autoAdvanceTimer?.cancel();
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
      // 메뉴얼한 _showBoardingConfirmDialog() 대신 자동으로 탑승 처리
      await _stopCamera(immediate: true);
      if (!mounted) return;
      if (context.mounted) {
        Navigator.pushReplacementNamed(context, '/subway_status');
      }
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
            height: 6,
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
