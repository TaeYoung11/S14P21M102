import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:camera/camera.dart';

import '../../css_style.dart';
import './widgets/status_modal.dart';
import '../transition/loading_screen.dart'; // 로딩 화면 경로 확인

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
  // 상태 변수
  double remainingDistance = 45.0; // 50m 미만으로 초기 설정 (테스트용)
  String _targetEntrance = "역삼역 2번";
  double? _destLat;
  double? _destLng;

  Position? _currentPosition;
  WebViewController? _miniMapController;
  bool _isMapReady = false;

  CameraController? _cameraController;
  bool _cameraInitialized = false;
  bool _cameraPermissionDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    
    // 초기 목적지 좌표 설정
    _destLat = widget.destinationPosition?.latitude;
    _destLng = widget.destinationPosition?.longitude;

    _initializeMiniMap();
    _updateCurrentLocation();
    
    if (widget.isActive) {
      _prepareCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopCamera();
    super.dispose();
  }

  // --- 카메라 제어 로직 ---
  Future<void> _prepareCamera() async {
    if (_cameraController != null) return;
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      setState(() => _cameraPermissionDenied = true);
      return;
    }
    try {
      final cameras = await availableCameras();
      if (cameras.isNotEmpty) {
        _cameraController = CameraController(cameras.first, ResolutionPreset.medium, enableAudio: false);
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
      if (mounted) setState(() => _cameraInitialized = false);
    }
  }

  // --- 위치 및 지도 연동 로직 ---
  Future<void> _updateCurrentLocation() async {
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
    final controller = WebViewController();
    controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    controller.setBackgroundColor(const Color(0x00000000));
    
    controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) {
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
    // 목적지 좌표가 없으면 현재 위치 근처 임의 지점 설정
    double dLat = _destLat ?? _currentPosition!.latitude + 0.002;
    double dLng = _destLng ?? _currentPosition!.longitude + 0.002;
    
    await _miniMapController!.runJavaScript(
      'updateMarkers(${_currentPosition!.latitude}, ${_currentPosition!.longitude}, $dLat, $dLng);'
    );
  }

  // --- 이벤트 핸들러 ---
  // 진입하기 버튼 클릭 시 호출될 함수
  void _enterSubway() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const ModeLoadingScreen(
          message: "실내 위치 시스템으로 전환 중입니다...",
          nextRoute: '/indoor_ar', // router.dart에 정의된 실내 AR 경로
        ),
      ),
    );
  }

  // 변경하기 버튼 클릭 시 호출될 함수
  void _handleEntranceChange() {
    StatusModal.showEntranceInputPicker(
      context: context,
      onSubmitted: (newEntrance) {
        setState(() {
          _targetEntrance = "역삼역 $newEntrance";
        });
        // 직접 입력 시에는 임의의 좌표로 지도 마커를 살짝 이동 (시뮬레이션)
        _updateMiniMap(); 
      },
    );
  }

  // --- UI 빌드 ---
  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      body: Stack(
        children: [
          _buildCameraView(),
          _buildArOverlay(),
          _buildTopNav(),
          Positioned(bottom: 120 + bottomInset, left: 20, child: _buildMiniMap()),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _buildInfoPanel(bottomInset),
          ),

          // 입구 진입 버튼
          if (remainingDistance < 50)
            Positioned(
              bottom: 110 + bottomInset,
              right: 20,
              child: FloatingActionButton.extended(
                onPressed: () => StatusModal.showEntranceConfirm(
                  context: context,
                  entranceName: _targetEntrance,
                  onConfirm: _enterSubway, // 진입하기 클릭 시 로딩 화면으로!
                  onChange: _handleEntranceChange, // 변경하기 클릭 시 입력창으로!
                ),
                backgroundColor: AppColors.primary,
                icon: const Icon(Icons.login, color: Colors.white),
                label: Text("$_targetEntrance 진입", style: const TextStyle(color: Colors.white)),
              ),
            ),

          if (remainingDistance < 10) _buildGpsWeakOverlay(),
        ],
      ),
    );
  }

  Widget _buildCameraView() {
    if (_cameraPermissionDenied) {
      return Container(color: Colors.black, child: const Center(child: Text('카메라 권한 필요', style: AppTextStyles.white16)));
    }
    if (_cameraInitialized && widget.isActive && _cameraController != null) {
      return SizedBox.expand(child: CameraPreview(_cameraController!));
    }
    return Container(color: Colors.black, child: const Center(child: CircularProgressIndicator(color: AppColors.primary)));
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
          const Text("150m 앞 목적지", style: AppTextStyles.white20Bold),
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

  Widget _buildInfoPanel(double bottomInset) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset),
      decoration: AppDecorations.infoPanel,
      child: SizedBox(
        height: 100,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _infoColumn("남은 거리", "${remainingDistance}m"),
            const VerticalDivider(indent: 30, endIndent: 30),
            _infoColumn("안내 입구", _targetEntrance.split(' ').last),
          ],
        ),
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

  Widget _buildGpsWeakOverlay() {
    return Container(
      color: Colors.black.withValues(alpha: 0.6),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.location_off, color: Colors.white, size: 60),
            const SizedBox(height: 20),
            const Text("GPS 신호가 약합니다.\n표지판을 확인하세요.", textAlign: TextAlign.center, style: AppTextStyles.white18),
            const SizedBox(height: 30),
            ElevatedButton(onPressed: () => setState(() => remainingDistance = 45), child: const Text("확인"))
          ],
        ),
      ),
    );
  }
}