import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../map/kakao_map_html.dart';
import '../utils/address_formatter.dart';

class MapLocationPickerResult {
  final String address;
  final double latitude;
  final double longitude;

  MapLocationPickerResult({
    required this.address,
    required this.latitude,
    required this.longitude,
  });
}

class MapLocationPickerPage extends StatefulWidget {
  final double? initialLat;
  final double? initialLng;

  const MapLocationPickerPage({
    super.key,
    this.initialLat,
    this.initialLng,
  });

  @override
  State<MapLocationPickerPage> createState() => _MapLocationPickerPageState();
}

class _MapLocationPickerPageState extends State<MapLocationPickerPage> {
  WebViewController? _webViewController;
  bool _isMapReady = false;
  String _address = '위치 확인 중...';
  double _currentLat = 0;
  double _currentLng = 0;
  bool _isResolving = false;
  Timer? _geocodingTimer;
  StreamSubscription<Position>? _positionSubscription;
  Position? _userPosition;

  late final String _kakaoApiKey;

  @override
  void dispose() {
    _geocodingTimer?.cancel();
    _positionSubscription?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    
    _currentLat = widget.initialLat ?? 37.5665;
    _currentLng = widget.initialLng ?? 126.9780;
    
    _startLocationTracking();
    
    if (widget.initialLat == null) {
      _initInitialLocation();
    } else {
      _initializeWebMap();
    }
  }

  Future<void> _initInitialLocation() async {
    try {
      // 1. 마지막으로 알려진 위치를 먼저 확인해 즉시 지도 로드 시도
      final lastPos = await Geolocator.getLastKnownPosition();
      if (lastPos != null) {
        _currentLat = lastPos.latitude;
        _currentLng = lastPos.longitude;
        _userPosition = lastPos;
      } else {
        // 2. 안되면 현재 위치를 직접 가져옴
        final currentPos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
        );
        _currentLat = currentPos.latitude;
        _currentLng = currentPos.longitude;
        _userPosition = currentPos;
      }
    } catch (_) {
      // Fail safely to defaults (Seoul)
    } finally {
      if (mounted) {
        _initializeWebMap();
      }
    }
  }

  void _startLocationTracking() {
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 2,
      ),
    ).listen((Position position) {
      if (!mounted) return;
      
      setState(() {
        _userPosition = position;
      });

      // WebView에 내 위치 마커 업데이트 지시 (파란 점)
      _webViewController?.runJavaScript(
        'if (window.__updateMyLocation) { window.__updateMyLocation(${position.latitude}, ${position.longitude}); }'
      );
    });
  }

  Future<void> _jumpToCurrentLocation() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (!mounted) return;
      
      setState(() {
        _userPosition = position;
        _currentLat = position.latitude;
        _currentLng = position.longitude;
      });

      if (_webViewController != null && _isMapReady) {
        _webViewController!.runJavaScript(
          'if (window.__moveTo) { window.__moveTo(${position.latitude}, ${position.longitude}, 4); }'
        );
      }
    } catch (_) {}
  }

  Future<void> _initializeWebMap() async {
    final configuredBaseUrl = dotenv.env['KAKAO_BASE_URL'] ?? 'https://localhost:8080/';
    final baseUrl = configuredBaseUrl.startsWith('http://')
        ? configuredBaseUrl.replaceFirst('http://', 'https://')
        : configuredBaseUrl;

    final controller = WebViewController();
    controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    controller.setBackgroundColor(const Color(0x00000000));
    
    if (controller.platform is AndroidWebViewController) {
      final androidController = controller.platform as AndroidWebViewController;
      androidController.setMixedContentMode(MixedContentMode.alwaysAllow);
    }

    controller.addJavaScriptChannel(
      'MapReady',
      onMessageReceived: (_) {
        if (!mounted) return;
        setState(() => _isMapReady = true);
      },
    );

    controller.addJavaScriptChannel(
      'MapMoved',
      onMessageReceived: (message) {
        if (!mounted) return;
        _handleMapMoved(message.message);
      },
    );

    controller.addJavaScriptChannel(
      'NearbyPlace',
      onMessageReceived: (message) {
        if (!mounted) return;
        _handleNearbyPlace(message.message);
      },
    );

    await controller.loadHtmlString(
      buildKakaoMapHtml(
        kakaoApiKey: _kakaoApiKey,
        lat: _currentLat,
        lng: _currentLng,
        showInitialUserMarker: false,
      ),
      baseUrl: baseUrl,
    );

    if (_userPosition != null && mounted) {
       await controller.runJavaScript(
         'if (window.__updateMyLocation) { window.__updateMyLocation(${_userPosition!.latitude}, ${_userPosition!.longitude}); }'
       );
    }

    if (!mounted) return;
    setState(() {
      _webViewController = controller;
    });
  }

  void _handleMapMoved(String rawMessage) {
    try {
      final decoded = jsonDecode(rawMessage);
      final lat = (decoded['lat'] as num?)?.toDouble();
      final lng = (decoded['lng'] as num?)?.toDouble();

      if (lat != null && lng != null) {
        setState(() {
          _currentLat = lat;
          _currentLng = lng;
          _isResolving = true;
          // 이전에 돌던 타이머가 있다면 취소
          _geocodingTimer?.cancel();
          // 정지 후 1.2초 뒤에도 JS에서 응답이 없으면 Dart 측에서 주소 변환(역지오코딩) 시도
          _geocodingTimer = Timer(const Duration(milliseconds: 1200), () {
            _fallbackGeocoding(lat, lng);
          });
        });
      }
    } catch (_) {}
  }

  Future<void> _fallbackGeocoding(double lat, double lng) async {
    if (!mounted || !_isResolving) return;
    try {
      final placemarks = await placemarkFromCoordinates(lat, lng);
      if (placemarks.isNotEmpty && mounted) {
        final place = placemarks.first;
        final building = AddressFormatter.pickBuildingName(place);
        final road = AddressFormatter.composeRoadAddress(place);
        final full = building ?? road ?? "알 수 없는 장소";
        
        setState(() {
          _address = full;
          _isResolving = false; // 해결됨
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _address = "주소를 찾을 수 없음";
          _isResolving = false;
        });
      }
    }
  }

  void _handleNearbyPlace(String rawMessage) {
    try {
      final decoded = jsonDecode(rawMessage);
      final lat = (decoded['lat'] as num?)?.toDouble();
      final lng = (decoded['lng'] as num?)?.toDouble();
      final poi = decoded['poiName'] as String?;
      final road = decoded['roadAddress'] as String?;
      final lot = decoded['lotAddress'] as String?;

      if (lat != null && lng != null) {
        _geocodingTimer?.cancel(); // JS 응답 도착 시 타이머 취소
        setState(() {
          _currentLat = lat;
          _currentLng = lng;
          _address = (poi?.isNotEmpty == true) ? poi! : (road ?? lot ?? "알 수 없는 장소");
          _isResolving = false;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('지도에서 위치 선택'),
        elevation: 0,
      ),
      body: Stack(
        children: [
          _webViewController == null
              ? const Center(child: CircularProgressIndicator())
              : WebViewWidget(controller: _webViewController!),
          
          // 중앙 마커 (고정)
          Center(
            child: Container(
              margin: const EdgeInsets.only(bottom: 35),
              child: const Icon(
                Icons.location_on_rounded,
                size: 44,
                color: Colors.redAccent,
              ),
            ),
          ),
          
          // 상단 안내
          Positioned(
            top: 20,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                '지도를 움직여 마커를 위치에 맞춰주세요',
                style: TextStyle(color: Colors.white, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ),
          ),

          // 선택 바텀 패널
          Positioned(
            left: 16,
            right: 16,
            bottom: 30,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // 내 위치 버튼
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: FloatingActionButton.small(
                    onPressed: _jumpToCurrentLocation,
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.blueAccent,
                    elevation: 4,
                    child: const Icon(Icons.my_location_rounded),
                  ),
                ),
                
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 15,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.place_rounded, color: Colors.blueAccent, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _address,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_isResolving)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: FilledButton(
                          onPressed: !_isMapReady ? null : () {
                            Navigator.pop(
                              context,
                              MapLocationPickerResult(
                                address: _address,
                                latitude: _currentLat,
                                longitude: _currentLng,
                              ),
                            );
                          },
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('이 위치를 선택', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
