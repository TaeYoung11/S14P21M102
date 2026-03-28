import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:geocoding/geocoding.dart';

import '../../app_settings.dart';
import '../../css_style.dart';
import '../../router.dart';
import '../../background_navigation_service.dart';
import '../home/map/kakao_map_html.dart';
import '../home/utils/address_formatter.dart';
import '../home/widgets/map_location_picker_page.dart';
import '../home/widgets/place_keyword_dialog.dart';
import '../home/widgets/place_selection_sheet.dart';
import 'models/route_api_models.dart';
import 'models/route_ui_models.dart';
import 'services/route_api_service.dart';
import 'services/route_realtime_adapter.dart';
import 'utils/route_colors.dart';
import 'utils/transit_labels.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/route_step.dart';
import '../ar/models/step_type.dart';
import '../ar/models/transport_type.dart';
import 'services/route_mapping_adapter.dart';
import 'services/route_mapping_loader.dart';

import 'package:google_maps_flutter/google_maps_flutter.dart';

// 경로 목록 정렬 기준
enum _SortMode { none, transfers, time, walk }

class RouteSelectionScreen extends StatefulWidget {
  const RouteSelectionScreen({
    super.key,
    this.initialStart = '',
    this.initialDestination = '',
    this.initialStartLocation,
    this.initialDestinationLocation,
  });

  final String initialStart;
  final String initialDestination;
  final RouteLocation? initialStartLocation;
  final RouteLocation? initialDestinationLocation;

  @override
  State<RouteSelectionScreen> createState() => _RouteSelectionScreenState();
}

/// 출발지/목적지를 선택한 뒤 경로 목록 API를 호출해 결과를 표시하는 화면.
class _RouteSelectionScreenState extends State<RouteSelectionScreen> {
  static const double _fallbackLat = 37.499907;
  static const double _fallbackLng = 127.030719;

  final TextEditingController _startController = TextEditingController();
  final TextEditingController _destinationController = TextEditingController();
  final RouteApiService _routeApiService = RouteApiService();
  final bool _supportsKakaoMap = !kIsWeb;

  WebViewController? _searchWebViewController;
  Completer<List<Map<String, String?>>?>? _searchResultCompleter;
  bool _isSearchMapReady = false;
  late final String _kakaoApiKey;

  RouteLocation? _startLocation;
  RouteLocation? _destinationLocation;
  // `_showRouteList`는 조회 시도 전/후 빈 상태 화면 전환에 사용된다.
  bool _showRouteList = false;
  bool _isLoadingRoutes = false;
  String? _routeErrorMessage;
  List<RoutePathSummary> _routes = const [];
  _SortMode _sortMode = _SortMode.none;
  bool _isApplyingSort = false;
  int _sortRevision = 0;
  final ScrollController _routeListScrollController = ScrollController();
  List<RecentPlaceSearch> _recentPlaceSearches = const [];
  double? _cachedUserLatitude;
  double? _cachedUserLongitude;
  bool _isSearchingPlace = false;

  List<RoutePathSummary> get _sortedRoutes {
    // 원본 순서를 보존하기 위해 복사본을 정렬한다.
    final list = List<RoutePathSummary>.from(_routes);
    switch (_sortMode) {
      case _SortMode.transfers:
        list.sort((a, b) => a.transferCount.compareTo(b.transferCount));
        break;
      case _SortMode.time:
        list.sort((a, b) => a.totalTime.compareTo(b.totalTime));
        break;
      case _SortMode.walk:
        list.sort((a, b) => a.totalWalk.compareTo(b.totalWalk));
        break;
      case _SortMode.none:
        break;
    }
    return list;
  }

  Future<void> _setSort(_SortMode mode) async {
    if (_isApplyingSort || _isLoadingRoutes || _routes.isEmpty) {
      return;
    }
    final nextMode = _sortMode == mode ? _SortMode.none : mode;
    setState(() {
      _isApplyingSort = true;
    });

    // 짧은 적용 상태를 보여 사용자에게 정렬 반응을 명확히 전달한다.
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (!mounted) {
      return;
    }

    setState(() {
      _sortMode = nextMode;
      _isApplyingSort = false;
      _sortRevision++;
    });

    if (_routeListScrollController.hasClients) {
      await _routeListScrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    _startController.text = widget.initialStart;
    _destinationController.text = widget.initialDestination;
    _startLocation = widget.initialStartLocation;
    _destinationLocation = widget.initialDestinationLocation;
    _loadSearchAssistData();
    unawaited(_primeUserLocation());
    if (_supportsKakaoMap && _kakaoApiKey.isNotEmpty) {
      _initializeSearchWebMap();
    }
  }

  Future<void> _primeUserLocation() async {
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) {
        _cachedUserLatitude = lastKnown.latitude;
        _cachedUserLongitude = lastKnown.longitude;
        
        // 출발지가 비어있다면 마지막으로 알려진 위치로 채운다.
        if (_startLocation == null || _startController.text.isEmpty) {
          _setStartToCurrentLocation(lastKnown);
        }
      }
    } catch (_) {}

    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      final current = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.low,
        timeLimit: const Duration(seconds: 3),
      );
      
      _cachedUserLatitude = current.latitude;
      _cachedUserLongitude = current.longitude;
      RouteManager.instance.updateLastPosition(current);

      // 최신 위치로 다시 한번 업데이트 (특히 주소 변환을 위해)
      if (_startLocation == null || _startController.text == '현재 위치') {
        _setStartToCurrentLocation(current);
      }
    } catch (_) {}
  }

  void _setStartToCurrentLocation(Position pos) {
    setState(() {
      _startLocation = RouteLocation(
        name: '현재 위치',
        lat: pos.latitude,
        lng: pos.longitude,
      );
      _startController.text = '현재 위치';
    });

    // 백그라운드에서 실제 주소로 변환 시도
    _reverseGeocode(pos.latitude, pos.longitude).then((address) {
      if (address != null && mounted) {
        setState(() {
          // 사용자가 벌써 다른 주소를 입력했거나 바꿨을 수도 있으니
          // '현재 위치'라고 떠있는 상태일 때만 실제 주소로 업데이트
          if (_startController.text == '현재 위치') {
            _startController.text = address;
            _startLocation = _startLocation?.copyWith(name: address);
          }
        });
      }
    });
  }

  Future<String?> _reverseGeocode(double lat, double lng) async {
    try {
      final placemarks = await placemarkFromCoordinates(lat, lng);
      if (placemarks.isNotEmpty) {
        final place = placemarks.first;
        final building = AddressFormatter.pickBuildingName(place);
        final road = AddressFormatter.composeRoadAddress(place);
        return building ?? road;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _loadSearchAssistData() async {
    // 최근 검색어는 UX 보조 정보라 화면 진입 시 비동기로 로드한다.
    final recentSearches = await AppSettingsStorage.getRecentPlaceSearches();
    if (!mounted) {
      return;
    }
    setState(() {
      _recentPlaceSearches = recentSearches;
    });
  }

  @override
  void dispose() {
    if (_searchResultCompleter != null &&
        !_searchResultCompleter!.isCompleted) {
      _searchResultCompleter!.complete(null);
    }
    _startController.dispose();
    _destinationController.dispose();
    _routeListScrollController.dispose();
    super.dispose();
  }

  Future<void> _initializeSearchWebMap() async {
    // 장소 검색은 웹뷰 JS 브리지를 사용하므로 검색용 맵을 백그라운드에서 초기화한다.
    final configuredBaseUrl =
        dotenv.env['KAKAO_BASE_URL'] ?? 'https://localhost:8080/';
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
          _isSearchMapReady = true;
        });
      },
    );
    controller.addJavaScriptChannel(
      'MapError',
      onMessageReceived: (_) {
        if (_searchResultCompleter != null &&
            !_searchResultCompleter!.isCompleted) {
          _searchResultCompleter!.complete(const []);
        }
      },
    );
    controller.addJavaScriptChannel(
      'PlaceSearchResult',
      onMessageReceived: (message) {
        _completeSearchResult(message.message);
      },
    );

    setState(() {
      _searchWebViewController = controller;
    });

    await controller.loadHtmlString(
      buildKakaoMapHtml(
        kakaoApiKey: _kakaoApiKey,
        lat: _fallbackLat,
        lng: _fallbackLng,
      ),
      baseUrl: baseUrl,
    );
  }

  void _completeSearchResult(String rawMessage) {
    // JS에서 전달한 원본 payload를 안전하게 파싱해 후보 목록으로 변환한다.
    final completer = _searchResultCompleter;
    if (completer == null || completer.isCompleted) {
      return;
    }

    if (rawMessage.trim().isEmpty) {
      completer.complete(const []);
      return;
    }

    try {
      final decoded = jsonDecode(rawMessage);
      if (decoded is! Map<String, dynamic>) {
        completer.complete(const []);
        return;
      }

      if (decoded['ok'] != true) {
        completer.complete(const []);
        return;
      }

      final candidatesRaw = decoded['candidates'];
      if (candidatesRaw is! List || candidatesRaw.isEmpty) {
        completer.complete(const []);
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

            if (resolvedName == null || lat == null || lng == null) {
              return null;
            }

            return <String, String?>{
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

      completer.complete(candidates);
    } catch (_) {
      completer.complete(const []);
    }
  }

  Future<List<Map<String, String?>>> _searchPlaceCandidatesByWebView(
    String keyword,
  ) async {
    // 카카오 웹뷰 브리지를 통해 장소 후보와 좌표를 함께 받아온다.
    if (!_supportsKakaoMap ||
        _kakaoApiKey.isEmpty ||
        _searchWebViewController == null) {
      return const [];
    }

    final ready = await _waitForSearchMapReady();
    if (!ready) {
      return const [];
    }

    final completer = Completer<List<Map<String, String?>>?>();
    // 현재 검색 요청의 응답 목적지를 교체한다.
    _searchResultCompleter = completer;

    try {
      final encodedKeyword = jsonEncode(keyword.trim());
      await _searchWebViewController!.runJavaScript(
        'window.__searchPlace($encodedKeyword, "destination", $_cachedUserLatitude, $_cachedUserLongitude);',
      );
      final results = await completer.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () => const [],
      );
      return results ?? const [];
    } catch (_) {
      if (!completer.isCompleted) {
        completer.complete(const []);
      }
      return const [];
    } finally {
      if (identical(_searchResultCompleter, completer)) {
        _searchResultCompleter = null;
      }
    }
  }

  Future<bool> _waitForSearchMapReady() async {
    // 맵 준비 이벤트가 늦게 오는 경우를 대비해 짧은 polling으로 readiness를 보장한다.
    if (_isSearchMapReady) {
      return true;
    }

    for (var attempt = 0; attempt < 30; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (_isSearchMapReady) {
        return true;
      }
    }

    return false;
  }

  Future<void> _onSearchPressed() async {
    // 경로 API는 좌표가 필수라서 텍스트뿐 아니라 좌표 보유 여부를 먼저 검증한다.
    final startName = _startController.text.trim();
    final destinationName = _destinationController.text.trim();

    if (startName.isEmpty || destinationName.isEmpty) {
      _showSnackBar('출발지와 목적지를 모두 설정해 주세요.');
      return;
    }

    if (_startLocation == null || !_startLocation!.hasCoordinates) {
      _showSnackBar('출발지 좌표 정보가 없습니다. 출발지를 다시 선택해 주세요.');
      return;
    }

    if (_destinationLocation == null || !_destinationLocation!.hasCoordinates) {
      _showSnackBar('목적지 좌표 정보가 없습니다. 목적지를 다시 선택해 주세요.');
      return;
    }

    await AppSettingsStorage.addRecentRoute(
      RouteBookmark(
        start: RoutePoint(
          name: _startLocation!.name,
          lat: _startLocation!.lat!,
          lng: _startLocation!.lng!,
        ),
        destination: RoutePoint(
          name: _destinationLocation!.name,
          lat: _destinationLocation!.lat!,
          lng: _destinationLocation!.lng!,
        ),
        savedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    _loadSearchAssistData();

    setState(() {
      _showRouteList = true;
      _isLoadingRoutes = true;
      _routeErrorMessage = null;
      _routes = const [];
    });

    try {
      final response = await _routeApiService.searchRoutes(
        start: _startLocation!,
        destination: _destinationLocation!,
      );

      if (!mounted) {
        return;
      }

      // 수도권 전용 서비스이므로, 기차, 고속버스, 항공 등(trafficType >= 4)
      // 시외 이동 수단이 포함된 경로는 결과에서 제외한다.
      final filteredPaths = response.paths.where((path) {
        return !path.segments.any((segment) => segment.trafficType >= 4);
      }).toList();

      if (filteredPaths.isNotEmpty) {
        // 실시간 정보 기반 정렬 보정 (비동기, UI 블로킹 없음)
        // 정렬 보정을 마치고 화면에 한 번에 표시하여 리스트 항목이 중간에 바뀌는(점핑) 현상을 방지합니다.
        try {
          final enrichedPaths = await _enrichRoutesWithRealtime(filteredPaths);
          if (!mounted) return;
          setState(() {
            _routes = enrichedPaths;
            _isLoadingRoutes = false;
            _sortMode = _SortMode.none;
            _isApplyingSort = false;
            _sortRevision++;
            _routeErrorMessage = null;
          });
        } catch (e) {
          if (!mounted) return;
          debugPrint('[RouteSelection] enrichment failed: $e');
          setState(() {
            _routes = filteredPaths;
            _isLoadingRoutes = false;
            _sortMode = _SortMode.none;
            _isApplyingSort = false;
            _sortRevision++;
            _routeErrorMessage = null;
          });
        }
      } else {
        setState(() {
          _routes = const [];
          _isLoadingRoutes = false;
          _sortMode = _SortMode.none;
          _isApplyingSort = false;
          _sortRevision++;

          if (response.paths.isNotEmpty) {
            _routeErrorMessage = '수도권 내에서 이동 가능한 경로가 없습니다.';
          }
        });
      }
    } on RouteApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoadingRoutes = false;
        _routeErrorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoadingRoutes = false;
        _routeErrorMessage = '경로를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.';
      });
    }
  }

  Future<List<RoutePathSummary>> _enrichRoutesWithRealtime(List<RoutePathSummary> paths) async {
    // 실시간 정보를 기반으로 추천 순서를 보정한다.
    // 상위 N개 경로에 대해 상세 정보를 fetch하고 전 구간의 실시간 도착 가능 여부를 확인한다.
    final topPaths = paths.take(2).toList();
    final remainingPaths = paths.skip(2).toList();
    
    final List<_EnrichedPath> enriched = [];
    
    if (!mounted) return paths;

    await Future.wait(topPaths.map((path) async {
      try {
        // 1. 상세 정보 로드 (카드가 이미 캐시에 저장했으면 재사용)
        final cacheKey = DetailedRouteCard.buildCacheKey(
          pathIndex: path.pathIndex,
          start: _startLocation!,
          destination: _destinationLocation!,
        );
        final cached = _DetailedRouteCardState._memoryCache[cacheKey];

        final RouteDetailResponse detail;
        if (cached != null) {
          detail = cached.detail;
        } else {
          detail = await _routeApiService.searchRouteDetail(
            start: _startLocation!,
            destination: _destinationLocation!,
            pathIndex: path.pathIndex,
          );
        }

        // [Optimization] 목록 화면에서는 고정밀 좌표(DetailedSegments) 로딩이 필요 없으므로 생략합니다.
        // 이는 수십 건의 불필요한 Mapping API(TMap/ODSay) 호출을 차단합니다.
        final updatedDetail = detail;
        
        double totalPenalty = 0;
        bool firstTransitFound = false;

        // 2. 모든 대중교통 구간에 대해 실시간 정보 확인하여 패널티/가산점 계산
        for (var i = 0; i < updatedDetail.segments.length; i++) {
          final s = updatedDetail.segments[i];
          if (s.trafficType != 1 && s.trafficType != 2) continue;

          // 카드가 이미 캐시한 실시간 데이터가 있으면 재사용하여 중복 API 호출 방지
          final cachedRt = cached?.realtimeCache[i];
          final rt = cachedRt ?? await _fetchRealtimeForEnrichment(s);
          if (rt != null) {
            // [Optimization] 정렬 가중치 계산 후, 해당 경로의 상세 카드에서 바로 쓸 수 있도록 실시간 데이터도 캐싱합니다.
            final cardCacheKey = DetailedRouteCard.buildCacheKey(
              pathIndex: path.pathIndex,
              start: _startLocation!,
              destination: _destinationLocation!,
            );
            final existingEntry = _DetailedRouteCardState._memoryCache[cardCacheKey];
            if (existingEntry != null) {
              existingEntry.realtimeCache[i] = rt;
            }

            if (rt.message != null) {
              final msg = rt.message!;
              if (msg.contains('종료') || msg.contains('차고지') || msg.contains('운행없음')) {
                totalPenalty += 120;
              } else if (!firstTransitFound && (msg.contains('곧 도착') || msg.contains('도착'))) {
                totalPenalty -= 2;
              }
            }

            if (rt.headline.isEmpty && (rt.message == null || rt.message!.isEmpty)) {
              totalPenalty += (s.trafficType == 2) ? 60 : 20;
            } else if (rt.minutes != null && !firstTransitFound) {
              if (rt.minutes! > 8) {
                totalPenalty += (rt.minutes! - 8) * 0.8;
              }
            }
            
            firstTransitFound = true;
            // [Optimization] 첫 번째 대중교통 수단의 대기 시간만 확인해도 충분하므로 루프를 중단합니다.
            // 이를 통해 전 구간에 대한 불필요한 실시간 API 호출을 줄입니다.
            break; 
          }
        }

        if (!firstTransitFound) {
          // 대중교통 수단이 아예 없는 도보 경로는 가산점
          totalPenalty -= 1;
        }

        // 3. 메모리 캐시 저장 (DetailedRouteCard에서 즉시 사용)
        _DetailedRouteCardState._memoryCache[cacheKey] = _RouteCardMemoryCacheEntry(
          detail: updatedDetail,
          detailFetchedAt: DateTime.now(),
        );

        enriched.add(_EnrichedPath(path, path.totalTime.toDouble() + totalPenalty));
      } catch (e) {
        // 상세 분석 실패 시 안전을 위해 하위권으로 밀어냄
        enriched.add(_EnrichedPath(path, path.totalTime.toDouble() + 25));
      }
    }));

    // 나머지 경로들 추가
    for (final p in remainingPaths) {
      enriched.add(_EnrichedPath(p, p.totalTime.toDouble() + 40)); // 상세 분석 못한 것들은 살짝 하위로
    }

    enriched.sort((a, b) => a.score.compareTo(b.score));
    return enriched.map((e) => e.path).toList();
  }

  Future<RealtimePanelData?> _fetchRealtimeForEnrichment(RouteSegmentDetail segment) async {
    try {
      if (segment.trafficType == 1) {
        // 지하철
        final stationCandidates = RouteRealtimeAdapter.buildSubwayStationCandidates(segment);
        if (stationCandidates.isEmpty) return null;
        
        for (final station in stationCandidates) {
          final fetched = await _routeApiService.searchSubwayArrival(station: station);
          if (fetched.isNotEmpty) {
            return RouteRealtimeAdapter.buildSubwayFromArrival(
              fetched,
              targetStationNames: RouteRealtimeAdapter.buildFutureStationNames(segment, station),
            );
          }
        }
      } else if (segment.trafficType == 2) {
        // 버스
        // enrichment에서는 간소화된 버전으로 체크 가능
        final stationId = segment.stationId?.toString();
        if (stationId == null || stationId.isEmpty) return null;
        
        final arrivals = await _routeApiService.searchBusArrival(
          stationId: stationId,
          localStationId: segment.localStationId,
          localRouteId: segment.busLocalId,
        );
        return RouteRealtimeAdapter.buildBus(arrivals, laneName: segment.laneName);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _onSearchPlacePressed({required bool isStart}) async {
    if (_isSearchingPlace) return;
    setState(() => _isSearchingPlace = true);

    // 키워드 입력 -> 후보 조회 -> 단일/다중 선택 -> 좌표 포함 위치 저장 순서로 처리한다.
    final result = await showPlaceKeywordDialog(
      context: context,
      title: isStart ? '출발지 검색' : '목적지 검색',
      hint: isStart ? '예: 강남역, 삼성역' : '예: 멀티캠퍼스, 코엑스',
      target: isStart ? 'start' : 'destination',
      initialKeyword: isStart ? _startController.text : _destinationController.text,
      recentSearches: _recentPlaceSearches,
    );

    if (!mounted || result == null) {
      if (mounted) setState(() => _isSearchingPlace = false);
      return;
    }

    if (result.type == PlaceSearchDialogResultType.myLocation) {
      // "내 위치" 선택 시 반응성을 위해 마지막 위치를 먼저 시도
      try {
        // 로딩 표시 시작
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
          // 1. 정확한 최신 위치 정보 가져오기
          final pos = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.high,
          );

          // 2. 주소로 변환 (역지오코딩)
          final address =
              await _reverseGeocode(pos.latitude, pos.longitude) ?? '현재 위치';

          if (mounted) {
            final updatedLocation = RouteLocation(
              name: address,
              lat: pos.latitude,
              lng: pos.longitude,
            );
            setState(() {
              if (isStart) {
                _startController.text = updatedLocation.name;
                _startLocation = updatedLocation;
              } else {
                _destinationController.text = updatedLocation.name;
                _destinationLocation = updatedLocation;
              }
              // 위치가 바뀌었으므로 이전 경로 목록은 초기화
              _showRouteList = false;
              _routes = const [];
            });
          }
        } catch (_) {
          if (mounted) _showSnackBar('현재 위치 정보를 가져올 수 없습니다.');
        } finally {
          if (mounted) {
            Navigator.of(context, rootNavigator: true).pop(); // 로딩 팝업 닫기
          }
        }

      } catch (_) {
        if (mounted) _showSnackBar('위치 기능을 사용할 수 없습니다.');
      }
      
      if (mounted) setState(() => _isSearchingPlace = false);
      return;
    }

    if (result.type == PlaceSearchDialogResultType.selectOnMap) {
      // "지도에서 선택" 선택 시 픽커 화면 노출
      final picked = await Navigator.push<MapLocationPickerResult>(
        context,
        MaterialPageRoute(
          builder: (context) => MapLocationPickerPage(
            initialLat: isStart 
              ? (_startLocation?.lat ?? _cachedUserLatitude)
              : (_destinationLocation?.lat ?? _cachedUserLatitude),
            initialLng: isStart
              ? (_startLocation?.lng ?? _cachedUserLongitude)
              : (_destinationLocation?.lng ?? _cachedUserLongitude),
          ),
        ),
      );

      if (picked != null && mounted) {
        final location = RouteLocation(
          name: picked.address,
          lat: picked.latitude,
          lng: picked.longitude,
        );
        setState(() {
          if (isStart) {
            _startController.text = location.name;
            _startLocation = location;
          } else {
            _destinationController.text = location.name;
            _destinationLocation = location;
          }
          _showRouteList = false;
        });
      }
      if (mounted) setState(() => _isSearchingPlace = false);
      return;
    }

    if (mounted) setState(() => _isSearchingPlace = false);

    final keyword = result.keyword?.trim() ?? '';
    if (keyword.isEmpty) {
      if (mounted) setState(() => _isSearchingPlace = false);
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

    final candidates = await _searchPlaceCandidates(keyword);
    if (!mounted) {
      return;
    }

    if (candidates.isEmpty) {
      _showSnackBar('검색 결과가 없습니다. 다른 키워드로 시도해 주세요.');
      return;
    }

    PlaceSelectionResult? selected;
    if (candidates.length == 1) {
      selected = PlaceSelectionResult(
        candidate: candidates.first,
        action: PlaceSelectionAction.select,
      );
    } else {
      final userLat = _cachedUserLatitude ?? _startLocation?.lat;
      final userLng = _cachedUserLongitude ?? _startLocation?.lng;
      // 선택 시트는 즉시 열고, 최신 위치는 백그라운드에서 갱신한다.
      unawaited(_primeUserLocation());

      if (!mounted) {
        return;
      }

      selected = await showPlaceSelectionSheet(
        context: context,
        target: isStart ? 'start' : 'destination',
        candidates: candidates,
        userLatitude: userLat,
        userLongitude: userLng,
      );
    }

    if (!mounted || selected == null) {
      return;
    }

    final location = RouteLocation.fromPlaceCandidate(selected.candidate);
    if (location.name.isEmpty || !location.hasCoordinates) {
      _showSnackBar('선택한 장소의 좌표 정보를 확인할 수 없습니다.');
      return;
    }

    setState(() {
      if (isStart) {
        _startController.text = location.name;
        _startLocation = location;
      } else {
        _destinationController.text = location.name;
        _destinationLocation = location;
      }
      _showRouteList = false;
      _routeErrorMessage = null;
      _routes = const [];
    });

    if (selected.action == PlaceSelectionAction.route) {
      if ((_startLocation?.hasCoordinates ?? false) &&
          (_destinationLocation?.hasCoordinates ?? false)) {
        await _onSearchPressed();
      } else {
        _showSnackBar('출발지와 목적지를 모두 선택하면 바로 길찾기를 시작합니다.');
      }
    }
  }

  void _swapLocations() {
    if (_isSearchingPlace || _isLoadingRoutes) return;

    setState(() {
      final oldStartLocation = _startLocation;
      final oldStartText = _startController.text;

      _startLocation = _destinationLocation;
      _startController.text = _destinationController.text;

      _destinationLocation = oldStartLocation;
      _destinationController.text = oldStartText;

      // 위치가 바뀌었으므로 기존 검색 결과 초기화
      _showRouteList = false;
      _routes = const [];
      _routeErrorMessage = null;
    });
  }

  Future<List<Map<String, String?>>> _searchPlaceCandidates(
    String keyword,
  ) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return const [];
    }

    return _searchPlaceCandidatesByWebView(trimmed);
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _buildRouteLabel(RoutePathSummary route, int index) {
    // 정렬 중일 때는 정렬 기준을 라벨로 노출한다.
    if (index == 0 && _sortMode == _SortMode.none) {
      return '실시간 추천';
    }
    switch (route.pathType) {
      case 1:
        return '지하철 위주';
      case 2:
        return '버스 위주';
      default:
        return '대체 경로';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('경로 선택', style: AppTextStyles.title20Bold),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.inputBg,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A), size: 20),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                children: [
                  _buildCompactLocationBar(),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: _isLoadingRoutes
                            ? null
                            : AppGradients.primary,
                        color: _isLoadingRoutes ? AppColors.mutedLight : null,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: _isLoadingRoutes
                            ? []
                            : [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.35),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                      ),
                      child: ElevatedButton(
                        onPressed: _isLoadingRoutes ? null : _onSearchPressed,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          disabledBackgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (!_isLoadingRoutes) ...[
                              const Icon(Icons.search_rounded, size: 20, color: Colors.white),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              _isLoadingRoutes ? '경로 불러오는 중...' : '경로 찾기',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_showRouteList && _routes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildSortBar(),
                  ],
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _showRouteList = false;
                          _routes = const [];
                          _sortMode = _SortMode.none;
                        });
                        BackgroundNavigationService.stop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.stop_circle_outlined, size: 14, color: AppColors.danger),
                            const SizedBox(width: 4),
                            Text('안내 종료', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: _buildRouteContent(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_searchWebViewController != null)
            Positioned(
              left: 0,
              bottom: 0,
              width: 1,
              height: 1,
              child: Opacity(
                opacity: 0,
                child: IgnorePointer(
                  child: WebViewWidget(controller: _searchWebViewController!),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRouteContent() {
    // 검색 전/로딩/에러/빈결과/목록의 5가지 상태를 하나의 엔트리에서 분기한다.
    if (!_showRouteList) {
      return Center(
        key: const ValueKey('route-empty'),
        child: Container(
          padding: const EdgeInsets.all(32),
          decoration: AppDecorations.card(radius: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  gradient: AppGradients.slate,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.map_outlined, size: 28, color: Colors.white),
              ),
              const SizedBox(height: 18),
              Text(
                '출발지와 목적지를 입력하고\n경로를 찾아보세요.',
                style: AppTextStyles.muted14.copyWith(fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (_isLoadingRoutes) {
      return Center(
        key: const ValueKey('route-loading'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                strokeWidth: 3.5,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '경로를 검색하고 있습니다...',
              style: AppTextStyles.muted14.copyWith(fontSize: 15),
            ),
          ],
        ),
      );
    }

    if (_isApplyingSort) {
      return Center(
        key: ValueKey('route-sort-loading-$_sortRevision'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
            ),
            const SizedBox(height: 10),
            Text('정렬 적용 중...', style: AppTextStyles.muted13),
          ],
        ),
      );
    }

    if (_routeErrorMessage != null) {
      return Center(
        key: const ValueKey('route-error'),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.all(28),
          decoration: AppDecorations.card(radius: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  gradient: AppGradients.rose,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.error_outline_rounded, size: 28, color: Colors.white),
              ),
              const SizedBox(height: 16),
              Text(
                _routeErrorMessage!,
                style: AppTextStyles.muted14.copyWith(fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (_routes.isEmpty) {
      return Center(
        key: const ValueKey('route-none'),
        child: Container(
          padding: const EdgeInsets.all(32),
          decoration: AppDecorations.card(radius: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  gradient: AppGradients.violet,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.search_off_rounded, size: 28, color: Colors.white),
              ),
              const SizedBox(height: 16),
              Text(
                '추천 가능한 경로가 없습니다.',
                style: AppTextStyles.muted14.copyWith(fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    final sorted = _sortedRoutes;
    return ListView.separated(
      key: ValueKey('route-list-${_sortMode.name}-$_sortRevision'),
      controller: _routeListScrollController,
      itemCount: sorted.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final route = sorted[index];
        return DetailedRouteCard(
          route: route,
          label: _buildRouteLabel(route, index),
          startLocation: _startLocation!,
          destinationLocation: _destinationLocation!,
        );
      },
    );
  }

  Widget _buildCompactLocationBar() {
    final startText = _startController.text.trim().isEmpty
        ? '출발지 검색'
        : _startController.text.trim();
    final destText = _destinationController.text.trim().isEmpty
        ? '목적지 검색'
        : _destinationController.text.trim();
    final hasStart = _startController.text.trim().isNotEmpty;
    final hasDest = _destinationController.text.trim().isNotEmpty;

    return Container(
      decoration: AppDecorations.card(radius: 20),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              // 좌측: 타임라인 점+선
              Column(
                children: [
                  Container(
                    width: 10, height: 10,
                    decoration: BoxDecoration(
                      color: AppColors.success,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: AppColors.success.withValues(alpha: 0.3), blurRadius: 6)],
                    ),
                  ),
                  Container(width: 1.5, height: 20, color: AppColors.divider),
                  Container(
                    width: 10, height: 10,
                    decoration: BoxDecoration(
                      color: AppColors.rose,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: AppColors.rose.withValues(alpha: 0.3), blurRadius: 6)],
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              // 중앙: 출발지/도착지 세로 배치
              Expanded(
                child: Column(
                  children: [
                    InkWell(
                      onTap: () => _onSearchPlacePressed(isStart: true),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: hasStart ? Colors.transparent : AppColors.inputBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          startText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: hasStart ? FontWeight.w700 : FontWeight.w500,
                            color: hasStart ? const Color(0xFF0F1629) : AppColors.mutedLight,
                          ),
                        ),
                      ),
                    ),
                    Divider(height: 1, color: AppColors.divider, indent: 12, endIndent: 12),
                    InkWell(
                      onTap: () => _onSearchPlacePressed(isStart: false),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: hasDest ? Colors.transparent : AppColors.inputBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          destText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: hasDest ? FontWeight.w700 : FontWeight.w500,
                            color: hasDest ? const Color(0xFF0F1629) : AppColors.mutedLight,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // 우측: 전환 + 삭제 버튼
              Column(
                children: [
                  if (hasStart && hasDest)
                    GestureDetector(
                      onTap: _swapLocations,
                      child: Container(
                        width: 36, height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.primarySurface,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(Icons.swap_vert_rounded, size: 20, color: AppColors.primary),
                      ),
                    ),
                  if (hasStart || hasDest) ...[
                    const SizedBox(height: 6),
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _startController.clear();
                          _destinationController.clear();
                          _startLocation = null;
                          _destinationLocation = null;
                          _showRouteList = false;
                          _routes = const [];
                          _sortMode = _SortMode.none;
                          _routeErrorMessage = null;
                        });
                      },
                      child: Container(
                        width: 36, height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.inputBg,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(Icons.close_rounded, size: 18, color: AppColors.mutedLight),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSortBar() {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _SortChip(
                label: '최소 환승',
                icon: Icons.transfer_within_a_station_rounded,
                selected: _sortMode == _SortMode.transfers,
                loading: _isApplyingSort,
                onTap: () => _setSort(_SortMode.transfers),
              ),
              const SizedBox(width: 8),
              _SortChip(
                label: '최소 시간',
                icon: Icons.access_time_rounded,
                selected: _sortMode == _SortMode.time,
                loading: _isApplyingSort,
                onTap: () => _setSort(_SortMode.time),
              ),
              const SizedBox(width: 8),
              _SortChip(
                label: '최소 도보',
                icon: Icons.directions_walk_rounded,
                selected: _sortMode == _SortMode.walk,
                loading: _isApplyingSort,
                onTap: () => _setSort(_SortMode.walk),
              ),
            ],
          ),
        ),
        if (_isApplyingSort)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(
              minHeight: 2.5,
              color: AppColors.primary,
              backgroundColor: AppColors.primarySurface,
            ),
          ),
      ],
    );
  }
}

class _SortChip extends StatelessWidget {
  const _SortChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.loading,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: loading ? 0.7 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: loading ? null : onTap,
          borderRadius: BorderRadius.circular(24),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              gradient: selected ? AppGradients.primary : null,
              color: selected ? null : Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: selected
                  ? null
                  : Border.all(color: AppColors.inputBorder),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.25),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : [],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 4),
                ],
                Icon(
                  icon,
                  size: 16,
                  color: selected ? Colors.white : Colors.black54,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : Colors.black87,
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

class DetailedRouteCard extends StatefulWidget {
  const DetailedRouteCard({
    super.key,
    required this.route,
    required this.label,
    required this.startLocation,
    required this.destinationLocation,
  });

  final RoutePathSummary route;
  final String label;
  final RouteLocation startLocation;
  final RouteLocation destinationLocation;
  
  static String buildCacheKey({
    required int pathIndex,
    required RouteLocation start,
    required RouteLocation destination,
  }) {
    String locationKey(RouteLocation loc) {
      if (loc.hasCoordinates) {
        return '${loc.lat!.toStringAsFixed(5)},${loc.lng!.toStringAsFixed(5)}';
      }
      return loc.name.trim();
    }

    final sKey = locationKey(start);
    final dKey = locationKey(destination);
    return '$pathIndex|$sKey|$dKey';
  }

  @override
  State<DetailedRouteCard> createState() => _DetailedRouteCardState();
}

class _RouteCardMemoryCacheEntry {
  _RouteCardMemoryCacheEntry({
    required this.detail,
    required this.detailFetchedAt,
    Map<int, RealtimePanelData>? realtimeCache,
  }) : realtimeCache = realtimeCache ?? {};

  final RouteDetailResponse detail;
  final DateTime detailFetchedAt;
  final Map<int, RealtimePanelData> realtimeCache;
}

class _DetailedRouteCardState extends State<DetailedRouteCard> {
  final RouteApiService _routeApiService = RouteApiService();
  static const bool _preloadDetailInList = true;
  static final Map<String, _RouteCardMemoryCacheEntry> _memoryCache =
      <String, _RouteCardMemoryCacheEntry>{};
  static const Duration _detailCacheTtl = Duration(minutes: 10);

  bool _isLoadingDetail = true;
  bool _isStartingGuidance = false;
  String? _errorMessage;
  RouteDetailResponse? _routeDetail;
  final Map<int, RealtimePanelData> _segmentRealtime = {};
  Timer? _realtimeRefreshTimer;

  // 실시간 정보 검증 상태 추가
  bool _isRealtimeCheckingDone = false;

  @override
  void initState() {
    super.initState();
    if (!_preloadDetailInList) {
      _isLoadingDetail = false;
      return;
    }

    final restored = _restoreFromMemoryCache();
    if (!restored) {
      // [Performance] 리스트의 모든 항목을 한꺼번에 상세 조회하지 않고, 
      // 상위 2개 항목만 먼저 로드하여 초기 화면 구성 속도를 개선합니다.
      // 나머지는 사용자가 직접 선택하거나 하단으로 내릴 때 로드되도록 제어할 수 있습니다.
      if (widget.route.pathIndex < 2) {
        _loadRouteDetail();
      } else {
        setState(() {
          _isLoadingDetail = false;
        });
      }
    } else {
      // 캐시에서 복구했을 때, 실시간 정보도 이미 있다면 추가 호출을 생략합니다.
      if (!_isRealtimeCheckingDone) {
        _fetchSegmentRealtime();
      }
    }
  }

  @override
  void dispose() {
    _realtimeRefreshTimer?.cancel();
    super.dispose();
  }

  String get _cacheKey => DetailedRouteCard.buildCacheKey(
        pathIndex: widget.route.pathIndex,
        start: widget.startLocation,
        destination: widget.destinationLocation,
      );

  bool _restoreFromMemoryCache() {
    final cached = _memoryCache[_cacheKey];
    if (cached == null) {
      return false;
    }

    final now = DateTime.now();
    if (now.difference(cached.detailFetchedAt) > _detailCacheTtl) {
      _memoryCache.remove(_cacheKey);
      return false;
    }

    _routeDetail = cached.detail;
    // 캐시된 실시간 정보가 있다면 복구
    if (cached.realtimeCache.isNotEmpty) {
      _segmentRealtime.addAll(cached.realtimeCache);
      _isRealtimeCheckingDone = true;
    }
    _isLoadingDetail = false;
    _errorMessage = null;

    return true;
  }

  void _saveDetailCache(RouteDetailResponse detail) {
    _memoryCache[_cacheKey] = _RouteCardMemoryCacheEntry(
      detail: detail,
      detailFetchedAt: DateTime.now(),
    );
  }

  Future<void> _loadRouteDetail() async {
    if (_isWalkingOnlyRoute(widget.route)) {
      if (!mounted) return;
      setState(() {
        _routeDetail = _buildWalkingOnlyDetail(widget.route);
        _isLoadingDetail = false;
      });
      _saveDetailCache(_routeDetail!);
      return;
    }

    try {
      final detail = await _routeApiService.searchRouteDetail(
        start: widget.startLocation,
        destination: widget.destinationLocation,
        pathIndex: widget.route.pathIndex,
      );

      if (!mounted) return;

      if (!mounted) return;

      // [Optimization] 목록 화면에서는 고정밀 좌표(DetailedSegments) 로딩이 필요 없으므로 생략합니다.
      // 실제 내비게이션 시작 시점에만 좌표를 로드함으로써 수십 건의 불필요한 Mapping API 호출을 제거합니다.
      final updatedDetail = detail;

      setState(() {
        _routeDetail = updatedDetail;
        _isLoadingDetail = false;
        _errorMessage = null;
      });

      _saveDetailCache(updatedDetail);
      // 상세 정보를 불러온 직후 실시간 정보를 한 번 가져오고 루프 시작
      _fetchSegmentRealtime();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingDetail = false;
        _errorMessage = '상세 정보 로드 실패';
      });
    }
  }

  Future<void> _fetchSegmentRealtime() async {
    if (_routeDetail == null) return;

    final segments = _routeDetail!.segments;
    final Map<int, RealtimePanelData> fetchedResults = {};
    final fetchFutures = <Future<void>>[];

    for (var i = 0; i < segments.length; i++) {
      final s = segments[i];
      if (s.trafficType != 1 && s.trafficType != 2) continue;

      final index = i;
      fetchFutures.add(() async {
        try {
          RealtimePanelData? rt;
          if (s.trafficType == 1) {
            // 지하철
            final stationCandidates = RouteRealtimeAdapter.buildSubwayStationCandidates(s);
            if (stationCandidates.isNotEmpty) {
              for (final station in stationCandidates) {
                final fetched = await _routeApiService.searchSubwayArrival(station: station);
                if (fetched.isNotEmpty) {
                  rt = RouteRealtimeAdapter.buildSubwayFromArrival(
                    fetched,
                    targetStationNames: RouteRealtimeAdapter.buildFutureStationNames(s, station),
                  );
                  break;
                }
              }
            }
          } else if (s.trafficType == 2) {
            // 버스
            final stationId = s.stationId?.toString();
            if (stationId != null && stationId.isNotEmpty) {
              final arrivals = await _routeApiService.searchBusArrival(
                stationId: stationId,
                localStationId: s.localStationId,
                localRouteId: s.busLocalId,
              );
              rt = RouteRealtimeAdapter.buildBus(arrivals, laneName: s.laneName);
            }
          }

          if (rt != null) {
            fetchedResults[index] = rt;
          }
        } catch (_) {
          // 에러 발생 시 rt는 null로 남음
        }
      }());
    }

    if (fetchFutures.isNotEmpty) {
      await Future.wait(fetchFutures);
    }

    if (!mounted) return;

    setState(() {
      _segmentRealtime.addAll(fetchedResults);
      _isRealtimeCheckingDone = true;
    });

    // 30초마다 갱신 타이머 시작
    if (_realtimeRefreshTimer == null && mounted) {
      _realtimeRefreshTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
        _fetchSegmentRealtime();
      });
    }
  }

  bool _isWalkingOnlyRoute(RoutePathSummary route) {
    if (route.pathIndex < 0) {
      return true;
    }
    return route.segments.isNotEmpty &&
        route.segments.every((segment) => segment.trafficType == 3);
  }

  RouteDetailResponse _buildWalkingOnlyDetail(RoutePathSummary route) {
    final segments = route.segments
        .map(
          (segment) => RouteSegmentDetail(
            trafficType: segment.trafficType,
            sectionTime: segment.sectionTime,
            distance: segment.distance,
            stations: const [],
            startName: segment.startName,
            endName: segment.endName,
            laneName: segment.laneName,
          ),
        )
        .toList();

    return RouteDetailResponse(
      pathIndex: route.pathIndex,
      pathType: route.pathType,
      totalTime: route.totalTime,
      totalFare: route.totalFare,
      totalWalk: route.totalWalk,
      segments: segments,
    );
  }

  String _fareText(int value) {
    if (value == 0) return '요금 정보 없음';
    final numberText = value.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
    return '$numberText원';
  }

  String _formatTimeRange(int totalMinutes) {
    final now = DateTime.now();
    final arrival = now.add(Duration(minutes: totalMinutes));

    String formatTime(DateTime time) {
      final period = time.hour < 12 ? '오전' : '오후';
      final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
      final minute = time.minute.toString().padLeft(2, '0');
      return '$period $hour:$minute';
    }

    return '${formatTime(now)} - ${formatTime(arrival)}';
  }


  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final totalTime = _routeDetail?.totalTime ?? route.totalTime;
    final totalFare = _routeDetail?.totalFare ?? route.totalFare;
    final segments =
        _routeDetail?.segments ??
        route.segments
            .map(
              (s) => RouteSegmentDetail(
                trafficType: s.trafficType,
                sectionTime: s.sectionTime,
                distance: s.distance,
                stations: const [],
                startName: s.startName,
                endName: s.endName,
                laneName: s.laneName,
              ),
            )
            .toList();



    return GestureDetector(
      onTap: () {
        Navigator.pushNamed(
          context,
          Routes.routeDetail,
          arguments: RouteDetailArguments(
            start: widget.startLocation,
            destination: widget.destinationLocation,
            selectedRoute: route,
          ),
        );
      },
      child: Container(
        decoration: AppDecorations.cardElevated(radius: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header Part
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          gradient: route.pathType == 1
                              ? AppGradients.violet
                              : route.pathType == 2
                                  ? AppGradients.emerald
                                  : AppGradients.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          widget.label,
                          style: AppTextStyles.body13Bold.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            _formatTimeRange(totalTime),
                            style: AppTextStyles.muted14.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.muted,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _fareText(totalFare),
                            style: AppTextStyles.muted14.copyWith(
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        totalTime >= 60
                          ? '${totalTime ~/ 60}시간 ${totalTime % 60}분'
                          : '$totalTime분',
                        style: AppTextStyles.title28Bold,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Horizontal Timeline Bar
                  if (segments.isNotEmpty && totalTime > 0)
                    _buildHorizontalTimeline(segments, totalTime),
                ],
              ),
            ),

            Divider(height: 1, thickness: 1, color: AppColors.divider),

            // Vertical Segments
            if (_isLoadingDetail)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_errorMessage != null)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: Text(_errorMessage!, style: AppTextStyles.muted13),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < segments.length; i++)
                      _buildCompactSegment(
                        i,
                        segments[i],
                        i == segments.length - 1,
                      ),
                  ],
                ),
              ),

            // Start AR Navigation Button
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: _isStartingGuidance
                      ? null
                      : AppGradients.primary,
                  color: _isStartingGuidance ? AppColors.mutedLight : null,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: _isStartingGuidance
                      ? []
                      : [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.3),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                        ],
                ),
                child: ElevatedButton.icon(
                  onPressed: _isStartingGuidance
                      ? null
                      : () async {
                          setState(() => _isStartingGuidance = true);
                          try {
                            final routeManager = RouteManager.instance;

                            // 상세 정보가 없거나 pathPoints가 비어있으면 재로딩 (AR 안내 시작과 동일)
                            var routeDetail = _routeDetail;
                            if (routeDetail == null || routeDetail.segments.any(
                              (s) => s.pathPoints == null || s.pathPoints!.isEmpty,
                            )) {
                              await _loadRouteDetail();
                              if (!mounted) return;
                              routeDetail = _routeDetail;

                              // 고정밀 좌표 로딩 (route_detail_screen의 _loadRouteMappingPaths와 동일)
                              if (routeDetail != null) {
                                final loader = RouteMappingLoader(api: _routeApiService);
                                try {
                                  final updatedSegments = await loader.loadDetailedSegments(
                                    routeDetail,
                                    start: widget.startLocation,
                                    destination: widget.destinationLocation,
                                  );
                                  if (mounted) {
                                    routeDetail = routeDetail.copyWith(segments: updatedSegments);
                                    setState(() { _routeDetail = routeDetail; });
                                  }
                                } catch (e) {
                                  debugPrint('[RouteSelection] loadDetailedSegments 에러: $e');
                                }
                              }
                            }

                            if (routeDetail != null && routeDetail.segments.isNotEmpty) {
                              final steps = RouteMappingAdapter.buildRouteSteps(
                                routeDetail.segments,
                                destinationName: widget.destinationLocation.name,
                              );
                              routeManager.startJourney(steps, routeDetail.segments, replace: false);
                            } else {
                              // 상세 정보가 없는 경우 fallback
                              final dest = widget.destinationLocation;
                              if (dest.lat != null && dest.lng != null) {
                                routeManager.startRoute([
                                  RouteStep(
                                    type: TransportType.walk,
                                    stepType: StepType.arOutdoor,
                                    title: dest.name,
                                    position: LatLng(dest.lat!, dest.lng!),
                                  ),
                                  RouteStep(
                                    type: TransportType.walk,
                                    stepType: StepType.destination,
                                    title: dest.name,
                                    position: LatLng(dest.lat!, dest.lng!),
                                  ),
                                ], replace: false);
                              }
                            }
                          } finally {
                            if (mounted) setState(() => _isStartingGuidance = false);
                          }
                        },
                  icon: const Icon(Icons.directions_bus, size: 22, color: Colors.white),
                  label: const Text('바로 안내시작', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    disabledBackgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHorizontalTimeline(
    List<RouteSegmentDetail> segments,
    int totalTime,
  ) {
    return SizedBox(
      height: 40,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            alignment: Alignment.center,
            children: [
              // Background connection line
              Positioned(
                left: 14,
                right: 14,
                child: Container(
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),

              // Segments (Lines and circles)
              Row(
                children: segments.map((segment) {
                  final flex = ((segment.sectionTime / totalTime * 100) + 15)
                      .clamp(15, 100)
                      .toInt();

                  final labelText = '${segment.sectionTime}분';
                  final color = RouteColors.getColor(
                    segment.trafficType,
                    segment.laneName ?? segment.startName,
                  );

                  return Expanded(
                    flex: flex,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        // The colored line for this segment
                        Container(
                          height: 5,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        // The circle node
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: color, width: 2.5),
                            boxShadow: [
                              BoxShadow(
                                color: color.withValues(alpha: 0.25),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                          child: Center(
                            child: Icon(
                              RouteColors.getIcon(segment.trafficType),
                              size: 16,
                              color: color,
                            ),
                          ),
                        ),
                        // The time text below the circle
                        Positioned(
                          bottom: -18,
                          child: Text(
                            labelText,
                            style: TextStyle(
                              color: color,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.visible,
                            softWrap: false,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCompactSegment(
    int index,
    RouteSegmentDetail segment,
    bool isLast,
  ) {
    // Hide walk segments completely in the details list
    if (segment.trafficType == 3) {
      return const SizedBox.shrink();
    }

    final color = RouteColors.getColor(
      segment.trafficType,
      segment.laneName ?? segment.startName,
    );
    
    // Vertical Bar text (Line name or Bus type)
    final barText = segment.trafficType == 1 
      ? TransitLabels.extractSubwayLineName(segment.laneName)
      : TransitLabels.extractServiceType(segment.trafficType, segment.laneName);

    final rt = _segmentRealtime[index];

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left: Vertical Bar Area
          SizedBox(
            width: 54,
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    RouteColors.getIcon(segment.trafficType),
                    size: 20,
                    color: Colors.white,
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 4,
                          color: color,
                        ),
                        if (barText.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                            color: Colors.white,
                            child: Text(
                              barText,
                              style: TextStyle(
                                color: color,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                height: 1.1,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Right: Content Area
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Station A => Station B Direction (Split into 2 lines)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${segment.startName ?? "?"} ⇨',
                              style: AppTextStyles.title16Bold.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              segment.endName ?? "?",
                              style: AppTextStyles.title16Bold.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${segment.sectionTime}분',
                        style: AppTextStyles.muted14.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  

                  // Real-time Arrival Information
                  if (rt != null && rt.details.isNotEmpty) ...[
                    for (var detailStr in rt.details.take(2))
                      _buildRealtimeText(segment.trafficType, detailStr, color),
                  ] else if (_isLoadingDetail) ...[
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRealtimeText(int trafficType, String detailStr, Color color) {
    // detailStr formats:
    // Subway: "n분 / n정거장 전 / ..."
    // Bus: "route@@status@@congestion"

    String displayStr = '';
    Widget? customWidget;

    if (trafficType == 1) {
      // Subway
      final parts = detailStr.split(' / ');
      if (parts.length >= 2) {
        displayStr = '${parts[0]} · ${parts[1]}';
      } else {
        displayStr = detailStr;
      }

      final isHighlight = displayStr.contains('곧 도착') || 
                          displayStr.contains('도착') || 
                          displayStr.contains('진입') || 
                          displayStr.contains('당역');

      customWidget = Text(
        displayStr,
        style: AppTextStyles.muted13.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: isHighlight ? const Color(0xFFD64545) : const Color(0xFF1A1A2E),
        ),
      );
    } else if (trafficType == 2) {
      // Bus
      final parts = detailStr.split('@@');
      if (parts.length >= 2) {
        String routeAndPlate = parts[0].trim();
        String status = parts[1].trim();
        String congestion = parts.length > 2 ? parts[2].trim() : '';

        // status 포맷 정리
        status = status.replaceAll('정거장 ', '정거장 · ');
        status = status.replaceAll('분전', '분');
        if (status.endsWith('전')) {
          status = status.substring(0, status.length - 1).trim();
        }

        final isHighlight = status.contains('곧 도착') || 
                            status.contains('도착') || 
                            status.contains('진입') || 
                            status.contains('도로') || // '도로상' 상황 등
                            status.contains('1정거장') ||
                            (status.contains('분') && int.tryParse(status.split('분')[0]) != null && int.parse(status.split('분')[0]) <= 2);

        customWidget = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                routeAndPlate.replaceAll(' ', ''),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              status,
              style: AppTextStyles.muted13.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isHighlight ? const Color(0xFFD64545) : const Color(0xFF1A1A2E),
              ),
            ),
            if (congestion.isNotEmpty) ...[
              const SizedBox(width: 8),
              (() {
                final isLow = congestion.contains('여유');
                final isMid = congestion.contains('보통');
                final isHigh = congestion.contains('혼잡');

                final bgColor = isLow 
                    ? const Color(0xFFE6F4EA) 
                    : (isMid ? const Color(0xFFE8F0FE) : (isHigh ? const Color(0xFFFCE8E6) : const Color(0xFFF0F2F5)));
                final textColor = isLow 
                    ? const Color(0xFF1E8E3E) 
                    : (isMid ? const Color(0xFF1A73E8) : (isHigh ? const Color(0xFFD93025) : const Color(0xFF6B7280)));

                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    congestion,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                );
              })(),
            ],
          ],
        );
      } else {
        displayStr = detailStr;
      }
    }

    if (customWidget != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: customWidget,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        displayStr,
        style: AppTextStyles.muted13.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _EnrichedPath {
  final RoutePathSummary path;
  final double score;

  _EnrichedPath(this.path, this.score);
}
