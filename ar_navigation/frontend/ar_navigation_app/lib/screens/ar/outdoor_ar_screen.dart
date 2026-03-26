import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:camera/camera.dart';
import 'package:flutter_compass/flutter_compass.dart';

import '../../css_style.dart';
import '../../services/unity_ar_launcher.dart';
import '../transport/subway_check_dialogs.dart';

/// 실외 AR 네비게이션 화면
/// 카메라 프리뷰 기반의 AR 가이드와 실시간 미니맵을 제공합니다.
class OutdoorArScreen extends StatefulWidget {
  final String? destination;              // 목적지 이름
  final Position? destinationPosition;    // 목적지 위경도 좌표
  final bool isActive;                   // 활성화 여부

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
  double remainingDistance = 45.0;         // 남은 거리 (단위: m)
  String _targetEntrance = "역삼역 2번";     // 목표 입구 명칭
  Position? _currentPosition;              // 실시간 현재 위치
  WebViewController? _miniMapController;   // 카카오맵 컨트롤러
  bool _isMapReady = false;

  CameraController? _cameraController;
  bool _cameraInitialized = false;
  bool _cameraPermissionDenied = false;
  bool _isInitializing = false;
  bool _isSettingCamera = false;
  bool _isContinuousFocusSupported = true;
  bool _isContinuousExposureSupported = true;

  // 나침반 관련 상태
  StreamSubscription<CompassEvent>? _compassSubscription;
  double? _headingDegrees;
  double? _lastHeadingSent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeMiniMap();
    _startLocationTracking();
    _startCompassTracking();
    if (widget.isActive) _prepareCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _compassSubscription?.cancel();
    _stopCamera(); 
    super.dispose();
  }

  /// 실시간 나침반(방향) 추적 시작
  void _startCompassTracking() {
    final stream = FlutterCompass.events;
    if (stream == null) return;

    _compassSubscription = stream.listen((event) {
      final heading = event.heading;
      if (heading == null || !mounted) return;

      // 미세한 변화(1.5도 미만)는 무시하여 성능 및 UI 떨림 최적화
      if (_lastHeadingSent != null) {
        final diff = (heading - _lastHeadingSent!).abs();
        final wrappedDiff = diff > 180 ? 360 - diff : diff;
        if (wrappedDiff < 1.5) return;
      }

      setState(() {
        _headingDegrees = heading;
      });
      _updateHeading();
    });
  }

  /// 미니맵의 현재 위치 마커 방향(나침반) 동기화
  Future<void> _updateHeading() async {
    if (!_isMapReady || _miniMapController == null || _headingDegrees == null) return;
    _lastHeadingSent = _headingDegrees;
    await _miniMapController!.runJavaScript('updateHeading($_headingDegrees);');
  }

  /// 앱 상태 변화에 따른 카메라 자원 관리 (백그라운드 진입 시 해제)
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (widget.isActive) {
        _prepareCamera();
      }
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _stopCamera();
    }
  }

  /// 실외 환경에 최적화된 카메라 설정
  Future<void> _prepareCamera() async {
    if (_isInitializing || (_cameraController != null && _cameraController!.value.isInitialized)) {
      return;
    }

    // 이미 권한이 있다면 request() 호출을 건너뛰어 대기 시간 단축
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

      // 초기 상태 업데이트
      setState(() {
        _cameraInitialized = true;
        _cameraPermissionDenied = false;
      });

      // 지속적 자동 초점 및 노출 설정 (글자 인식 및 최고 화질 유지)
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
    if (_cameraController == null || !_cameraController!.value.isInitialized || _isSettingCamera) return;
    
    _isSettingCamera = true;
    try {
      // 자동 노출 모드 설정 (지속적으로 노출 조절)
      if (force || _cameraController!.value.exposureMode != ExposureMode.auto) {
        try {
          await _cameraController!.setExposureMode(ExposureMode.auto);
        } catch (_) {
          await _cameraController!.setExposureMode(ExposureMode.locked).catchError((e) => null);
        }
      }

      // 자동 초점 모드 설정 (지속적으로 초점 조절)
      if (force || _cameraController!.value.focusMode != FocusMode.auto) {
        try {
          await _cameraController!.setFocusMode(FocusMode.auto);
        } catch (_) {
          await _cameraController!.setFocusMode(FocusMode.locked).catchError((e) => null);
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
      if (mounted) setState(() => _cameraInitialized = false);
    }
  }

  /// GPS 위치 추적 시작
  void _startLocationTracking() {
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

  /// 카카오맵 API를 활용한 미니맵 초기화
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

  /// 미니맵용 HTML 스트링 생성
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
    </style>
  </head>
  <body>
    <div id="map"></div>
    <script>
      let map = null;
      let locationOverlay = null;
      let headingLayer = null;

      function initMap() {
        const container = document.getElementById('map');
        const options = { center: new kakao.maps.LatLng(37.5013, 127.0396), level: 3, draggable: false, zoomable: false };
        map = new kakao.maps.Map(container, options);

        const marker = document.createElement('div');
        marker.style.position = 'relative';
        marker.style.width = '40px';
        marker.style.height = '40px';
        marker.style.pointerEvents = 'none';

        headingLayer = document.createElement('div');
        headingLayer.style.position = 'absolute';
        headingLayer.style.left = '50%';
        headingLayer.style.top = '50%';
        headingLayer.style.width = '40px';
        headingLayer.style.height = '40px';
        headingLayer.style.transform = 'translate(-50%, -50%) rotate(0deg)';
        headingLayer.style.transformOrigin = '50% 50%';

        const arrow = document.createElement('div');
        arrow.style.position = 'absolute';
        arrow.style.left = '50%';
        arrow.style.top = '50%';
        arrow.style.width = '0';
        arrow.style.height = '0';
        arrow.style.borderLeft = '5px solid transparent';
        arrow.style.borderRight = '5px solid transparent';
        arrow.style.borderBottom = '15px solid #0A66E8';
        arrow.style.transform = 'translate(-50%, -110%)';
        headingLayer.appendChild(arrow);
        marker.appendChild(headingLayer);

        const dot = document.createElement('div');
        dot.style.position = 'absolute';
        dot.style.left = '50%';
        dot.style.top = '50%';
        dot.style.width = '10px';
        dot.style.height = '10px';
        dot.style.borderRadius = '50%';
        dot.style.background = '#1A73E8';
        dot.style.border = '2px solid #FFFFFF';
        dot.style.boxShadow = '0 0 0 2px rgba(26,115,232,0.25)';
        dot.style.transform = 'translate(-50%, -50%)';
        marker.appendChild(dot);

        locationOverlay = new kakao.maps.CustomOverlay({
          position: map.getCenter(),
          content: marker,
          xAnchor: 0.5,
          yAnchor: 0.5,
          zIndex: 3
        });
        locationOverlay.setMap(map);
      }

      function updateLocation(lat, lng) {
        if (!map || !locationOverlay) return;
        const newPos = new kakao.maps.LatLng(lat, lng);
        map.setCenter(newPos);
        locationOverlay.setPosition(newPos);
      }

      function updateHeading(heading) {
        if (!headingLayer) return;
        const normalized = ((heading % 360) + 360) % 360;
        headingLayer.style.transform = 'translate(-50%, -50%) rotate(' + normalized + 'deg)';
      }

      kakao.maps.load(() => { initMap(); });
    </script>
  </body>
</html>''';
  }

  /// 지도 위 현재 위치 마커 동기화
  Future<void> _updateMarkerPosition() async {
    if (!_isMapReady || _miniMapController == null || _currentPosition == null) return;
    await _miniMapController!.runJavaScript('updateLocation(${_currentPosition!.latitude}, ${_currentPosition!.longitude});');
    if (_headingDegrees != null) {
      await _updateHeading();
    }
  }

  /// 카메라 설정 재보정
  Future<void> _refreshCamera() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;
    await _optimizeCameraSettings(force: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          _buildCameraView(),
          _buildArOverlay(),
          SafeArea(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                _buildTopNav(),
                _buildActionButtons(),
                Positioned(
                  bottom: 120,
                  left: 20,
                  child: IgnorePointer(child: _buildMiniMap()),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: _buildInfoPanel(),
                ),
                if (remainingDistance < 50)
                  Positioned(
                    bottom: 110,
                    right: 20,
                    child: FloatingActionButton.extended(
                      onPressed: () => _showEntranceConfirm(),
                      backgroundColor: AppColors.primary,
                      icon: const Icon(Icons.login, color: Colors.white),
                      label: Text("$_targetEntrance 진입",
                          style: const TextStyle(color: Colors.white)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 수동 카메라 재설정 버튼 UI
  Widget _buildActionButtons() => Positioned(
    top: 70, right: 20, // Adjusted from 110 to 70 for SafeArea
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

  /// 카메라 프리뷰 위젯
  Widget _buildCameraView() {
    if (_cameraPermissionDenied) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: Text('카메라 권한 필요', style: AppTextStyles.white16),
        ),
      );
    }

    if (_cameraInitialized && _cameraController != null && _cameraController!.value.isInitialized) {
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

    return Container(
      color: Colors.black,
      child: const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
    );
  }

  /// AR 화살표 및 거리 정보 오버레이
  Widget _buildArOverlay() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.navigation, 
            size: 100, 
            color: AppColors.primaryBlue.withOpacity(0.85),
            shadows: const [Shadow(color: Colors.black26, blurRadius: 8)],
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

  /// 상단 네비게이션 바
  Widget _buildTopNav() {
    return Positioned(
      top: 10, left: 20, right: 20, // Adjusted from 50 to 10 for SafeArea
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const CircleAvatar(backgroundColor: Colors.white24, child: Icon(Icons.arrow_back, color: Colors.white)),
            onPressed: () => Navigator.pop(context),
          ),
          Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: AppDecorations.notice.copyWith(color: Colors.black.withOpacity(0.5)),
                child: Text(widget.destination ?? "안내 중", style: AppTextStyles.white16Bold),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: AppDecorations.notice.copyWith(color: Colors.black.withOpacity(0.4)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.explore_rounded, color: Colors.white, size: 14),
                    const SizedBox(width: 4),
                    Text("${_headingDegrees?.toInt() ?? 0}°", style: AppTextStyles.white12SemiBold),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  /// 미니맵 위젯
  Widget _buildMiniMap() => Container(
    width: 140, height: 140, 
    decoration: AppDecorations.miniMapBox, 
    child: ClipRRect(
      borderRadius: BorderRadius.circular(13), 
      child: _miniMapController == null ? const Center(child: CircularProgressIndicator()) : WebViewWidget(controller: _miniMapController!)
    )
  );

  /// 하단 안내 정보 요약 패널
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

  /// 입구 진입 확인 다이얼로그 표시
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

  /// 수동 입구 입력 다이얼로그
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

  /// 실내 전환을 위한 상태 변화 및 이동
  Future<void> _transitionToIndoor(String entranceName) async {
    await _stopCamera();
    if (!mounted) return;
    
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