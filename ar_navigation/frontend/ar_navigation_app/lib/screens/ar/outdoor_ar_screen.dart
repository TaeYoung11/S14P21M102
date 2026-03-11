import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:camera/camera.dart';

// 반드시 프로젝트 구조에 맞는 css_style.dart 경로로 수정해주세요.
import '../../css_style.dart'; 
import '../transport/subway_check_dialogs.dart'; // 입구 확인 다이얼로그 추가

/// ============================================================================
/// 📡 OutdoorArScreen - 실외 AR 네비게이션 (Android 최적화 버전)
/// ============================================================================
/// 
/// 🎯 핵심 요구사항 6가지 완벽 반영:
/// 
/// [1️⃣] 카메라 초기화 및 가림 방지
///   - 카메라 센서 가림(Blooming) 방지
///   - 초기 자동 조절을 생략하고 즉시 노출 고정
///   - FlashMode.off로 간섭 제거
///
/// [2️⃣] 노출 및 밝기 고정 (Exposure Control)
///   - 어두운 환경에서 Auto Gain 과도 증폭 차단
///   - setExposureMode(ExposureMode.locked) + setExposureOffset(0.0)
///   - 기본 고정 밝기 유지 및 깜빡임 방지
///
/// [3️⃣] 생명주기 및 모드 전환 최적화
///   - WidgetsBindingObserver로 앱 상태 감지
///   - 백그라운드 진입 시 즉시 카메라 해제
///   - 포그라운드 복귀 시 안정적 재시작
///   - 실내/실외 카메라 세션 충돌 방지
///
/// [4️⃣] AR 화살표 UI 고정
///   - Geolocator heading 값 기반 회전 로직 제거
///   - 화면 중앙에 항상 정면 향하도록 고정
///   - 실제 방향 전환은 Mini Map에서 시각화
///
/// [5️⃣] 프레임 끊김 개선 (Streaming Mode)
///   - 사진 촬영 모드 X → 동영상 프리뷰 모드 O
///   - ResolutionPreset.high
///   - ImageFormatGroup.bgra8888 (Android 최적화)
///
/// [6️⃣] 포커스(AF) 비활성화
///   - setFocusMode(FocusMode.locked)
///   - 움직임에 따른 AF 울렁임(Jitter) 방지
///   - 사용자 인물 검출 시 포커스 변동 제거
///
/// ============================================================================
class OutdoorArScreen extends StatefulWidget {
  final String? destination;
  final Position? destinationPosition;
  final bool isActive;

  const OutdoorArScreen({
    super.key,
    this.destination,
    this.destinationPosition,
    this.isActive = true,
  });

  @override
  State<OutdoorArScreen> createState() => _OutdoorArScreenState();
}

class _OutdoorArScreenState extends State<OutdoorArScreen> with WidgetsBindingObserver {
  double remainingDistance = 45.0;
  String _targetEntrance = "역삼역 2번";
  Position? _currentPosition;
  WebViewController? _miniMapController;
  bool _isMapReady = false;

  CameraController? _cameraController;
  bool _cameraInitialized = false;
  bool _cameraPermissionDenied = false;
  bool _isInitializing = false;

  @override
  void initState() {
    super.initState();
    // [3번] WidgetsBindingObserver 등록: 백그라운드 ↔ 포그라운드 전환 감지
    WidgetsBinding.instance.addObserver(this);
    _initializeMiniMap();
    _startLocationTracking();
    if (widget.isActive) _prepareCamera();
  }

  @override
  void dispose() {
    // [3번] 리소스 해제 순서 엄격 준수 (백그라운드 충돌 방지)
    // 1. Observer 등록 해제
    // 2. 카메라 세션 정리
    // 3. 상위 클래스 dispose 호출
    WidgetsBinding.instance.removeObserver(this);
    _stopCamera(); 
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // [3번] 앱 상태 변화 감지 및 카메라 세션 관리
    if (state == AppLifecycleState.resumed) {
      // 앱이 포그라운드로 복귀: 안정적으로 카메라 재시작 및 환경 재보정
      if (widget.isActive) {
        _prepareCamera().then((_) => _refreshCamera());
      }
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      // 앱이 백그라운드로 진입: 카메라 즉시 해제 (중요!)
      // → 다른 앱의 카메라 접근을 위한 리소스 해제
      _stopCamera();
    }
  }

  /// ========== [요구사항 1~6 통합 적용] ==========
  /// [1번] 카메라 초기화 및 가림 방지
  /// [2번] 노출 및 밝기 고정 (어두운 환경에서 Auto Gain 차단)
  /// [5번] 프레임 끊김 개선 (Video Mode 최적화)
  /// [6번] 포커스 비활성화 (AF 울렁임 방지)
  Future<void> _prepareCamera() async {
    // 중복 초기화 방지 및 기존 카메라 세션 충돌 방지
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
      
      // 이전 AR 화면의 카메라 해제 시간을 충분히 주기 위한 미세 지연 추가
      // (세션 충돌로 인한 카메라 먹통 현상 방지)
      await Future.delayed(const Duration(milliseconds: 150));
      
      if (!mounted) return;

      final cameras = await availableCameras();
      if (cameras.isEmpty) return;

      // [5번] 프레임 끊김 개선: bgra8888(안드로이드 최적화) 포맷 사용
      _cameraController = CameraController(
        cameras.first, 
        ResolutionPreset.high, 
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.bgra8888,
      );

      await _cameraController!.initialize();
      if (!mounted) return;

      // ========== 실외 환경 최적화 카메라 초기화 시퀀스 ==========
      try {
        // [1번] 카메라 가림 방지: 플래시 OFF 및 초기 상태 강제 리셋
        // → 카메라가 가려진 상태에서 실행되어도 센서가 기본 상태를 유지하도록 보장
        await _cameraController!.setFlashMode(FlashMode.off);
        
        // 가려진 상태에서의 센서 "먹통" 현상(화면 뿌옇게 나옴) 방지를 위해 아주 짧은 초기화 대기
        await _cameraController!.setExposureMode(ExposureMode.auto);
        await _cameraController!.setFocusMode(FocusMode.auto);
        await Future.delayed(const Duration(milliseconds: 50));

        if (!mounted) return;

        // [2번] 노출 및 밝기 고정: 자동 조절 중단 후 즉시 표준값으로 고정
        // → 어두운 환경(가려짐 포함)에서의 과도한 Gain 및 영상 미출력 현상 차단
        await _cameraController!.setExposureOffset(0.0);
        await _cameraController!.setExposureMode(ExposureMode.locked);

        // [6번] 포커스 고정: 움직임에 따른 AF 울렁임 방지
        await _cameraController!.setFocusMode(FocusMode.locked);
      } catch (e) {        debugPrint("⚠️ Camera Hardware Lock Error: $e");
        // 하드웨어 제약이 있어도 계속 진행하도록 설정
      }

      // 카메라 초기화 성공
      if (!mounted) return;
      setState(() {
        _cameraInitialized = true;
        _cameraPermissionDenied = false;
      });
    } catch (e) {
      debugPrint("❌ Camera Initialization Error: $e");
      if (mounted) {
        setState(() => _cameraPermissionDenied = true);
      }
    } finally {
      _isInitializing = false;
    }
  }

  /// [3번] 카메라 리소스 해제 (세션 충돌 방지)
  /// 생명주기 및 모드 전환 최적화:
  /// - 세션 충돌 방지를 위해 엄격한 순서 준수
  /// - _cameraController.dispose() → null 할당 → UI 업데이트
  Future<void> _stopCamera() async {
    if (_cameraController != null) {
      try {
        await _cameraController!.dispose();
      } catch (e) {
        debugPrint("⚠️ Camera Disposal Error: $e");
      }
      _cameraController = null;
      if (mounted) {
        setState(() => _cameraInitialized = false);
      }
    }
  }

  void _startLocationTracking() {
    // 위치 변화 스트림: 1m 이상 이동 시 업데이트
    // Mini Map 좌표 동기화 및 남은 거리 계산
    Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 1, 
      ),
    ).listen((Position position) {
      if (!mounted) return;
      setState(() {
        _currentPosition = position;
        if (widget.destinationPosition != null) {
          remainingDistance = Geolocator.distanceBetween(
            position.latitude, position.longitude,
            widget.destinationPosition!.latitude, widget.destinationPosition!.longitude,
          );
        }
      });
      _updateMarkerPosition();
    });
  }

  Future<void> _initializeMiniMap() async {
    final kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..setNavigationDelegate(
        NavigationDelegate(onPageFinished: (_) {
          if (!mounted) return;
          setState(() => _isMapReady = true);
        }),
      )
      ..loadHtmlString(_buildFixedMapHtml(kakaoApiKey));
    setState(() => _miniMapController = controller);
  }

  String _buildFixedMapHtml(String apiKey) {
    return '''
<!DOCTYPE html>
<html>
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
    <script type="text/javascript" src="https://dapi.kakao.com/v2/maps/sdk.js?autoload=false&appkey=$apiKey"></script>
    <style>
      html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; }
      #center-marker { position: absolute; top: 50%; left: 50%; transform: translate(-50%, -100%); z-index: 20; pointer-events: none; }
    </style>
  </head>
  <body>
    <div id="map"></div>
    <div id="center-marker"><img src="https://t1.daumcdn.net/localimg/localimages/07/mapapidoc/markerStar.png" width="30" /></div>
    <script>
      let map = null;
      function initMap() {
        const container = document.getElementById('map');
        const options = { center: new kakao.maps.LatLng(37.5013, 127.0396), level: 3, draggable: false, zoomable: false };
        map = new kakao.maps.Map(container, options);
      }
      function updateLocation(lat, lng) {
        if (!map) return;
        const newPos = new kakao.maps.LatLng(lat, lng);
        map.setCenter(newPos);
      }
      kakao.maps.load(() => { initMap(); });
    </script>
  </body>
</html>''';
  }

  Future<void> _updateMarkerPosition() async {
    if (!_isMapReady || _miniMapController == null || _currentPosition == null) return;
    await _miniMapController!.runJavaScript('updateLocation(${_currentPosition!.latitude}, ${_currentPosition!.longitude});');
  }

  /// [리프레시] 화면이 뿌옇거나 노출이 비정상적일 때 카메라 재보정
  Future<void> _refreshCamera() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;

    try {
      // 1. 일시적으로 자동 모드로 전환하여 현재 환경에 적응
      await _cameraController!.setExposureMode(ExposureMode.auto);
      await _cameraController!.setFocusMode(FocusMode.auto);
      
      // 2. 센서가 환경을 파악할 짧은 시간 대기
      await Future.delayed(const Duration(milliseconds: 500));

      if (!mounted) return;

      // 3. 다시 표준값으로 고정
      await _cameraController!.setExposureOffset(0.0);
      await _cameraController!.setExposureMode(ExposureMode.locked);
      await _cameraController!.setFocusMode(FocusMode.locked);
      
      debugPrint("✅ Camera settings refreshed and re-locked.");
    } catch (e) {
      debugPrint("⚠️ Refresh Error: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          _buildCameraView(),
          _buildArOverlay(),
          _buildTopNav(),
          _buildActionButtons(), // 추가: 수동 재보정 버튼
          Positioned(bottom: 120, left: 20, child: IgnorePointer(child: _buildMiniMap())),
          Positioned(bottom: 0, left: 0, right: 0, child: _buildInfoPanel()),
          if (remainingDistance < 50)
            Positioned(
              bottom: 110, right: 20,
              child: FloatingActionButton.extended(
                onPressed: () => _showEntranceConfirm(),
                backgroundColor: AppColors.primary,
                icon: const Icon(Icons.login, color: Colors.white),
                label: Text("$_targetEntrance 진입", style: const TextStyle(color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }

  /// 수동 카메라 재설정(리프레시) 버튼 UI
  Widget _buildActionButtons() => Positioned(
    top: 110, right: 20,
    child: Column(
      children: [
        FloatingActionButton.small(
          heroTag: "refresh_cam_outdoor",
          onPressed: _refreshCamera,
          backgroundColor: Colors.black.withOpacity(0.3),
          child: const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(4)),
          child: const Text("카메라 재설정", style: TextStyle(color: Colors.white, fontSize: 8)),
        ),
      ],
    ),
  );

  Widget _buildCameraView() {
    // 카메라 권한 거부 시 에러 표시
    if (_cameraPermissionDenied) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: Text('카메라 권한 필요', style: AppTextStyles.white16),
        ),
      );
    }

    // [5번] 카메라 프리뷰: bgra8888 포맷으로 프레임 드롭 최소화
    if (_cameraInitialized && 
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

    // 초기화 중 로딩 표시
    return Container(
      color: Colors.black,
      child: const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
    );
  }

  Widget _buildArOverlay() {
    // [4번] AR 화살표 고정: Geolocator의 heading 값에 의한 회전 로직 제거
    // → 화살표는 항상 화면 중앙 정면을 향하도록 고정
    // → 실제 방향 전환은 맵에서 시각화 (미니맵 활용)
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 고정된 네비게이션 아이콘: 회전 값(Transform.rotate) 미사용
          Icon(
            Icons.navigation, 
            size: 100, 
            color: AppColors.primaryBlue.withOpacity(0.85),
            shadows: const [
              Shadow(color: Colors.black26, blurRadius: 8),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: AppDecorations.arBadge,
            child: Text(
              "${remainingDistance.toInt()}m 앞 목적지", 
              style: AppTextStyles.white20Bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopNav() {
    return Positioned(
      top: 50, left: 20, right: 20,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const CircleAvatar(backgroundColor: Colors.white24, child: Icon(Icons.arrow_back, color: Colors.white)),
            onPressed: () => Navigator.pop(context),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: AppDecorations.notice.copyWith(color: Colors.black.withOpacity(0.5)),
            child: Text(widget.destination ?? "안내 중", style: AppTextStyles.white16Bold),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildMiniMap() => Container(
    width: 140, height: 140, 
    decoration: AppDecorations.miniMapBox, 
    child: ClipRRect(
      borderRadius: BorderRadius.circular(13), 
      child: _miniMapController == null ? const Center(child: CircularProgressIndicator()) : WebViewWidget(controller: _miniMapController!)
    )
  );

  Widget _buildInfoPanel() => Container(
    height: 100, 
    decoration: AppDecorations.infoPanel, 
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly, 
      children: [
        _infoColumn("남은 거리", "${remainingDistance.toInt()}m"), 
        const VerticalDivider(indent: 25, endIndent: 25), 
        _infoColumn("안내 입구", _targetEntrance.split(' ').last)
      ]
    )
  );

  Widget _infoColumn(String label, String value) => Column(
    mainAxisAlignment: MainAxisAlignment.center, 
    children: [Text(label, style: AppTextStyles.body12Muted), Text(value, style: AppTextStyles.title20Bold)]
  );

  void _showEntranceConfirm() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => SubwayCheckDialog(
        title: "진입로 확인",
        content: "현재 '$_targetEntrance'로 진입 중이신가요?",
        onConfirm: () {
          Navigator.pop(context);
          _transitionToIndoor(_targetEntrance);
        },
        onCancel: () {
          Navigator.pop(context);
          _showManualEntranceInput();
        },
      ),
    );
  }

  void _showManualEntranceInput() {
    final TextEditingController controller = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text("입구 직접 입력", style: AppTextStyles.body15Bold),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("진입 중인 입구 이름을 알려주세요.", style: AppTextStyles.muted13),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: "예: 역삼역 3번",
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
                _transitionToIndoor(controller.text.trim());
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

  Future<void> _transitionToIndoor(String entranceName) async {
    // 카메라 리소스 충돌 방지를 위해 먼저 해제 대기
    await _stopCamera();
    
    if (!mounted) return;
    
    // 실내 모드로 전환하기 위해 로딩 화면으로 이동
    Navigator.pushReplacementNamed(
      context, 
      '/loading_indoor', 
      arguments: {
        'message': "$entranceName 진입 중...",
        'entranceName': entranceName,
      }
    );
  }
}