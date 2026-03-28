import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../../../css_style.dart';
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
          desiredAccuracy: LocationAccuracy.low,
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
        desiredAccuracy: LocationAccuracy.high,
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
        title: const Text('지도에서 위치 선택', style: AppTextStyles.title16Bold),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
          _webViewController == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: AppColors.primary),
                      const SizedBox(height: 12),
                      Text('지도를 불러오는 중...', style: AppTextStyles.muted13),
                    ],
                  ),
                )
              : WebViewWidget(controller: _webViewController!),

          // 중앙 마커 (custom styled pin with shadow)
          Center(
            child: Container(
              margin: const EdgeInsets.only(bottom: 40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.4),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.location_on_rounded,
                      size: 28,
                      color: Colors.white,
                    ),
                  ),
                  // Pin stem
                  Container(
                    width: 3,
                    height: 12,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppColors.primary, AppColors.primary.withValues(alpha: 0.0)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 상단 안내 (glassmorphism)
          Positioned(
            top: 16,
            left: 20,
            right: 20,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B).withValues(alpha: 0.70),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.touch_app_rounded, size: 16, color: Colors.white.withValues(alpha: 0.9)),
                      const SizedBox(width: 8),
                      const Text(
                        '지도를 움직여 마커를 위치에 맞춰주세요',
                        style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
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
                // 내 위치 FAB with gradient
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: FloatingActionButton.small(
                      onPressed: _jumpToCurrentLocation,
                      backgroundColor: Colors.transparent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      child: const Icon(Icons.my_location_rounded),
                    ),
                  ),
                ),

                // Bottom panel
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: AppDecorations.cardElevated(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primarySurface,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.place_rounded, color: AppColors.primary, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _address,
                              style: AppTextStyles.body15Bold,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_isResolving)
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // "이 위치를 선택" button with gradient
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: !_isMapReady
                                ? null
                                : const LinearGradient(
                                    colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                                  ),
                            color: !_isMapReady ? AppColors.mutedLight : null,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: _isMapReady
                                ? [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(alpha: 0.3),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ]
                                : [],
                          ),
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
                              backgroundColor: Colors.transparent,
                              disabledBackgroundColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              '이 위치를 선택',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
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
