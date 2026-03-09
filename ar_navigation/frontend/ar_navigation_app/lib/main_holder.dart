import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

class MainHolder extends StatefulWidget {
  const MainHolder({super.key});

  @override
  State<MainHolder> createState() => _MainHolderState();
}

class _MainHolderState extends State<MainHolder> {
  int _selectedIndex = 2; // 초기값 Home

  final List<Widget> _screens = const [
    _SimplePage(title: 'AR 목적지'),
    _SimplePage(title: '설정'),
    HomePage(),
    _SimplePage(title: 'AR 둘러보기'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: BottomNavigationBar(
            currentIndex: _selectedIndex,
            onTap: (index) => setState(() => _selectedIndex = index),
            type: BottomNavigationBarType.fixed,
            backgroundColor: Colors.white,
            selectedItemColor: const Color(0xFF2E8C63),
            unselectedItemColor: const Color(0xFF7A7A7A),
            selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            unselectedLabelStyle: const TextStyle(fontSize: 12),
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.place_outlined),
                activeIcon: Icon(Icons.place),
                label: 'AR 목적지',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.settings_outlined),
                activeIcon: Icon(Icons.settings),
                label: '설정',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.home_outlined),
                activeIcon: Icon(Icons.home),
                label: 'Home',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.view_in_ar_outlined),
                activeIcon: Icon(Icons.view_in_ar),
                label: 'AR 둘러보기',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  WebViewController? _webViewController;
  bool _isMapReady = false;
  Position? _currentPosition;
  bool _isLocating = true;
  String? _locationError;
  late final String _kakaoApiKey;
  final bool _supportsKakaoMap = !kIsWeb;

  static const double _fallbackLat = 37.499907;
  static const double _fallbackLng = 127.030719;

  @override
  void initState() {
    super.initState();
    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    if (_supportsKakaoMap && _kakaoApiKey.isNotEmpty) {
      _initializeWebMap();
    }
    _updateCurrentLocation();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _initializeWebMap() async {
    final configuredBaseUrl = dotenv.env['KAKAO_BASE_URL'] ?? 'https://localhost:8080/';
    final baseUrl = configuredBaseUrl.startsWith('http://')
      ? configuredBaseUrl.replaceFirst('http://', 'https://')
      : configuredBaseUrl;
    final initialLat = _currentPosition?.latitude ?? _fallbackLat;
    final initialLng = _currentPosition?.longitude ?? _fallbackLng;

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
          try {
            await controller.runJavaScript(
              'if (window.__flutterInit) { window.__flutterInit(); }',
            );
          } catch (_) {}
        },
      ),
    );
    controller.addJavaScriptChannel(
      'MapReady',
      onMessageReceived: (_) {
        if (!mounted) {
          return;
        }
        setState(() {
          _isMapReady = true;
        });
      },
    );

    // Attach controller first so the WebView can render while HTML/script loads.
    setState(() {
      _webViewController = controller;
    });

    controller.loadHtmlString(
      _buildMapHtml(lat: initialLat, lng: initialLng),
      baseUrl: baseUrl,
    );
  }

  String _buildMapHtml({required double lat, required double lng}) {
    return '''
<!DOCTYPE html>
<html>
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <script id="kakao-sdk" type="text/javascript" src="https://dapi.kakao.com/v2/maps/sdk.js?autoload=false&appkey=$_kakaoApiKey&libraries=services,clusterer,drawing"></script>
    <style>
      html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; }
    </style>
  </head>
  <body>
    <div id="map"></div>
    <script>
      let map = null;
      let marker = null;
      window.__mapReady = false;

      function getLatLngCtor() {
        if (typeof kakao === 'undefined' || !kakao.maps) {
          return null;
        }
        return kakao.maps.LatLng || kakao.maps.latLng || kakao.maps.latlng || null;
      }

      function createLatLng(lat, lng) {
        const Ctor = getLatLngCtor();
        if (!Ctor) {
          throw new Error('LatLng constructor unavailable');
        }
        return new Ctor(lat, lng);
      }

      function createOrMoveMarker(lat, lng) {
        const position = createLatLng(lat, lng);
        if (!marker) {
          marker = new kakao.maps.Marker({ position: position });
          marker.setMap(map);
        } else {
          marker.setPosition(position);
        }
      }

      function initMap() {
        try {
          const center = createLatLng($lat, $lng);
          map = new kakao.maps.Map(document.getElementById('map'), {
            center: center,
            level: 4,
          });
          createOrMoveMarker($lat, $lng);
          window.__mapReady = true;
          if (typeof MapReady !== 'undefined') {
            MapReady.postMessage('ok');
          }
        } catch (e) {}
      }

      window.__moveTo = function(lat, lng) {
        try {
          if (!map) return;
          const position = createLatLng(lat, lng);
          map.setCenter(position);
          createOrMoveMarker(lat, lng);
        } catch (e) {}
      };

      window.__flutterInit = function() {
        let retryCount = 0;

        function tryInit() {
          try {
            if (typeof kakao === 'undefined' || !kakao.maps || !kakao.maps.load) {
              retryCount += 1;
              if (retryCount < 40) {
                setTimeout(tryInit, 120);
                return;
              }
              return;
            }

            kakao.maps.load(function() {
              let ctorRetry = 0;
              function waitCtorAndInit() {
                try {
                  if (!getLatLngCtor()) {
                    ctorRetry += 1;
                    if (ctorRetry < 200) {
                      setTimeout(waitCtorAndInit, 250);
                      return;
                    }
                    return;
                  }
                  initMap();
                } catch (e) {}
              }

              waitCtorAndInit();
            });

            retryCount += 1;
            if (!window.__mapReady && retryCount < 40) {
              setTimeout(tryInit, 120);
            }
          } catch (e) {}
        }

        tryInit();
      };

      window.onload = function() {
        try {
          window.__flutterInit();
        } catch (e) {}
      };
    </script>
  </body>
</html>
''';
  }

  Future<void> _updateCurrentLocation() async {
    setState(() {
      _isLocating = true;
      _locationError = null;
    });

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      setState(() {
        _isLocating = false;
        _locationError = '위치 서비스가 꺼져 있습니다.';
      });
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      setState(() {
        _isLocating = false;
        _locationError = '위치 권한이 필요합니다.';
      });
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
        _isLocating = false;
      });

      await _moveToCurrentPosition();
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLocating = false;
        _locationError = '현재 위치를 가져오지 못했습니다.';
      });
    }
  }

  Future<void> _moveToCurrentPosition() async {
    if (!_isMapReady || _webViewController == null || _currentPosition == null) {
      return;
    }

    try {
      final lat = _currentPosition!.latitude;
      final lng = _currentPosition!.longitude;
      await _webViewController!.runJavaScript('window.__moveTo($lat, $lng);');
    } catch (_) {
      // WebView bridge may lag briefly right after map creation.
    }
  }

  String _locationDetailText() {
    if (_currentPosition == null) {
      if (_locationError != null) {
        return _locationError!;
      }
      return _isLocating ? 'GPS 수신 중...' : '현재 위치를 확인할 수 없습니다.';
    }

    return '위도 ${_currentPosition!.latitude.toStringAsFixed(5)}, 경도 ${_currentPosition!.longitude.toStringAsFixed(5)}';
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: !_supportsKakaoMap || _kakaoApiKey.isEmpty
              ? Container(color: const Color(0xFFE9F4EE))
              : _webViewController == null
                  ? Container(color: const Color(0xFFE9F4EE))
                  : WebViewWidget(controller: _webViewController!),
        ),
        Positioned.fill(
          child: Container(color: const Color(0xFFE9F4EE).withValues(alpha: 0.14)),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              children: [
                _buildRouteCard(),
                const Spacer(),
                _buildLocationCard(),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ),
        Positioned(
          right: 16,
          bottom: 140,
          child: FloatingActionButton.small(
            heroTag: 'gps_location',
            backgroundColor: Colors.white,
            onPressed: _updateCurrentLocation,
            child: const Icon(Icons.my_location, color: Color(0xFF2E8C63)),
          ),
        ),
        if (!_supportsKakaoMap || _kakaoApiKey.isEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 190,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.68),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _supportsKakaoMap
                    ? '.env의 KAKAO_JS_KEY가 비어 있어 지도가 보이지 않을 수 있습니다.'
                    : '웹에서는 kakao_map_plugin(WebView 기반)을 지원하지 않아 지도가 비활성화됩니다.',
                style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRouteCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(
            child: Text(
              '경로 찾기',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 12),
          _buildInputRow(
            label: '출발지점',
            value: '현재 위치',
          ),
          const SizedBox(height: 8),
          _buildInputRow(
            label: '도착지점',
            value: '역삼 멀티캠퍼스',
          ),
        ],
      ),
    );
  }

  Widget _buildInputRow({required String label, required String value}) {
    return Row(
      children: [
        SizedBox(
          width: 100,
          child: Text(
            label,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F6F3),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE3E7E3)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.search_rounded, size: 28, color: Color(0xFF5C605C)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLocationCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '현재 위치',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            _locationDetailText(),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _SimplePage extends StatelessWidget {
  const _SimplePage({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFEFF8F1),
      child: Center(
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: Color(0xFF2E8C63),
          ),
        ),
      ),
    );
  }
}