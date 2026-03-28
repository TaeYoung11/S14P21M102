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

class _MapLocationPickerPageState extends State<MapLocationPickerPage>
    with SingleTickerProviderStateMixin {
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
  late final AnimationController _markerBounce;
  late final Animation<double> _markerOffset;

  @override
  void dispose() {
    _geocodingTimer?.cancel();
    _positionSubscription?.cancel();
    _markerBounce.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _markerBounce = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..repeat(reverse: true);
    _markerOffset = Tween<double>(begin: 0, end: -6).animate(CurvedAnimation(parent: _markerBounce, curve: Curves.easeInOut));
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
        title: const Text(
          '지도에서 위치 선택',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: Color(0xFF0F172A),
          ),
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A), size: 24),
              onPressed: () => Navigator.pop(context),
              padding: EdgeInsets.zero,
            ),
          ),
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
                      Text('지도를 불러오는 중...', style: AppTextStyles.muted14),
                    ],
                  ),
                )
              : WebViewWidget(controller: _webViewController!),

          // 중앙 마커 (바운스 애니메이션)
          Center(
            child: AnimatedBuilder(
              animation: _markerOffset,
              builder: (context, child) => Transform.translate(
                offset: Offset(0, _markerOffset.value - 22),
                child: child,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 그림자 (바닥)
                  Container(
                    width: 20,
                    height: 6,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 2),
                  // 핀 줄기
                  Container(
                    width: 3,
                    height: 12,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppColors.primary.withValues(alpha: 0.0), AppColors.primary],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  // 핀 헤드
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: AppGradients.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.35),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.location_on_rounded, size: 24, color: Colors.white),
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
              borderRadius: BorderRadius.circular(18),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B).withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.touch_app_rounded, size: 18, color: Colors.white.withValues(alpha: 0.9)),
                      const SizedBox(width: 10),
                      const Text(
                        '지도를 움직여 마커를 위치에 맞춰주세요',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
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
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: AppGradients.primary,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.4),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.hardEdge,
                      child: InkWell(
                        onTap: _jumpToCurrentLocation,
                        child: const Center(
                          child: Icon(Icons.my_location_rounded, size: 26, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),

                // Bottom panel
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: AppDecorations.cardElevated(radius: 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: AppGradients.primary,
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(color: AppColors.primary.withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, 3)),
                              ],
                            ),
                            child: const Icon(Icons.place_rounded, color: Colors.white, size: 22),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '선택된 위치',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _address,
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0F1629)),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          if (_isResolving)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: SizedBox(
                                width: 18, height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: !_isMapReady
                                ? null
                                : AppGradients.primary,
                            color: !_isMapReady ? AppColors.mutedLight : null,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: _isMapReady
                                ? [
                                    BoxShadow(
                                      color: AppColors.primary.withValues(alpha: 0.35),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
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
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.check_circle_rounded, size: 20, color: Colors.white),
                                SizedBox(width: 8),
                                Text(
                                  '이 위치를 선택',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                                ),
                              ],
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
