import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../css_style.dart';
import '../transport/subway_check_dialogs.dart';

class IndoorArScreen extends StatefulWidget {
  final String? entranceName;
  final String? mode; 

  const IndoorArScreen({super.key, this.entranceName, this.mode});

  @override
  State<IndoorArScreen> createState() => _IndoorArScreenState();
}

class _IndoorArScreenState extends State<IndoorArScreen> with WidgetsBindingObserver {
  CameraController? _cameraController;
  bool _isCameraInitialized = false;
  bool _cameraPermissionDenied = false;
  bool _isInitializing = false;
  String? _currentSubTarget; 

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prepareCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopCamera();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _prepareCamera().then((_) => _refreshCamera());
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _stopCamera();
    }
  }

  Future<void> _prepareCamera() async {
    if (_isInitializing || (_cameraController != null && _cameraController!.value.isInitialized)) {
      return;
    }

    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (mounted) setState(() => _cameraPermissionDenied = true);
      return;
    }

    try {
      _isInitializing = true;
      await Future.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;

      final cameras = await availableCameras();
      if (cameras.isEmpty) return;

      _cameraController = CameraController(
        cameras.first,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.bgra8888,
      );

      await _cameraController!.initialize();
      if (!mounted) return;

      try {
        await _cameraController!.setFlashMode(FlashMode.off);
        await _cameraController!.setExposureMode(ExposureMode.auto);
        await _cameraController!.setFocusMode(FocusMode.auto);
        await Future.delayed(const Duration(milliseconds: 50));

        if (!mounted) return;

        await _cameraController!.setExposureOffset(0.0);
        await _cameraController!.setExposureMode(ExposureMode.locked);
        await _cameraController!.setFocusMode(FocusMode.locked);
      } catch (e) {
        debugPrint("⚠️ Camera Hardware Lock Error: $e");
      }

      if (!mounted) return;
      setState(() {
        _isCameraInitialized = true;
        _cameraPermissionDenied = false;
      });
    } catch (e) {
      debugPrint("❌ Camera Initialization Error: $e");
      if (mounted) setState(() => _cameraPermissionDenied = true);
    } finally {
      _isInitializing = false;
    }
  }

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

  Future<void> _refreshCamera() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;
    try {
      await _cameraController!.setExposureMode(ExposureMode.auto);
      await _cameraController!.setFocusMode(FocusMode.auto);
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      await _cameraController!.setExposureOffset(0.0);
      await _cameraController!.setExposureMode(ExposureMode.locked);
      await _cameraController!.setFocusMode(FocusMode.locked);
    } catch (e) {
      debugPrint("⚠️ Refresh Error: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        _goBack();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            _buildCameraView(),
            _buildTopOverlay(),
            _buildArArrow(),
            _buildActionButtons(),
            Positioned(bottom: 0, left: 0, right: 0, child: _buildInfoPanel()),
          ],
        ),
      ),
    );
  }

  void _goBack() async {
    await _stopCamera();
    if (!mounted) return;
    Navigator.pop(context);
  }

  Widget _buildTopOverlay() => Positioned(
    top: 60, left: 20, right: 20, 
    child: Row(
      children: [
        IconButton(
          icon: const CircleAvatar(backgroundColor: Colors.white24, child: Icon(Icons.arrow_back, color: Colors.white)),
          onPressed: _goBack,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 20), 
            decoration: AppDecorations.notice.copyWith(color: Colors.black.withOpacity(0.6)), 
            child: Column(
              children: [
                Text(
                  _currentSubTarget ?? (widget.mode == 'exit_transfer' ? "출구 및 환승 안내" : (widget.entranceName ?? "지하철 승강장 안내")), 
                  style: AppTextStyles.white16Bold
                ), 
                const SizedBox(height: 4), 
                const Text("화살표를 따라 이동하세요", style: AppTextStyles.white12SemiBold)
              ]
            )
          ),
        ),
      ],
    )
  );

  Widget _buildArArrow() => Center(
    child: Icon(
      Icons.navigation_rounded, 
      size: 120, 
      color: AppColors.primary.withOpacity(0.9), 
      shadows: const [Shadow(color: Colors.black45, blurRadius: 15)],
    ),
  );

  Widget _buildActionButtons() => Positioned(
    top: 130, right: 20,
    child: Column(
      children: [
        FloatingActionButton.small(
          heroTag: "refresh_cam_indoor",
          onPressed: _refreshCamera,
          backgroundColor: Colors.black.withOpacity(0.5),
          child: const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(4)),
          child: const Text("카메라 재설정", style: TextStyle(color: Colors.white, fontSize: 9)),
        ),
      ],
    ),
  );

  Widget _buildCameraView() {
    if (_cameraPermissionDenied) return _errorView('카메라 권한이 필요합니다');
    if (_isCameraInitialized && _cameraController != null && _cameraController!.value.isInitialized) {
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
    return const Center(child: CircularProgressIndicator(color: AppColors.primary));
  }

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
                  Text(widget.mode == 'exit_transfer' ? "현재 위치" : "목적지", style: AppTextStyles.body12Muted),
                  Text(widget.mode == 'exit_transfer' ? "잠실역 승강장" : "역삼역 2번 출구", style: AppTextStyles.title20Bold),
                ],
              ),
              ElevatedButton(
                onPressed: () {
                  if (widget.mode == 'exit_transfer') {
                    // 출구/환승 모드일 때는 실외 모드로 전환하기 위해 실외 로딩 화면으로 이동
                    _goToOutdoorLoading();
                  } else {
                    // 일반 실내 모드일 때는 '탑승 확인' 다이얼로그 표시
                    _showBoardingConfirmDialog();
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  widget.mode == 'exit_transfer' ? "안내 종료" : "탑승 확인", 
                  style: const TextStyle(color: Colors.white)
                ),
              ),
            ],
          ),
          if (widget.mode == 'exit_transfer') ...[
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _QuickGuideItem(
                  icon: Icons.exit_to_app, 
                  label: "1번 출구", 
                  onTap: () => _startSpecificGuidance("잠실역 1번 출구 안내"),
                ),
                _QuickGuideItem(
                  icon: Icons.edit_note_rounded, 
                  label: "직접 입력", 
                  onTap: _showManualExitInput,
                ),
                _QuickGuideItem(
                  icon: Icons.sync, 
                  label: "8호선 환승", 
                  onTap: () => _startSpecificGuidance("8호선 환승 안내"),
                ),
              ],
            )
          ]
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
      arguments: "실외 모드로 전환 중..."
    );
  }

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
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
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
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text("확인", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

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
    child: Center(child: Text(msg, style: const TextStyle(color: Colors.white))),
  );
}

class _QuickGuideItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickGuideItem({required this.icon, required this.label, required this.onTap});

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
            Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black87)),
          ],
        ),
      ),
    );
  }
}
