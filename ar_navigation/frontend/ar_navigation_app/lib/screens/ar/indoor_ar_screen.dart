import 'dart:async';

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../search/models/route_api_models.dart';
import '../search/services/route_realtime_adapter.dart';
import '../search/services/route_realtime_loader.dart';
import 'models/route_step.dart';
import '../transport/subway_check_dialogs.dart';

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

  String? _currentSubTarget; // 현재 안내 중인 세부 목적지
  bool _isHandlingBack = false;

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
}

@override
void dispose() {
  WidgetsBinding.instance.removeObserver(this);
  _realtimeTimer?.cancel();
  _stopCamera();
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

  /// 카메라 초기화 및 설정
  Future<void> _prepareCamera() async {
    if (_isInitializing ||
        (_cameraController != null && _cameraController!.value.isInitialized)) {
      return;
    }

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

      final cameras = await availableCameras();
      if (cameras.isEmpty) return;

      _cameraController = CameraController(
        cameras.first,
        ResolutionPreset.max,
        enableAudio: false,
      );

      await _cameraController!.initialize();
      if (!mounted) return;

      // 프리뷰 즉시 표시를 위해 우선 상태 업데이트
      setState(() {
        _isCameraInitialized = true;
        _cameraPermissionDenied = false;
      });

      // 하드웨어 설정 최적화 (비동기 처리)
      _optimizeCameraSettings(force: true);
    } catch (e) {
      debugPrint("❌ Camera Initialization Error: $e");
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
  Future<void> _stopCamera() async {
    if (_cameraController != null) {
      try {
        await _cameraController!.dispose();
      } catch (e) {
        debugPrint("⚠️ Camera Disposal Error: $e");
      }
      _cameraController = null;
      if (mounted) setState(() => _isCameraInitialized = false);
    }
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
  Widget _buildTopOverlay() => Positioned(
    top: 10,
    left: 20,
    right: 20, // Adjusted from 60 to 10 for SafeArea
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
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 20),
            decoration: AppDecorations.notice.copyWith(
              color: Colors.black.withOpacity(0.6),
            ),
            child: Column(
              children: [
                Text(
                  _currentSubTarget ??
                      (widget.mode == 'exit_transfer'
                          ? "출구 및 환승 안내"
                          : (widget.entranceName ?? "지하철 승강장 안내")),
                  style: AppTextStyles.white16Bold,
                ),
                const SizedBox(height: 4),
                const Text(
                  "화살표를 따라 이동하세요",
                  style: AppTextStyles.white12SemiBold,
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  /// 화면 중앙 AR 방향 지시 화살표
  Widget _buildArArrow() => Center(
    child: Icon(
      Icons.navigation_rounded,
      size: 120,
      color: AppColors.primary.withOpacity(0.9),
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
          backgroundColor: Colors.black.withOpacity(0.5),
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
    padding: const EdgeInsets.all(24),
    decoration: AppDecorations.infoPanel,
    child: SafeArea(
      top: false,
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
                    widget.mode == 'exit_transfer' ? '?? ??' : '???',
                    style: AppTextStyles.body12Muted,
                  ),
                  Text(
                    widget.entranceName ??
                        (widget.mode == 'exit_transfer'
                            ? '?? ???'
                            : '??? 2? ??'),
                    style: AppTextStyles.title20Bold,
                  ),
                ],
              ),
              ElevatedButton(
                onPressed: () async {
                  final routeManager = RouteManager.instance;
                  if (routeManager.isActive) {
                    await _stopCamera();
                    if (!mounted) return;
                    await routeManager.nextStep();
                    return;
                  }

                  if (widget.mode == 'exit_transfer') {
                    _goToOutdoorLoading();
                  } else {
                    _showBoardingConfirmDialog();
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  RouteManager.instance.isActive
                      ? '??'
                      : (widget.mode == 'exit_transfer' ? '?? ??' : '?? ??'),
                  style: const TextStyle(color: Colors.white),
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
                  label: '1? ??',
                  onTap: () => _startSpecificGuidance('??? 1? ?? ??'),
                ),
                _QuickGuideItem(
                  icon: Icons.edit_note_rounded,
                  label: '?? ??',
                  onTap: _showManualExitInput,
                ),
                _QuickGuideItem(
                  icon: Icons.sync,
                  label: '8?? ??',
                  onTap: () => _startSpecificGuidance('8?? ?? ??'),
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
    setState(() => _currentSubTarget = target);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("[$target] 로의 AR 안내를 시작합니다."),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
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
          Navigator.pop(context);
          await _stopCamera();
          if (!mounted) return;
          Navigator.pushReplacementNamed(context, '/subway_status');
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
              backgroundColor: AppColors.primary.withOpacity(0.1),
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
