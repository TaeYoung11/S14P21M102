import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:camera/camera.dart';
import '../../css_style.dart';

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

// WidgetsBindingObserver를 추가하여 앱의 생명주기(백그라운드 전환 등)를 감지합니다.
class _OutdoorArScreenState extends State<OutdoorArScreen> with WidgetsBindingObserver {
  double remainingDistance = 450.5;
  String directionMessage = "지하철역 입구로 이동하세요";

  Position? _currentPosition;
  WebViewController? _miniMapController;
  bool _isMapReady = false;

  // Camera 관련 변수
  CameraController? _cameraController;
  bool _cameraInitialized = false;
  bool _cameraPermissionDenied = false;

  @override
  void initState() {
    super.initState();
    // 생명주기 관찰자 등록
    WidgetsBinding.instance.addObserver(this);
    
    _initializeMiniMap();
    _updateCurrentLocation();
    
    // 초기 진입 시 활성화 상태라면 카메라 준비
    if (widget.isActive) {
      _prepareCamera();
    }
  }

  // 앱의 상태가 변할 때 호출 (홈 화면으로 나가거나 다시 돌아올 때)
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;

    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      // 앱이 백그라운드로 가면 카메라 해제
      _stopCamera();
    } else if (state == AppLifecycleState.resumed) {
      // 앱으로 돌아왔을 때 이 탭이 활성화 상태라면 카메라 재시작
      if (widget.isActive) {
        _prepareCamera();
      }
    }
  }

  // 상위 위젯(MainHolder)에서 isActive 값이 변경될 때 호출
  @override
  void didUpdateWidget(OutdoorArScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive) {
      if (widget.isActive) {
        _prepareCamera();
      } else {
        _stopCamera();
      }
    }
  }

  @override
  void dispose() {
    // 관찰자 해제 및 카메라 자원 반납
    WidgetsBinding.instance.removeObserver(this);
    _stopCamera();
    super.dispose();
  }

  // --- 카메라 제어 로직 ---
  Future<void> _prepareCamera() async {
    if (_cameraController != null) return; // 이미 초기화됨

    final status = await Permission.camera.request();
    if (!status.isGranted) {
      setState(() {
        _cameraPermissionDenied = true;
      });
      return;
    }

    try {
      final cameras = await availableCameras();
      if (cameras.isNotEmpty) {
        _cameraController = CameraController(
          cameras.first,
          ResolutionPreset.medium, // 배터리 효율을 위해 중간 화질 권장
          enableAudio: false,      // 오디오 미사용으로 불필요한 권한 방지
        );
        await _cameraController!.initialize();
        if (!mounted) return;
        setState(() {
          _cameraInitialized = true;
          _cameraPermissionDenied = false;
        });
      }
    } catch (e) {
      debugPrint("Camera Error: $e");
    }
  }

  Future<void> _stopCamera() async {
    if (_cameraController != null) {
      await _cameraController!.dispose();
      _cameraController = null;
      if (mounted) {
        setState(() {
          _cameraInitialized = false;
        });
      }
    }
  }

  // --- 위치 및 미니맵 로직 (기존 유지) ---
  Future<void> _updateCurrentLocation() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return;

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (!mounted) return;
      setState(() => _currentPosition = position);
      _updateMiniMap();
    } catch (_) {}
  }

  Future<void> _initializeMiniMap() async {
    final kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    if (kakaoApiKey.isEmpty) return;

    final controller = WebViewController();
    controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    controller.setBackgroundColor(const Color(0x00000000));
    
    if (controller.platform is AndroidWebViewController) {
      final androidController = controller.platform as AndroidWebViewController;
      androidController.setMixedContentMode(MixedContentMode.alwaysAllow);
    }
    
    controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) async {
          if (!mounted) return;
          setState(() => _isMapReady = true);
          _updateMiniMap();
        },
      ),
    );

    setState(() => _miniMapController = controller);
    controller.loadHtmlString(_buildMiniMapHtml(kakaoApiKey));
  }

  String _buildMiniMapHtml(String apiKey) {
    return '''
<!DOCTYPE html>
<html>
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <script type="text/javascript" src="https://dapi.kakao.com/v2/maps/sdk.js?autoload=false&appkey=$apiKey"></script>
    <style>html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; }</style>
  </head>
  <body>
    <div id="map"></div>
    <script>
      let map = null; let currentMarker = null; let destinationMarker = null;
      function initMap() {
        const container = document.getElementById('map');
        map = new kakao.maps.Map(container, { center: new kakao.maps.LatLng(37.5665, 126.9780), level: 3 });
      }
      function updateMarkers(currentLat, currentLng, destLat, destLng) {
        if (!map) return;
        if (currentMarker) currentMarker.setMap(null);
        currentMarker = new kakao.maps.Marker({ position: new kakao.maps.LatLng(currentLat, currentLng), map: map });
        if (destLat && destLng) {
          if (destinationMarker) destinationMarker.setMap(null);
          destinationMarker = new kakao.maps.Marker({ position: new kakao.maps.LatLng(destLat, destLng), map: map });
        }
        map.setCenter(new kakao.maps.LatLng(currentLat, currentLng));
      }
      kakao.maps.load(() => { initMap(); });
    </script>
  </body>
</html>''';
  }

  Future<void> _updateMiniMap() async {
    if (!_isMapReady || _miniMapController == null || _currentPosition == null) return;
    double destLat = widget.destinationPosition?.latitude ?? _currentPosition!.latitude + 0.005;
    double destLng = widget.destinationPosition?.longitude ?? _currentPosition!.longitude + 0.005;
    await _miniMapController!.runJavaScript('updateMarkers(${_currentPosition!.latitude}, ${_currentPosition!.longitude}, $destLat, $destLng);');
  }

  // --- UI 구성 ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // 1. AR 카메라 프리뷰
          _buildCameraView(),

          // 2. AR 오버레이 가이드
          _buildArOverlay(),

          // 3. 상단 내비게이션
          _buildTopNav(),

          // 4. 미니맵
          Positioned(bottom: 120, left: 20, child: _buildMiniMap()),

          // 5. 하단 정보 패널
          Positioned(bottom: 0, left: 0, right: 0, child: _buildInfoPanel()),

          // 6. 목적지 근접 알림
          if (remainingDistance < 50) _buildProximityAlert(),
        ],
      ),
    );
  }

  Widget _buildCameraView() {
    if (_cameraPermissionDenied) {
      return Container(
        color: Colors.black,
        child: const Center(child: Text('카메라 권한이 필요합니다.', style: AppTextStyles.white16)),
      );
    }
    if (_cameraInitialized && widget.isActive && _cameraController != null) {
      return SizedBox.expand(child: CameraPreview(_cameraController!));
    }
    return Container(
      color: Colors.black,
      child: const Center(child: CircularProgressIndicator(color: AppColors.primary)),
    );
  }

  Widget _buildTopNav() {
    return Positioned(
      top: 50, left: 20, right: 20,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            onTap: () => Navigator.maybePop(context),
            child: CircleAvatar(
              backgroundColor: Colors.white.withValues(alpha: 0.8),
              child: const Icon(Icons.arrow_back, color: Colors.black),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: AppDecorations.arBadge,
            child: Text(widget.destination ?? "목적지 안내", style: AppTextStyles.white16),
          ),
          CircleAvatar(
            backgroundColor: Colors.white.withValues(alpha: 0.8),
            child: const Icon(Icons.settings, color: Colors.black),
          ),
        ],
      ),
    );
  }

  Widget _buildArOverlay() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.navigation,
            size: 100,
            color: Colors.blueAccent.withValues(alpha: 0.7),
          ),
          const Text("300m 앞 우회전", style: AppTextStyles.white20Bold),
        ],
      ),
    );
  }

  Widget _buildMiniMap() {
    return Container(
      width: 120, height: 120,
      decoration: AppDecorations.miniMapBox,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: _miniMapController == null
            ? const Center(child: CircularProgressIndicator())
            : WebViewWidget(controller: _miniMapController!),
      ),
    );
  }

  Widget _buildInfoPanel() {
    return Container(
      height: 100,
      decoration: AppDecorations.infoPanel,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _infoColumn("남은 거리", "${remainingDistance}m"),
          const VerticalDivider(indent: 30, endIndent: 30),
          _infoColumn("예상 시간", "약 6분"),
        ],
      ),
    );
  }

  Widget _infoColumn(String label, String value) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(label, style: AppTextStyles.body12Muted),
        Text(value, style: AppTextStyles.title20Bold),
      ],
    );
  }

  Widget _buildProximityAlert() {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 40),
        padding: const EdgeInsets.all(20),
        decoration: AppDecorations.proximityAlert,
        child: const Text("50m 이내 진입!\n지하철역 입구로 내려가세요.", textAlign: TextAlign.center, style: AppTextStyles.white18),
      ),
    );
  }
}