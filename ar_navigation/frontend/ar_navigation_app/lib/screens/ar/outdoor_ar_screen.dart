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

  const OutdoorArScreen({super.key, this.destination, this.destinationPosition});

  @override
  _OutdoorArScreenState createState() => _OutdoorArScreenState();
}

class _OutdoorArScreenState extends State<OutdoorArScreen> {
  double remainingDistance = 450.5; // 남은 거리 예시
  String directionMessage = "지하철역 입구로 이동하세요";

  Position? _currentPosition;
  WebViewController? _miniMapController;
  bool _isMapReady = false;
  String? _destination;
  Position? _destinationPosition;

  // camera
  CameraController? _cameraController;
  bool _cameraInitialized = false;
  bool _cameraPermissionDenied = false;

  @override
  void initState() {
    super.initState();
    _destination = widget.destination;
    _destinationPosition = widget.destinationPosition;
    _initializeMiniMap();
    _updateCurrentLocation();
    _prepareCamera();
  }

  Future<void> _updateCurrentLocation() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _currentPosition = position;
      });

      _updateMiniMap();
    } catch (_) {
      // 에러 처리
    }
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
          setState(() {
            _isMapReady = true;
          });
          _updateMiniMap();
        },
      ),
    );

    setState(() {
      _miniMapController = controller;
    });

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
    <style>
      html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; }
    </style>
  </head>
  <body>
    <div id="map"></div>
    <script>
      let map = null;
      let currentMarker = null;
      let destinationMarker = null;

      function initMap() {
        const container = document.getElementById('map');
        const options = {
          center: new kakao.maps.LatLng(37.5665, 126.9780),
          level: 3
        };
        map = new kakao.maps.Map(container, options);
      }

      function updateMarkers(currentLat, currentLng, destLat, destLng) {
        if (!map) return;

        // 현재 위치 마커
        if (currentMarker) {
          currentMarker.setMap(null);
        }
        currentMarker = new kakao.maps.Marker({
          position: new kakao.maps.LatLng(currentLat, currentLng),
          map: map
        });

        // 목적지 마커
        if (destLat && destLng) {
          if (destinationMarker) {
            destinationMarker.setMap(null);
          }
          destinationMarker = new kakao.maps.Marker({
            position: new kakao.maps.LatLng(destLat, destLng),
            map: map
          });
        }

        // 지도 중심을 현재 위치로
        map.setCenter(new kakao.maps.LatLng(currentLat, currentLng));
      }

      kakao.maps.load(() => {
        initMap();
      });
    </script>
  </body>
</html>
''';
  }

  Future<void> _updateMiniMap() async {
    if (!_isMapReady || _miniMapController == null || _currentPosition == null) return;

    double destLat = _destinationPosition?.latitude ?? _currentPosition!.latitude + 0.01;
    double destLng = _destinationPosition?.longitude ?? _currentPosition!.longitude + 0.01;

    await _miniMapController!.runJavaScript(
      'updateMarkers(${_currentPosition!.latitude}, ${_currentPosition!.longitude}, $destLat, $destLng);'
    );
  }

  Future<void> _prepareCamera() async {
    final status = await Permission.camera.status;
    if (!status.isGranted) {
      final result = await Permission.camera.request();
      if (!result.isGranted) {
        setState(() {
          _cameraPermissionDenied = true;
        });
        return;
      }
    }

    try {
      final cameras = await availableCameras();
      if (cameras.isNotEmpty) {
        _cameraController = CameraController(cameras.first, ResolutionPreset.medium);
        await _cameraController!.initialize();
        if (!mounted) return;
        setState(() {
          _cameraInitialized = true;
        });
      }
    } catch (e) {
      // camera init error
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // 1. AR 카메라 화면 (바탕)
          _cameraPermissionDenied
              ? Container(
                  color: Colors.black,
                  child: const Center(
                    child: Text('카메라 권한이 필요합니다.', style: AppTextStyles.white16),
                  ),
                )
              : (_cameraInitialized && _cameraController != null
                  ? CameraPreview(_cameraController!)
                  : Container(color: Colors.black,
                      child: const Center(child: CircularProgressIndicator()),
                    )),

          // 2. AR 오버레이 (화살표 및 마커 렌더링 층)
          _buildArOverlay(),

          // 3. 상단 내비게이션 바 (공통 GNB)
          Positioned(top: 50, left: 20, right: 20, child: _buildTopNav()),

          // 4. 미니 2D 지도 (하단 좌측)
          Positioned(bottom: 120, left: 20, child: _buildMiniMap()),

          // 5. 하단 거리 및 방향 정보 패널
          Positioned(bottom: 0, left: 0, right: 0, child: _buildInfoPanel()),

          // 6. 이벤트 알림 (조건부 팝업 - 예: 50m 이내 진입 시)
          if (remainingDistance < 50) _buildProximityAlert(),
        ],
      ),
    );
  }

  // 상단 바 위젯
  Widget _buildTopNav() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        CircleAvatar(
          backgroundColor: Colors.white.withOpacity(0.8),
          child: Icon(Icons.arrow_back),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: AppDecorations.arBadge,
          child: const Text("목적지: 강남역 2번 출구", style: AppTextStyles.white16),
        ),
        CircleAvatar(
          backgroundColor: Colors.white.withOpacity(0.8),
          child: Icon(Icons.settings),
        ),
      ],
    );
  }

  // AR 화살표 레이어 (개념적 구현)
  Widget _buildArOverlay() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.navigation,
            size: 100,
            color: Colors.blueAccent.withOpacity(0.7),
          ),
          const Text("300m 앞 우회전", style: AppTextStyles.white20Bold),
        ],
      ),
    );
  }

  // 미니맵 위젯
  Widget _buildMiniMap() {
    return Container(
      width: 120,
      height: 120,
      decoration: AppDecorations.miniMapBox,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: _miniMapController == null
            ? const Center(child: CircularProgressIndicator())
            : WebViewWidget(controller: _miniMapController!),
      ),
    );
  }

  // 정보 패널
  Widget _buildInfoPanel() {
    return Container(
      height: 100,
      decoration: AppDecorations.infoPanel,
      padding: const EdgeInsets.all(20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          Column(
            children: [
              const Text("남은 거리"),
              Text("${remainingDistance}m", style: AppTextStyles.title20Bold),
            ],
          ),
          const VerticalDivider(),
          Column(
            children: [
              const Text("예상 시간"),
              const Text("약 6분", style: AppTextStyles.title20Bold),
            ],
          ),
        ],
      ),
    );
  }

  // 50m 이내 근접 알림
  Widget _buildProximityAlert() {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 40),
        padding: const EdgeInsets.all(20),
        decoration: AppDecorations.proximityAlert,
        child: const Text(
          "50m 이내 진입! ○번 출구로 내려가세요.",
          textAlign: TextAlign.center,
          style: AppTextStyles.white18,
        ),
      ),
    );
  }
}
