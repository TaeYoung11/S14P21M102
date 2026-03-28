import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../app_settings.dart';
import '../../css_style.dart';
import 'map/kakao_map_html.dart';
import 'utils/address_formatter.dart';
import 'widgets/location_card.dart';
import 'widgets/map_location_picker_page.dart';
import 'widgets/place_keyword_dialog.dart';
import 'widgets/place_selection_sheet.dart';
import 'widgets/route_card.dart';
import '../search/models/route_api_models.dart';
import '../../router.dart';

class HomePage extends StatefulWidget {
  final Function(String, Position?)? onDestinationChanged;
  final Function(bool)? onShowBottomNav;
  final String externalDestinationLabel;
  final Position? externalDestinationPosition;
  final bool isPreview;

  const HomePage({
    super.key,
    this.onDestinationChanged,
    this.onShowBottomNav,
    this.externalDestinationLabel = '',
    this.externalDestinationPosition,
    this.isPreview = false,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  // WebView + GPS + 역지오코딩 조합으로 현재 위치와 주변 장소명을 표시한다.
  WebViewController? _webViewController;
  bool _isMapReady = false;
  Position? _currentPosition;
  String _startLabel = '현재 위치 확인 중...';
  // 사용자가 출발지를 직접 검색해서 선택한 뒤에는 GPS 자동 갱신으로 덮어쓰지 않는다.
  bool _isStartCustomized = false;
  String _destinationLabel = '';
  Position? _destinationPosition;
  // 나침반 스트림과 마지막 반영 각도를 별도로 관리해 브리지 호출량을 줄인다.
  StreamSubscription<CompassEvent>? _compassSubscription;
  double? _lastHeadingSent;
  final ValueNotifier<double> _headingNotifier = ValueNotifier<double>(0);
  late final AnimationController _headingAnimationController;
  Animation<double>? _headingAnimation;
  double _animatedHeading = 0;
  double? _filteredHeadingSin;
  double? _filteredHeadingCos;
  static const double _headingLowPassAlpha = 0.35;
  // true일 때 지도 오버레이에 시야각(부채꼴)을 노출한다.
  bool _isFovMode = false;
  late final String _kakaoApiKey;
  final bool _supportsKakaoMap = !kIsWeb;
  List<RecentPlaceSearch> _recentPlaceSearches = const [];
  bool _isSearchingPlace = false;

  static const double _fallbackLat = 37.499907;
  static const double _fallbackLng = 127.030719;

  @override
  void initState() {
    super.initState();
    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    _headingAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onHeadingAnimationTick);
    _headingNotifier.addListener(_onHeadingValueChanged);
    if (!widget.isPreview) {
      _startCompassTracking();
    }
    if (_supportsKakaoMap && _kakaoApiKey.isNotEmpty) {
      _initializeWebMap();
    }
    _loadSearchAssistData();
    if (!widget.isPreview) {
      _updateCurrentLocation();
    }
  }

  Future<void> _loadSearchAssistData() async {
    final recentSearches = await AppSettingsStorage.getRecentPlaceSearches();
    if (!mounted) {
      return;
    }
    setState(() {
      _recentPlaceSearches = recentSearches;
    });
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);

    final destinationChanged =
        oldWidget.externalDestinationLabel != widget.externalDestinationLabel;

    final oldLat = oldWidget.externalDestinationPosition?.latitude;
    final oldLng = oldWidget.externalDestinationPosition?.longitude;
    final newLat = widget.externalDestinationPosition?.latitude;
    final newLng = widget.externalDestinationPosition?.longitude;
    final positionChanged = oldLat != newLat || oldLng != newLng;

    if (!destinationChanged && !positionChanged) {
      return;
    }

    setState(() {
      _destinationLabel = widget.externalDestinationLabel;
      _destinationPosition = widget.externalDestinationPosition;
    });

    if (_destinationPosition != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _destinationPosition == null) {
          return;
        }
        _moveToPosition(_destinationPosition!);
      });
    }
  }

  @override
  void dispose() {
    _compassSubscription?.cancel();
    _headingNotifier.removeListener(_onHeadingValueChanged);
    _headingNotifier.dispose();
    _headingAnimationController
      ..removeListener(_onHeadingAnimationTick)
      ..dispose();
    super.dispose();
  }

  double _normalizeHeading(double value) {
    final normalized = value % 360;
    return normalized < 0 ? normalized + 360 : normalized;
  }

  double _interpolateShortestPath(double from, double to) {
    final delta = ((to - from + 540) % 360) - 180;
    return from + delta;
  }

  double _applyHeadingLowPass(double rawHeading) {
    final headingRad = rawHeading * math.pi / 180;
    final rawSin = math.sin(headingRad);
    final rawCos = math.cos(headingRad);

    if (_filteredHeadingSin == null || _filteredHeadingCos == null) {
      _filteredHeadingSin = rawSin;
      _filteredHeadingCos = rawCos;
    } else {
      _filteredHeadingSin =
          (_headingLowPassAlpha * rawSin) +
          ((1 - _headingLowPassAlpha) * _filteredHeadingSin!);
      _filteredHeadingCos =
          (_headingLowPassAlpha * rawCos) +
          ((1 - _headingLowPassAlpha) * _filteredHeadingCos!);
    }

    final filteredRad = math.atan2(_filteredHeadingSin!, _filteredHeadingCos!);
    return _normalizeHeading(filteredRad * 180 / math.pi);
  }

  void _onHeadingAnimationTick() {
    final animated = _headingAnimation?.value;
    if (animated == null) {
      return;
    }
    final normalized = _normalizeHeading(animated);
    _animatedHeading = normalized;
    // 전체 화면 setState 없이 heading 값만 효율적으로 전달한다.
    _headingNotifier.value = normalized;
  }

  void _animateHeadingTo(double targetHeading) {
    final begin = _animatedHeading;
    final end = _interpolateShortestPath(begin, targetHeading);

    _headingAnimation = Tween<double>(begin: begin, end: end).animate(
      CurvedAnimation(
        parent: _headingAnimationController,
        curve: Curves.linear,
      ),
    );

    _headingAnimationController
      ..stop()
      ..reset()
      ..forward();
  }

  void _onHeadingValueChanged() {
    _syncHeadingToMapWith(_headingNotifier.value);
  }

  void _startCompassTracking() {
    final stream = FlutterCompass.events;
    if (stream == null) {
      return;
    }

    _compassSubscription = stream.listen((event) {
      final heading = event.heading;
      if (heading == null) {
        return;
      }

      final normalizedRaw = _normalizeHeading(heading);
      final filtered = _applyHeadingLowPass(normalizedRaw);
      _animateHeadingTo(filtered);
    });
  }

  Future<void> _syncHeadingToMap() async {
    await _syncHeadingToMapWith(_headingNotifier.value);
  }

  Future<void> _syncHeadingToMapWith(double heading) async {
    if (!_isMapReady || _webViewController == null) {
      return;
    }

    // 과도한 JS 브리지 호출을 줄이기 위한 최소 변화량 제한.
    if (_lastHeadingSent != null) {
      final diff = (heading - _lastHeadingSent!).abs();
      final wrappedDiff = diff > 180 ? 360 - diff : diff;
      if (wrappedDiff < 0.25) {
        return;
      }
    }

    try {
      _lastHeadingSent = heading;
      // 지도는 고정(정북향)하고 현재 위치 오버레이만 회전시킨다.
      await _webViewController!.runJavaScript('window.__setHeading($heading);');
    } catch (_) {
      // Ignore transient WebView bridge timing issues.
    }
  }

  Future<void> _syncFovModeToMap() async {
    if (!_isMapReady || _webViewController == null) {
      return;
    }

    try {
      // JS에서 부채꼴 표시/숨김만 토글하고 마커 회전은 계속 유지한다.
      await _webViewController!.runJavaScript(
        'window.__setFovVisible(${_isFovMode ? 'true' : 'false'});',
      );
    } catch (_) {
      // Ignore transient WebView bridge timing issues.
    }
  }

  Future<void> _toggleFovMode() async {
    setState(() {
      _isFovMode = !_isFovMode;
    });
    // GPS 버튼 클릭 시 현재 위치로 다시 이동시켜 사용자가 길을 잃지 않게 한다.
    await _moveToCurrentPosition();
    // 버튼 상태 변경을 즉시 지도 오버레이 상태와 동기화한다.
    await _syncFovModeToMap();
  }

  // WebView 기반 카카오맵 초기화 + Flutter/JS 브릿지 채널 연결
  Future<void> _initializeWebMap() async {
    final configuredBaseUrl =
        dotenv.env['KAKAO_BASE_URL'] ?? 'https://localhost:8080/';
    final baseUrl = configuredBaseUrl.startsWith('http://')
        ? configuredBaseUrl.replaceFirst('http://', 'https://')
        : configuredBaseUrl;

    // 초기 로딩 시 지연을 줄이기 위해 마지막으로 알려진 위치를 먼저 확인하여 초기 좌표로 사용
    if (_currentPosition == null) {
      try {
        final lastPos = await Geolocator.getLastKnownPosition();
        if (lastPos != null) {
          _currentPosition = lastPos;
        }
      } catch (_) {}
    }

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
        // 맵이 준비되는 시점에 위치/방향/FOV 상태를 한 번에 초기 동기화한다.
        _moveToCurrentPosition();
        _syncHeadingToMap();
        _syncFovModeToMap();
      },
    );
    controller.addJavaScriptChannel('MapError', onMessageReceived: (_) {});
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
      buildKakaoMapHtml(
        kakaoApiKey: _kakaoApiKey,
        lat: initialLat,
        lng: initialLng,
      ),
      baseUrl: baseUrl,
    );
  }

  // 디바이스 GPS로 현재 위치를 가져오고 지도/텍스트를 동기화
  Future<void> _updateCurrentLocation() async {
    // 권한/서비스 상태를 확인한 뒤 단발성 현재 위치를 가져온다.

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
      // 1. 마지막으로 알려진 위치(Last Known)를 먼저 가져여 즉각적인 피드백 제공
      final lastPos = await Geolocator.getLastKnownPosition();
      if (lastPos != null && mounted) {
        setState(() {
          _currentPosition = lastPos;
        });
        _resolveNearbyPlace(lastPos);
        _moveToCurrentPosition();
      }

      // 2. 정확한 현재 위치를 비동기로 다시 가져와 갱신
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _currentPosition = position;
      });

      await _resolveNearbyPlace(position);
      await _moveToCurrentPosition();
    } catch (_) {
      return;
    }
  }

  Future<void> _moveToPosition(Position position) async {
    if (!_isMapReady || _webViewController == null) {
      return;
    }

    try {
      await _webViewController!.runJavaScript(
        'window.__showDestination(${position.latitude}, ${position.longitude});',
      );
    } catch (_) {
      // Ignore transient bridge timing issues.
    }
  }

  void _openRouteSelection() {
    final startLocation = _currentPosition == null
        ? null
        : RouteLocation(
            name: _startLabel,
            lat: _currentPosition!.latitude,
            lng: _currentPosition!.longitude,
          );
    final destinationLocation = _destinationPosition == null
        ? null
        : RouteLocation(
            name: _destinationLabel,
            lat: _destinationPosition!.latitude,
            lng: _destinationPosition!.longitude,
          );

    widget.onShowBottomNav?.call(false);
    Navigator.pushNamed(
      context,
      Routes.routeSelection,
      arguments: RouteSelectionArguments(
        initialStart: _startLabel,
        initialDestination: _destinationLabel,
        initialStartLocation: startLocation,
        initialDestinationLocation: destinationLocation,
      ),
    ).then((_) {
      widget.onShowBottomNav?.call(true);
      _loadSearchAssistData();
    });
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
        return;
      }

      final place = places.first;
      final buildingName = AddressFormatter.pickBuildingName(place);
      final roadAddress = AddressFormatter.composeRoadAddress(place);
      final areaFallback = AddressFormatter.firstNonEmpty([
        place.subAdministrativeArea,
        place.locality,
        place.subLocality,
      ]);

      final composed = buildingName ?? roadAddress ?? areaFallback;

      setState(() {
        // 출발지를 사용자가 바꾸지 않았다면 GPS 기반 실제 위치명으로 동기화.
        if (!_isStartCustomized &&
            composed != null &&
            composed.trim().isNotEmpty) {
          _startLabel = composed;
        }
      });
    } catch (_) {
      return;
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

      final label = AddressFormatter.firstNonEmpty([
        // 우선순위: POI명 > 건물명 > 축약 주소
        AddressFormatter.sanitizePoiName(poiName),
        AddressFormatter.sanitizeBuildingName(buildingName),
        AddressFormatter.compressAddress(roadAddress),
        AddressFormatter.compressAddress(lotAddress),
      ]);

      if (label == null) {
        return;
      }

      setState(() {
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
        return;
      }

      final target = (decoded['target'] as String?) == 'start'
          ? 'start'
          : 'destination';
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
            final lat = (item['lat'] as String?)?.trim();
            final lng = (item['lng'] as String?)?.trim();

            final resolvedName = AddressFormatter.firstNonEmpty([
              AddressFormatter.sanitizePoiName(placeName),
              AddressFormatter.compressAddress(roadAddress),
              AddressFormatter.compressAddress(lotAddress),
            ]);

            if (resolvedName == null) {
              return null;
            }

            return {
              'name': resolvedName,
              'detail': AddressFormatter.firstNonEmpty([
                AddressFormatter.compressAddress(roadAddress),
                AddressFormatter.compressAddress(lotAddress),
              ]),
              'distance': distance,
              'lat': lat,
              'lng': lng,
            };
          })
          .whereType<Map<String, String?>>()
          .toList();

      if (candidates.isEmpty) {
        return;
      }

      // 후보가 1개면 자동 선택, 여러 개면 사용자가 직접 선택.
      PlaceSelectionResult? selected;
      if (candidates.length == 1) {
        selected = PlaceSelectionResult(
          candidate: candidates.first,
          action: PlaceSelectionAction.select,
        );
      } else {
        selected = await showPlaceSelectionSheet(
          context: context,
          target: target,
          candidates: candidates,
          userLatitude: _currentPosition?.latitude,
          userLongitude: _currentPosition?.longitude,
        );
      }

      if (!mounted || selected == null) {
        return;
      }

      final picked = selected.candidate;

      final selectedName = picked['name'];
      if (selectedName == null || selectedName.trim().isEmpty) {
        return;
      }

      setState(() {
        if (target == 'start') {
          _startLabel = selectedName;
          _isStartCustomized = true;
        } else {
          _destinationLabel = selectedName;
          final latStr = picked['lat'];
          final lngStr = picked['lng'];
          if (latStr != null && lngStr != null) {
            final lat = double.tryParse(latStr);
            final lng = double.tryParse(lngStr);
            if (lat != null && lng != null) {
              _destinationPosition = Position(
                latitude: lat,
                longitude: lng,
                timestamp: DateTime.now(),
                accuracy: 0,
                altitude: 0,
                altitudeAccuracy: 0,
                heading: 0,
                headingAccuracy: 0,
                speed: 0,
                speedAccuracy: 0,
              );
            }
          }
        }
      });

      if (target == 'destination') {
        widget.onDestinationChanged?.call(
          _destinationLabel,
          _destinationPosition,
        );

        if (_destinationPosition != null) {
          await _moveToPosition(_destinationPosition!);
        }

        if (selected.action == PlaceSelectionAction.route) {
          _openRouteSelection();
        }
      }
    } catch (_) {
      // Ignore malformed map payload.
    }
  }

  // 출발지/도착지 검색 진입점: 키워드 입력 -> JS 검색 호출
  Future<void> _onSearchPlacePressed({required bool isStart}) async {
    if (_webViewController == null || !_isMapReady || _isSearchingPlace) {
      return;
    }

    setState(() {
      _isSearchingPlace = true;
    });

    final result = await showPlaceKeywordDialog(
      context: context,
      title: isStart ? '출발지 검색' : '도착지 검색',
      hint: isStart ? '예: 강남역, 삼성역' : '예: 멀티캠퍼스, 코엑스',
      target: isStart ? 'start' : 'destination',
      initialKeyword: isStart ? _startLabel : _destinationLabel,
      showMyLocation: false, // 메인 페이지에서는 내 위치 버튼 비표시
      recentSearches: _recentPlaceSearches,
    );

    if (!mounted || result == null) {
      if (mounted) {
        setState(() {
          _isSearchingPlace = false;
        });
      }
      return;
    }

    if (result.type == PlaceSearchDialogResultType.myLocation) {
      // 주소를 가져올 때까지 로딩 표시
      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => const Center(
            child: Card(
              shape: CircleBorder(),
              child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(),
              ),
            ),
          ),
        );
      }

      try {
        // 백그라운드에서 정확한 위치 정보를 가져와 업데이트
        await _updateCurrentLocation();
      } finally {
        if (mounted) {
          Navigator.of(context, rootNavigator: true).pop(); // 로딩 팝업 닫기
        }
      }

      if (mounted) {
        setState(() {
          _isSearchingPlace = false;
        });
      }
      return;
    }

    if (result.type == PlaceSearchDialogResultType.selectOnMap) {
      // "지도에서 선택" 선택 시 픽커 화면 노출
      final picked = await Navigator.push<MapLocationPickerResult>(
        context,
        MaterialPageRoute(
          builder: (context) => MapLocationPickerPage(
            initialLat: isStart ? _currentPosition?.latitude : _destinationPosition?.latitude,
            initialLng: isStart ? _currentPosition?.longitude : _destinationPosition?.longitude,
          ),
        ),
      );

      if (picked != null && mounted) {
        setState(() {
          if (isStart) {
            _startLabel = picked.address;
            _currentPosition = Position(
              latitude: picked.latitude,
              longitude: picked.longitude,
              timestamp: DateTime.now(),
              accuracy: 0,
              altitude: 0,
              altitudeAccuracy: 0,
              heading: 0,
              headingAccuracy: 0,
              speed: 0,
              speedAccuracy: 0,
            );
            _isStartCustomized = true;
          } else {
            _destinationLabel = picked.address;
            _destinationPosition = Position(
              latitude: picked.latitude,
              longitude: picked.longitude,
              timestamp: DateTime.now(),
              accuracy: 0,
              altitude: 0,
              altitudeAccuracy: 0,
              heading: 0,
              headingAccuracy: 0,
              speed: 0,
              speedAccuracy: 0,
            );
            widget.onDestinationChanged?.call(_destinationLabel, _destinationPosition);
            _moveToPosition(_destinationPosition!);
          }
        });
      }
      if (mounted) {
        setState(() {
          _isSearchingPlace = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isSearchingPlace = false;
      });
    }

    final keyword = result.keyword?.trim() ?? '';
    if (keyword.isEmpty) {
      return;
    }

    await AppSettingsStorage.addRecentPlaceSearch(
      RecentPlaceSearch(
        keyword: keyword,
        target: isStart ? 'start' : 'destination',
        searchedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    _loadSearchAssistData();

    // JSON 문자열로 감싸 JS 함수 호출 시 따옴표/공백 이슈를 방지.
    final encodedKeyword = jsonEncode(keyword);
    final target = isStart ? 'start' : 'destination';

    try {
      await _webViewController!.runJavaScript(
        'window.__searchPlace($encodedKeyword, "$target", ${_currentPosition?.latitude}, ${_currentPosition?.longitude});',
      );

      // 결과 선택 후 최종 안내를 보여주므로 여기서는 추가 메시지를 생략.
    } catch (_) {
      return;
    }
  }

  // 지도 중심/마커를 현재 GPS 좌표로 이동
  Future<void> _moveToCurrentPosition() async {
    if (!_isMapReady ||
        _webViewController == null ||
        _currentPosition == null) {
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

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: !_supportsKakaoMap || _kakaoApiKey.isEmpty
              ? Container(color: AppColors.locationTint)
              : _webViewController == null
              ? Container(color: AppColors.locationTint)
              : WebViewWidget(controller: _webViewController!),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: Container(
              color: AppColors.locationTint.withValues(alpha: 0.14),
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              children: [
                RouteCard(
                  destinationLabel: _destinationLabel,
                  onSearchDestination: () =>
                      _onSearchPlacePressed(isStart: false),
                  onOpenRouteSelection: _openRouteSelection,
                ),
                const Spacer(),
                // 하단 퀵 액션 영역
                Padding(
                  padding: const EdgeInsets.only(bottom: 100),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      // 출발지 검색 버튼
                      _QuickAction(
                        icon: Icons.trip_origin_rounded,
                        label: '출발지',
                        onTap: () => _onSearchPlacePressed(isStart: true),
                      ),
                      const SizedBox(width: 12),
                      // GPS 모드 토글
                      LocationCard(
                        onToggleMode: () => _toggleFovMode(),
                        isFovMode: _isFovMode,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (!_supportsKakaoMap || _kakaoApiKey.isEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 190,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: AppDecorations.notice,
              child: Text(
                _supportsKakaoMap
                    ? '.env의 KAKAO_JS_KEY가 비어 있어 지도가 보이지 않을 수 있습니다.'
                    : '웹에서는 kakao_map_plugin(WebView 기반)을 지원하지 않아 지도가 비활성화됩니다.',
                style: AppTextStyles.white12SemiBold,
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}

class _QuickAction extends StatefulWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_QuickAction> createState() => _QuickActionState();
}

class _QuickActionState extends State<_QuickAction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entry;

  @override
  void initState() {
    super.initState();
    _entry = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..forward();
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: _entry, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0.2, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: _entry, curve: Curves.easeOutCubic)),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(widget.icon, size: 22, color: AppColors.primary),
                const SizedBox(height: 2),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
