import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'dart:convert';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'screens/ar/outdoor_ar_screen.dart';

// -----------------------------------------------------------------
// 1. 메인 화면 틀 (하단 탭바 및 화면 전환)
// -----------------------------------------------------------------
class MainHolder extends StatefulWidget {
  const MainHolder({super.key});

  @override
  State<MainHolder> createState() => _MainHolderState();
}

class _MainHolderState extends State<MainHolder> {
  int _selectedIndex = 2; // 초기값 Home

  // 탭바 index와 매핑되는 화면 목록
  final List<Widget> _screens = [
    const _SimplePage(title: 'AR 목적지'),
    const _SimplePage(title: '설정'),
    const HomePage(),
    OutdoorArScreen(),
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

// -----------------------------------------------------------------
// 2. 홈 화면 (지도, GPS, 장소 검색)
// -----------------------------------------------------------------
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // WebView + GPS + 역지오코딩 조합으로 현재 위치와 주변 장소명을 표시한다.
  WebViewController? _webViewController;
  bool _isMapReady = false;
  Position? _currentPosition;
  bool _isLocating = true;
  String? _locationError;
  String? _nearbyPlaceLabel;
  String _startLabel = '현재 위치 확인 중...';
  // 사용자가 출발지를 직접 검색해서 선택한 뒤에는 GPS 자동 갱신으로 덮어쓰지 않는다.
  bool _isStartCustomized = false;
  String _destinationLabel = '';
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

  // WebView 기반 카카오맵 초기화 + Flutter/JS 브릿지 채널 연결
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
          // HTML 로드 완료 후 JS 초기화 함수를 한 번 더 호출해 초기화 누락을 방지.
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
        _moveToCurrentPosition();
      },
    );
    controller.addJavaScriptChannel(
      'MapError',
      onMessageReceived: (_) {
        if (!mounted) {
          return;
        }
        setState(() {
          _locationError = '지도를 불러오는 중 오류가 발생했습니다.';
        });
      },
    );
    controller.addJavaScriptChannel(
      'NearbyPlace',
      onMessageReceived: (message) {
        // JS에서 계산한 POI/주소 후보를 수신해 앱 라벨에 반영.
        _applyNearbyPlaceFromMap(message.message);
      },
    );
    controller.addJavaScriptChannel(
      'PlaceSearchResult',
      onMessageReceived: (message) {
        // 검색 후보 목록(여러 개)을 받아 바텀시트 선택 UI로 연결.
        _applyPlaceSearchResult(message.message);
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
    // 카카오맵 JS SDK를 직접 사용하는 인라인 HTML.
    // Flutter <-> JS 채널(MapReady, MapError, NearbyPlace)로 상태를 교환한다.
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
      let locationOverlay = null;
      let mapInitRequested = false;
      window.__mapReady = false;
      const initialLat = $lat;
      const initialLng = $lng;

      function createLatLng(lat, lng) {
        if (!window.kakao || !kakao.maps || !kakao.maps.LatLng) {
          return null;
        }
        return new kakao.maps.LatLng(lat, lng);
      }

      function resolveNearbyPlace(lat, lng) {
        try {
          if (!window.kakao || !kakao.maps || !kakao.maps.services) {
            return;
          }

          const sendNearbyPayload = function(payload) {
            if (typeof NearbyPlace !== 'undefined') {
              NearbyPlace.postMessage(JSON.stringify(payload));
            }
          };

          const resolvePoiName = function(query, callback) {
            try {
              if (!query || !query.trim()) {
                callback('');
                return;
              }

              const places = new kakao.maps.services.Places();
              const center = new kakao.maps.LatLng(lat, lng);

              places.keywordSearch(
                query,
                function(data, status) {
                  try {
                    if (status !== kakao.maps.services.Status.OK || !data || data.length === 0) {
                      callback('');
                      return;
                    }

                    const nearest = data.find(function(item) {
                      if (!item || !item.place_name) {
                        return false;
                      }
                      const distance = Number(item.distance || 99999);
                      // 너무 멀리 잡히는 오탐을 줄이기 위해 반경 120m 이내만 사용.
                      return Number.isFinite(distance) && distance <= 120;
                    });

                    callback(nearest && nearest.place_name ? nearest.place_name : '');
                  } catch (_) {
                    callback('');
                  }
                },
                {
                  location: center,
                  radius: 120,
                  size: 5,
                  sort: kakao.maps.services.SortBy.DISTANCE,
                },
              );
            } catch (_) {
              callback('');
            }
          };

          const geocoder = new kakao.maps.services.Geocoder();
          geocoder.coord2Address(lng, lat, function(result, status) {
            try {
              if (status !== kakao.maps.services.Status.OK || !result || result.length === 0) {
                return;
              }

              const road = result[0].road_address || null;
              const lot = result[0].address || null;
              const roadAddress = road && road.address_name ? road.address_name : '';
              const lotAddress = lot && lot.address_name ? lot.address_name : '';
              const addressQuery = roadAddress || lotAddress;

              resolvePoiName(addressQuery, function(poiName) {
                const payload = {
                  poiName: poiName || '',
                  buildingName: road && road.building_name ? road.building_name : '',
                  roadAddress: roadAddress,
                  lotAddress: lotAddress,
                };
                sendNearbyPayload(payload);
              });
            } catch (e) {
              if (typeof MapError !== 'undefined') {
                MapError.postMessage(String(e));
              }
            }
          });
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      }

      window.__searchPlace = function(keyword, target) {
        try {
          if (!window.kakao || !kakao.maps || !kakao.maps.services) {
            return;
          }

          const query = (keyword || '').trim();
          if (!query) {
            return;
          }

          const queryNorm = query.replace(/\\s+/g, '').toLowerCase();
          const isStationQuery = queryNorm.endsWith('역');

          const places = new kakao.maps.services.Places();

          // Kakao Local keywordSearch: 검색어 일치도 중심 검색
          places.keywordSearch(
            query,
            function(data, status) {
              try {
                if (status !== kakao.maps.services.Status.OK || !data || data.length === 0) {
                  if (typeof PlaceSearchResult !== 'undefined') {
                    PlaceSearchResult.postMessage(JSON.stringify({ ok: false, target: target || 'destination' }));
                  }
                  return;
                }

                const normalized = function(value) {
                  return (value || '').replace(/\\s+/g, '').toLowerCase();
                };

                const toDistance = function(value) {
                  const n = Number(value || 99999);
                  return Number.isFinite(n) ? n : 99999;
                };

                const scoreCandidate = function(item) {
                  const nameNorm = normalized(item.place_name);
                  const roadNorm = normalized(item.road_address_name);
                  const lotNorm = normalized(item.address_name);
                  const category = (item.category_name || '').toLowerCase();
                  const distance = toDistance(item.distance);

                  let score = 0;

                  // 정확 일치 > 포함 > 주소 포함 순으로 점수를 부여.
                  if (nameNorm === queryNorm) {
                    score += 10000;
                  }
                  if (nameNorm.includes(queryNorm)) {
                    score += 5000;
                  }
                  if (roadNorm.includes(queryNorm) || lotNorm.includes(queryNorm)) {
                    score += 1200;
                  }
                  if (item.category_group_code === 'SW8' || category.includes('지하철역')) {
                    score += 1800;
                  }
                  // 역 검색어일 때는 'n번 출구' 같은 결과를 더 우선.
                  if (isStationQuery && nameNorm.includes(queryNorm) && nameNorm.includes('출구')) {
                    score += 2600;
                  }
                  return score;
                };

                const hasStrongNameMatch = data.some(function(item) {
                  const nameNorm = normalized(item.place_name);
                  return nameNorm.includes(queryNorm);
                });

                // 이름 강한 매치가 있으면 해당 집합만 우선 정렬해 잡음 결과를 줄인다.
                const pool = hasStrongNameMatch
                    ? data.filter(function(item) {
                        return normalized(item.place_name).includes(queryNorm);
                      })
                    : data;

                const ranked = pool
                    .slice()
                    .sort(function(a, b) {
                      return scoreCandidate(b) - scoreCandidate(a);
                    });

                const candidates = ranked.slice(0, 8).map(function(item) {
                  return {
                    placeName: item.place_name || '',
                    roadAddress: item.road_address_name || '',
                    lotAddress: item.address_name || '',
                    distance: item.distance || '',
                  };
                });

                if (typeof PlaceSearchResult !== 'undefined') {
                  PlaceSearchResult.postMessage(JSON.stringify({
                    ok: true,
                    target: target || 'destination',
                    candidates: candidates,
                  }));
                }
              } catch (e) {
                if (typeof MapError !== 'undefined') {
                  MapError.postMessage(String(e));
                }
              }
            },
            {
              size: 15,
            },
          );
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      function createOrMoveMarker(lat, lng) {
        const position = createLatLng(lat, lng);
        if (!position || !map) {
          return;
        }

        if (!locationOverlay) {
          const dot = '<div style="width:14px;height:14px;border-radius:50%;background:#1A73E8;border:2px solid #FFFFFF;box-shadow:0 0 0 3px rgba(26,115,232,0.25);"></div>';
          locationOverlay = new kakao.maps.CustomOverlay({
            position: position,
            content: dot,
            xAnchor: 0.5,
            yAnchor: 0.5,
            zIndex: 3,
          });
          locationOverlay.setMap(map);
        } else {
          locationOverlay.setMap(map);
          locationOverlay.setPosition(position);
        }
      }

      function initMap() {
        try {
          const center = createLatLng(initialLat, initialLng);
          if (!center) {
            return;
          }
          map = new kakao.maps.Map(document.getElementById('map'), {
            center: center,
            level: 4,
          });
          createOrMoveMarker(initialLat, initialLng);
          resolveNearbyPlace(initialLat, initialLng);
          window.__mapReady = true;
          if (typeof MapReady !== 'undefined') {
            MapReady.postMessage('ok');
          }
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      }

      window.__moveTo = function(lat, lng) {
        try {
          if (!map) return;
          const position = createLatLng(lat, lng);
          if (!position) {
            return;
          }
          map.setCenter(position);
          createOrMoveMarker(lat, lng);
          resolveNearbyPlace(lat, lng);
        } catch (e) {
          if (typeof MapError !== 'undefined') {
            MapError.postMessage(String(e));
          }
        }
      };

      window.__flutterInit = function() {
        // 중복 초기화 시 마커/오버레이가 사라질 수 있어 1회 초기화만 허용.
        if (mapInitRequested || window.__mapReady) {
          return;
        }
        mapInitRequested = true;

        let retryCount = 0;

        function tryInit() {
          try {
            if (window.__mapReady) {
              return;
            }

            if (typeof kakao === 'undefined' || !kakao.maps || !kakao.maps.load) {
              retryCount += 1;
              if (retryCount < 60) {
                setTimeout(tryInit, 120);
                return;
              }
              return;
            }

            kakao.maps.load(function() {
              if (!window.__mapReady) {
                initMap();
              }
            });

            if (!window.__mapReady) {
              retryCount += 1;
              if (retryCount < 60) {
                setTimeout(tryInit, 120);
              }
            }
          } catch (e) {
            if (typeof MapError !== 'undefined') {
              MapError.postMessage(String(e));
            }
          }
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

  // 디바이스 GPS로 현재 위치를 가져오고 지도/텍스트를 동기화
  Future<void> _updateCurrentLocation() async {
    // 권한/서비스 상태를 확인한 뒤 단발성 현재 위치를 가져온다.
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

      await _resolveNearbyPlace(position);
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

  Future<void> _resolveNearbyPlace(Position position) async {
    // JS POI 조회가 실패한 경우를 대비한 Dart 측 fallback 역지오코딩.
    try {
      final places = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );

      if (!mounted) {
        return;
      }

      if (places.isEmpty) {
        setState(() {
          _nearbyPlaceLabel = null;
        });
        return;
      }

      final place = places.first;
      final buildingName = _pickBuildingName(place);
      final roadAddress = _composeRoadAddress(place);
      final areaFallback = _firstNonEmpty([
        place.subAdministrativeArea,
        place.locality,
        place.subLocality,
      ]);

      final composed = buildingName ?? roadAddress ?? areaFallback;

      setState(() {
        _nearbyPlaceLabel = (composed == null || composed.trim().isEmpty) ? null : composed;
        // 출발지를 사용자가 바꾸지 않았다면 GPS 기반 실제 위치명으로 동기화.
        if (!_isStartCustomized && composed != null && composed.trim().isNotEmpty) {
          _startLabel = composed;
        }
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _nearbyPlaceLabel = null;
      });
    }
  }

  // JS에서 전달된 주변 장소 문자열을 파싱해 현재 위치 라벨로 반영
  void _applyNearbyPlaceFromMap(String rawMessage) {
    if (!mounted || rawMessage.trim().isEmpty) {
      return;
    }

    try {
      final decoded = jsonDecode(rawMessage);
      if (decoded is! Map<String, dynamic>) {
        return;
      }

      final poiName = (decoded['poiName'] as String?)?.trim();
      final buildingName = (decoded['buildingName'] as String?)?.trim();
      final roadAddress = (decoded['roadAddress'] as String?)?.trim();
      final lotAddress = (decoded['lotAddress'] as String?)?.trim();

      final label = _firstNonEmpty([
        // 우선순위: POI명 > 건물명 > 축약 주소
        _sanitizePoiName(poiName),
        _sanitizeBuildingName(buildingName),
        _compressAddress(roadAddress),
        _compressAddress(lotAddress),
      ]);

      if (label == null) {
        return;
      }

      setState(() {
        _nearbyPlaceLabel = label;
        if (!_isStartCustomized) {
          _startLabel = label;
        }
      });
    } catch (_) {
      // Ignore malformed map payload.
    }
  }

  Future<void> _applyPlaceSearchResult(String rawMessage) async {
    if (!mounted || rawMessage.trim().isEmpty) {
      return;
    }

    try {
      final decoded = jsonDecode(rawMessage);
      if (decoded is! Map<String, dynamic>) {
        return;
      }

      final ok = decoded['ok'] == true;
      if (!ok) {
        final target = (decoded['target'] as String?) == 'start' ? '출발지점' : '도착지점';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$target 검색 결과가 없습니다.')),
        );
        return;
      }

      final target = (decoded['target'] as String?) == 'start' ? 'start' : 'destination';
      final candidatesRaw = decoded['candidates'];
      if (candidatesRaw is! List || candidatesRaw.isEmpty) {
        return;
      }

      final candidates = candidatesRaw
          .whereType<Map>()
          .map((item) {
            final placeName = (item['placeName'] as String?)?.trim();
            final roadAddress = (item['roadAddress'] as String?)?.trim();
            final lotAddress = (item['lotAddress'] as String?)?.trim();
            final distance = (item['distance'] as String?)?.trim();

            final resolvedName = _firstNonEmpty([
              _sanitizePoiName(placeName),
              _compressAddress(roadAddress),
              _compressAddress(lotAddress),
            ]);

            if (resolvedName == null) {
              return null;
            }

            return {
              'name': resolvedName,
              'detail': _firstNonEmpty([
                _compressAddress(roadAddress),
                _compressAddress(lotAddress),
              ]),
              'distance': distance,
            };
          })
          .whereType<Map<String, String?>>()
          .toList();

      if (candidates.isEmpty) {
        return;
      }

      // 후보가 1개면 자동 선택, 여러 개면 사용자가 직접 선택.
      Map<String, String?>? selected;
      if (candidates.length == 1) {
        selected = candidates.first;
      } else {
        selected = await _showPlaceSelectionSheet(
          target: target,
          candidates: candidates,
        );
      }

      if (!mounted || selected == null) {
        return;
      }

      final selectedName = selected['name'];
      if (selectedName == null || selectedName.trim().isEmpty) {
        return;
      }

      setState(() {
        if (target == 'start') {
          _startLabel = selectedName;
          _isStartCustomized = true;
        } else {
          _destinationLabel = selectedName;
        }
      });
    } catch (_) {
      // Ignore malformed map payload.
    }
  }

  // 검색 결과가 여러 개일 때 사용자 선택을 받는 바텀시트
  Future<Map<String, String?>?> _showPlaceSelectionSheet({
    required String target,
    required List<Map<String, String?>> candidates,
  }) {
    // 검색 결과 목록을 하단 시트로 보여주고, 사용자가 탭한 항목을 반환한다.
    final title = target == 'start' ? '출발지 선택' : '도착지 선택';

    return showModalBottomSheet<Map<String, String?>>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: candidates.length,
                  separatorBuilder: (context, index) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = candidates[index];
                    final name = item['name'] ?? '';
                    final detail = item['detail'];
                    final distance = item['distance'];
                    final subtitleParts = [
                      if (detail != null && detail.trim().isNotEmpty) detail.trim(),
                      if (distance != null && distance.trim().isNotEmpty) '약 ${distance.trim()}m',
                    ];

                    return ListTile(
                      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: subtitleParts.isEmpty
                          ? null
                          : Text(
                              subtitleParts.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                      onTap: () {
                        Navigator.of(sheetContext).pop(item);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // 출발지/도착지 검색 진입점: 키워드 입력 -> JS 검색 호출
  Future<void> _onSearchPlacePressed({required bool isStart}) async {
    if (_webViewController == null || !_isMapReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('지도가 아직 준비되지 않았습니다. 잠시 후 다시 시도해주세요.')),
      );
      return;
    }

    final keyword = await _askPlaceKeyword(
      title: isStart ? '출발지 검색' : '도착지 검색',
      hint: isStart ? '예: 강남역, 삼성역' : '예: 멀티캠퍼스, 코엑스',
    );
    if (!mounted) {
      return;
    }
    if (keyword == null || keyword.trim().isEmpty) {
      return;
    }

    // JSON 문자열로 감싸 JS 함수 호출 시 따옴표/공백 이슈를 방지.
    final encodedKeyword = jsonEncode(keyword.trim());
    final target = isStart ? 'start' : 'destination';

    try {
      await _webViewController!.runJavaScript(
        'window.__searchPlace($encodedKeyword, "$target");',
      );

      // 결과 선택 후 최종 안내를 보여주므로 여기서는 추가 메시지를 생략.
    } catch (_) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('건물 검색 요청 중 오류가 발생했습니다.')),
      );
    }
  }

  // 검색어를 입력받는 다이얼로그
  Future<String?> _askPlaceKeyword({required String title, required String hint}) async {
    String draft = '';

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: TextField(
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: hint,
            ),
            onChanged: (value) {
              draft = value;
            },
            onSubmitted: (value) {
              Navigator.of(dialogContext).pop(value.trim());
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(draft.trim()),
              child: const Text('검색'),
            ),
          ],
        );
      },
    );
    return result;
  }

  // -----------------------------------------------------------------
  // 3. 문자열/주소 유틸리티
  // -----------------------------------------------------------------

  // 주소 형태처럼 보이는 POI 이름은 걸러낸다.
  String? _sanitizePoiName(String? value) {
    if (value == null) {
      return null;
    }

    final trimmed = value.trim();
    if (trimmed.isEmpty || _looksLikeOnlyBuildingNumber(trimmed)) {
      return null;
    }

    // 주소 문장 형태는 POI로 쓰지 않고 아래 주소 fallback 로직에 맡긴다.
    if (trimmed.contains('특별시') || trimmed.contains('광역시') || trimmed.contains('로 ') || trimmed.contains('길 ')) {
      return null;
    }

    return trimmed;
  }

  String? _sanitizeBuildingName(String? value) {
    if (value == null) {
      return null;
    }

    final trimmed = value.trim();
    if (trimmed.isEmpty || _looksLikeOnlyBuildingNumber(trimmed)) {
      return null;
    }

    return trimmed;
  }

  // 너무 긴 주소는 구/도로/번호 정도로 축약해서 표시한다.
  String? _compressAddress(String? fullAddress) {
    if (fullAddress == null) {
      return null;
    }

    final tokens = fullAddress
        .split(RegExp(r'\s+'))
        .where((part) => part.trim().isNotEmpty)
        .toList();

    if (tokens.isEmpty) {
      return null;
    }

    final filtered = tokens.where((token) {
      return token != '대한민국' && token != '서울특별시';
    }).toList();

    if (filtered.isEmpty) {
      return fullAddress.trim();
    }

    // 발표/표시 목적상 '강남구 테헤란로 212' 형태로 축약.
    if (filtered.length >= 3) {
      return filtered.sublist(filtered.length - 3).join(' ');
    }

    return filtered.join(' ');
  }

  // null/공백이 아닌 첫 값을 반환
  String? _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      if (value == null) {
        continue;
      }

      final trimmed = value.trim();
      if (trimmed.isNotEmpty) {
        return trimmed;
      }
    }
    return null;
  }

  // 역지오코딩 결과에서 건물명으로 사용 가능한 값만 추출
  String? _pickBuildingName(Placemark place) {
    final candidate = place.name?.trim();
    if (candidate == null || candidate.isEmpty) {
      return null;
    }

    if (_looksLikeOnlyBuildingNumber(candidate)) {
      return null;
    }

    final lowerCandidate = candidate.toLowerCase();
    final road = place.street?.trim().toLowerCase();
    final locality = place.locality?.trim().toLowerCase();
    final subLocality = place.subLocality?.trim().toLowerCase();
    final admin = place.subAdministrativeArea?.trim().toLowerCase();

    final isGeneric = lowerCandidate == '대한민국' ||
        lowerCandidate == locality ||
        lowerCandidate == subLocality ||
        lowerCandidate == admin ||
        lowerCandidate == road;

    return isGeneric ? null : candidate;
  }

  // 도로명 주소 형태(예: 강남구 테헤란로 212)로 조합
  String? _composeRoadAddress(Placemark place) {
    final district = _firstNonEmpty([
      place.subAdministrativeArea,
      place.locality,
    ]);

    final roadName = _firstNonEmpty([
      place.thoroughfare,
      _extractRoadNameFromStreet(place.street),
    ]);

    final roadNumber = _firstNonEmpty([
      place.subThoroughfare,
      _extractRoadNumberFromStreet(place.street, roadName),
    ]);

    if (roadName == null) {
      return district;
    }

    final roadPart = [roadName, roadNumber]
        .where((part) => part != null && part.trim().isNotEmpty)
        .cast<String>()
        .join(' ');

    return [district, roadPart]
        .where((part) => part != null && part.trim().isNotEmpty)
        .cast<String>()
        .join(' ');
  }

  bool _looksLikeOnlyBuildingNumber(String value) {
    final normalized = value.trim();
    return RegExp(r'^[0-9\-]+$').hasMatch(normalized);
  }

  String? _extractRoadNameFromStreet(String? street) {
    if (street == null) {
      return null;
    }

    final trimmed = street.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    final match = RegExp(r'^(.+?)\s+[0-9\-]+$').firstMatch(trimmed);
    if (match == null) {
      return trimmed;
    }

    return match.group(1)?.trim();
  }

  String? _extractRoadNumberFromStreet(String? street, String? roadName) {
    if (street == null) {
      return null;
    }

    final trimmed = street.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    if (roadName != null && trimmed.startsWith(roadName)) {
      final tail = trimmed.substring(roadName.length).trim();
      if (tail.isNotEmpty && RegExp(r'^[0-9\-]+$').hasMatch(tail)) {
        return tail;
      }
    }

    final match = RegExp(r'([0-9\-]+)$').firstMatch(trimmed);
    return match?.group(1);
  }

  // 지도 중심/마커를 현재 GPS 좌표로 이동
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

  // 현재 위치 카드에 표시할 문자열(정상/로딩/오류)
  String _locationDetailText() {
    if (_currentPosition == null) {
      if (_locationError != null) {
        return _locationError!;
      }
      return _isLocating ? 'GPS 수신 중...' : '현재 위치를 확인할 수 없습니다.';
    }

    return _nearbyPlaceLabel ?? '근처 건물 정보를 확인하는 중입니다...';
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
          child: IgnorePointer(
            child: Container(color: const Color(0xFFE9F4EE).withValues(alpha: 0.14)),
          ),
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
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 12),
          _buildInputRow(
            label: '출발지점',
            value: _startLabel,
            onSearch: () => _onSearchPlacePressed(isStart: true),
          ),
          
          const SizedBox(height: 8),
          _buildInputRow(
            label: '도착지점',
            value: _destinationLabel,
            onSearch: () => _onSearchPlacePressed(isStart: false),
          ),
          
        ],
      ),
    );
  }

  Widget _buildInputRow({
    required String label,
    required String value,
    required VoidCallback onSearch,
  }) {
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
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: onSearch,
                  borderRadius: BorderRadius.circular(20),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(Icons.search_rounded, size: 28, color: Color(0xFF5C605C)),
                  ),
                ),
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
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------
// 4. 미구현 탭 임시 화면
// -----------------------------------------------------------------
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
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Color(0xFF2E8C63),
          ),
        ),
      ),
    );
  }
}