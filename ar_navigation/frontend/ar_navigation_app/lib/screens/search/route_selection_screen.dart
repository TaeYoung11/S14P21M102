import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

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
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low, // 상세 경로 검색 시 다시 고정확도로 가져올 것이므로 여기선 저전력/저정밀도
          timeLimit: Duration(seconds: 3),
        ),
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
        setState(() {
          _routeErrorMessage = '실시간 정보를 분석하여 최적의 경로를 추천하고 있습니다...';
          _isLoadingRoutes = true;
        });
        
        final enrichedPaths = await _enrichRoutesWithRealtime(filteredPaths);
        
        setState(() {
          _routes = enrichedPaths;
          _isLoadingRoutes = false;
          _sortMode = _SortMode.none;
          _isApplyingSort = false;
          _sortRevision++;
          _routeErrorMessage = null;
        });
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
    // 상위 N개 경로에 대해 상세 정보를 fetch하고 첫 환승 수단의 실시간 도착 정보를 확인한다.
    final topPaths = paths.take(6).toList();
    final remainingPaths = paths.skip(6).toList();
    
    final List<_EnrichedPath> enriched = [];
    
    await Future.wait(topPaths.map((path) async {
      try {
        // 1. 상세 정보 로드
        final detail = await _routeApiService.searchRouteDetail(
          start: _startLocation!,
          destination: _destinationLocation!,
          pathIndex: path.pathIndex,
        );

        // Mapping loader를 통해 정확한 좌표와 ID 보완
        final loader = RouteMappingLoader();
        final detailedSegments = await loader.loadDetailedSegments(
          detail,
          start: _startLocation!,
          destination: _destinationLocation!,
        );
        
        final updatedDetail = detail.copyWith(segments: detailedSegments);
        
        // 2. 첫 번째 대중교통 세그먼트 찾기
        int? firstTransitIdx;
        for (var i = 0; i < updatedDetail.segments.length; i++) {
          final s = updatedDetail.segments[i];
          if (s.trafficType == 1 || s.trafficType == 2) {
            firstTransitIdx = i;
            break;
          }
        }

        RealtimePanelData? realtime;
        double penalty = 0;

        if (firstTransitIdx != null) {
          realtime = await _fetchRealtimeForEnrichment(updatedDetail.segments[firstTransitIdx]);
          
          if (realtime != null) {
            if (realtime.minutes != null) {
              // 대기 시간이 8분 이상이면 지연으로 간주하여 패널티 부여
              if (realtime.minutes! > 8) {
                penalty += (realtime.minutes! - 8) * 0.8;
              }
            } else if (realtime.message != null) {
              final msg = realtime.message!;
              if (msg.contains('곧 도착') || msg.contains('도착')) {
                penalty -= 2; // 도착 중이면 가산점
              } else if (msg.contains('종료') || msg.contains('차고지') || msg.contains('운행없음')) {
                penalty += 120; // 운행 종료 시 매우 큰 패널티
              }
            } else if (realtime.headline.isEmpty && (realtime.message == null || realtime.message!.isEmpty)) {
              // 실시간 정보가 아예 없는 경우 (막차 이후 등)
              penalty += 15;
            }
          }
        } else {
          // 대중교통 수단이 아예 없는 도보 경로는 그대로 두거나 약간의 가산점
          penalty -= 1;
        }

        // 3. 메모리 캐시 저장 (DetailedRouteCard에서 즉시 사용)
        final cacheKey = DetailedRouteCard.buildCacheKey(
          pathIndex: path.pathIndex,
          start: _startLocation!,
          destination: _destinationLocation!,
        );
        
        // DetailedRouteCard._memoryCache는 static이라 직접 접근 가능
        _DetailedRouteCardState._memoryCache[cacheKey] = _RouteCardMemoryCacheEntry(
          detail: updatedDetail,
          detailFetchedAt: DateTime.now(),
          realtimePanels: realtime != null ? {firstTransitIdx!: realtime} : const {},
          realtimeFetchedAt: realtime != null ? DateTime.now() : null,
        );

        enriched.add(_EnrichedPath(path, path.totalTime.toDouble() + penalty));
      } catch (e) {
        enriched.add(_EnrichedPath(path, path.totalTime.toDouble() + 5));
      }
    }));

    // 나머지 경로들 추가
    for (final p in remainingPaths) {
      enriched.add(_EnrichedPath(p, p.totalTime.toDouble() + 10)); // 상세 분석 못한 것들은 살짝 하위로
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
            return RouteRealtimeAdapter.buildSubwayFromArrival(fetched);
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
      recentSearches: _recentPlaceSearches,
    );

    if (!mounted || result == null) {
      if (mounted) setState(() => _isSearchingPlace = false);
      return;
    }

    if (result.type == PlaceSearchDialogResultType.myLocation) {
      // "내 위치" 선택 시 반응성을 위해 마지막 위치를 먼저 시도
      try {
        final lastPos = await Geolocator.getLastKnownPosition();
        if (lastPos != null) {
          final location = RouteLocation(
            name: '현재 위치',
            lat: lastPos.latitude,
            lng: lastPos.longitude,
          );
          if (mounted) {
            setState(() {
              if (isStart) {
                _startController.text = location.name;
                _startLocation = location;
              } else {
                _destinationController.text = location.name;
                _destinationLocation = location;
              }
            });
          }
        } else {
          // 마지막 위치가 없으면 텍스트라도 먼저 바꿈
          if (mounted) {
            setState(() {
              if (isStart) {
                _startController.text = '현재 위치';
              } else {
                _destinationController.text = '현재 위치';
              }
            });
          }
        }

        // 백그라운드에서 정확한 최신 위치 정보를 가져와 갱신
        Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
        ).then((pos) {
          if (!mounted) return;
          final updatedLocation = RouteLocation(
            name: '현재 위치',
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
            _showRouteList = false;
          });
        }).catchError((_) {
          if (mounted) _showSnackBar('현재 위치를 가져올 수 없습니다.');
        });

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
      appBar: AppBar(
        title: const Text('경로 선택', style: AppTextStyles.title16Bold),
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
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
                    child: ElevatedButton(
                      onPressed: _isLoadingRoutes ? null : _onSearchPressed,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        _isLoadingRoutes ? '경로 불러오는 중...' : '경로 찾기',
                        style: AppTextStyles.body15Bold,
                      ),
                    ),
                  ),
                  if (_showRouteList && _routes.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildSortBar(),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        // 사용자 요청에 따라 임시 안내 종료 기능 추가
                        setState(() {
                          _showRouteList = false;
                          _routes = const [];
                          _sortMode = _SortMode.none;
                        });
                        BackgroundNavigationService.stop();
                      },
                      icon: const Icon(Icons.stop_circle_outlined, size: 16),
                      label: const Text(
                        '임시 안내 종료',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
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
        child: Text(
          '출발지와 목적지를 입력하고 경로를 찾아보세요.',
          style: AppTextStyles.muted13,
          textAlign: TextAlign.center,
        ),
      );
    }

    if (_isLoadingRoutes) {
      return const Center(
        key: ValueKey('route-loading'),
        child: CircularProgressIndicator(),
      );
    }

    if (_isApplyingSort) {
      return Center(
        key: ValueKey('route-sort-loading-$_sortRevision'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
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
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            _routeErrorMessage!,
            style: AppTextStyles.muted13,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (_routes.isEmpty) {
      return Center(
        key: const ValueKey('route-none'),
        child: Text(
          '추천 가능한 경로가 없습니다.',
          style: AppTextStyles.muted13,
          textAlign: TextAlign.center,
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(18),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Start section
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _onSearchPlacePressed(isStart: true),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFF34A853),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      startText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: hasStart
                            ? Colors.black87
                            : const Color(0xFF9E9E9E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Arrow divider
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.arrow_forward_rounded,
              size: 16,
              color: Colors.black38,
            ),
          ),
          // Destination section
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _onSearchPlacePressed(isStart: false),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEA4335),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      destText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: hasDest
                            ? Colors.black87
                            : const Color(0xFF9E9E9E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Clear button (shown when either field is set)
          if (hasStart || hasDest)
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
                });
              },
              child: const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: Colors.black45,
                ),
              ),
            ),
        ],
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
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(minHeight: 2.5),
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
          borderRadius: BorderRadius.circular(22),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? AppColors.primaryBlue : Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: selected
                    ? AppColors.primaryBlue
                    : const Color(0xFFD0D0D0),
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: AppColors.primaryBlue.withAlpha(40),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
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
                    size: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 3),
                ],
                Icon(
                  icon,
                  size: 14,
                  color: selected ? Colors.white : Colors.black54,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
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
  const _RouteCardMemoryCacheEntry({
    required this.detail,
    required this.detailFetchedAt,
    required this.realtimePanels,
    this.realtimeFetchedAt,
  });

  final RouteDetailResponse detail;
  final DateTime detailFetchedAt;
  final DateTime? realtimeFetchedAt;
  final Map<int, RealtimePanelData> realtimePanels;
}

class _DetailedRouteCardState extends State<DetailedRouteCard> {
  final RouteApiService _routeApiService = RouteApiService();
  static const bool _preloadDetailInList = true;
  static final Map<String, _RouteCardMemoryCacheEntry> _memoryCache =
      <String, _RouteCardMemoryCacheEntry>{};
  static const Duration _detailCacheTtl = Duration(minutes: 10);
  static const Duration _realtimeCacheTtl = Duration(seconds: 30);

  bool _isLoadingDetail = true;
  bool _isStartingGuidance = false;
  String? _errorMessage;
  RouteDetailResponse? _routeDetail;

  final Map<int, RealtimePanelData> _realtimePanels = {};
  final Set<int> _loadingRealtimeSegments = {};

  @override
  void initState() {
    super.initState();
    if (!_preloadDetailInList) {
      _isLoadingDetail = false;
      return;
    }

    final restored = _restoreFromMemoryCache();
    if (!restored) {
      _loadRouteDetail();
    }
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
    _isLoadingDetail = false;
    _errorMessage = null;
    _realtimePanels
      ..clear()
      ..addAll(cached.realtimePanels);

    if (cached.realtimeFetchedAt != null &&
        now.difference(cached.realtimeFetchedAt!) <= _realtimeCacheTtl) {
      return true;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _routeDetail == null) {
        return;
      }
      _loadRealtimeForDetail(_routeDetail!);
    });

    return true;
  }

  void _saveDetailCache(RouteDetailResponse detail) {
    final existing = _memoryCache[_cacheKey];
    _memoryCache[_cacheKey] = _RouteCardMemoryCacheEntry(
      detail: detail,
      detailFetchedAt: DateTime.now(),
      realtimeFetchedAt: existing?.realtimeFetchedAt,
      realtimePanels: existing?.realtimePanels ?? const {},
    );
  }

  void _saveRealtimeCache() {
    final detail = _routeDetail;
    if (detail == null) {
      return;
    }

    final existing = _memoryCache[_cacheKey];
    _memoryCache[_cacheKey] = _RouteCardMemoryCacheEntry(
      detail: detail,
      detailFetchedAt: existing?.detailFetchedAt ?? DateTime.now(),
      realtimeFetchedAt: DateTime.now(),
      realtimePanels: Map<int, RealtimePanelData>.from(_realtimePanels),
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

      // 고정밀 좌표 정보가 포함된 세그먼트 리스트 로드 (Detail Screen과 동일하게)
      final loader = RouteMappingLoader();
      final detailedSegments = await loader.loadDetailedSegments(
        detail,
        start: widget.startLocation,
        destination: widget.destinationLocation,
      );

      final updatedDetail = RouteDetailResponse(
        pathIndex: detail.pathIndex,
        pathType: detail.pathType,
        totalTime: detail.totalTime,
        totalFare: detail.totalFare,
        totalWalk: detail.totalWalk,
        segments: detailedSegments,
      );

      setState(() {
        _routeDetail = updatedDetail;
        _isLoadingDetail = false;
      });

      _saveDetailCache(updatedDetail);
      _loadRealtimeForDetail(updatedDetail);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingDetail = false;
        _errorMessage = '상세 정보 로드 실패';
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

  Future<void> _loadRealtimeForDetail(RouteDetailResponse detail) async {
    for (var index = 0; index < detail.segments.length; index++) {
      final segment = detail.segments[index];
      if (segment.trafficType != 1 && segment.trafficType != 2) {
        continue;
      }
      _loadRealtimeForSegment(index, segment);
    }
  }

  Future<void> _loadRealtimeForSegment(
    int index,
    RouteSegmentDetail segment,
  ) async {
    setState(() {
      _loadingRealtimeSegments.add(index);
    });

    try {
      RealtimePanelData data;
      if (segment.trafficType == 1) {
        // Subway
        final stationCandidates =
            RouteRealtimeAdapter.buildSubwayStationCandidates(segment);
        if (stationCandidates.isEmpty) {
          data = const RealtimePanelData.empty();
        } else {
          List<Map<String, dynamic>> arrivals = const [];
          String selectedStation = stationCandidates.first;
          for (final station in stationCandidates) {
            try {
              final fetched = await _routeApiService.searchSubwayArrival(
                station: station,
              );
              if (fetched.isNotEmpty) {
                arrivals = fetched;
                selectedStation = station;
                break;
              }
            } catch (_) {}
          }

          if (arrivals.isNotEmpty) {
            data = RouteRealtimeAdapter.buildSubwayFromArrival(arrivals);
          } else {
            final lineCandidates =
                RouteRealtimeAdapter.buildSubwayLineCandidates(
                  segment.laneName,
                );
            if (lineCandidates.isEmpty) {
              data = const RealtimePanelData.empty();
            } else {
              List<Map<String, dynamic>> locations = const [];
              String selectedLine = lineCandidates.first;
              for (final line in lineCandidates) {
                try {
                  final fetched = await _routeApiService.searchSubwayLocation(
                    line: line,
                  );
                  if (fetched.isNotEmpty) {
                    locations = fetched;
                    selectedLine = line;
                    break;
                  }
                } catch (_) {}
              }
              data = RouteRealtimeAdapter.buildSubwayFromLocations(
                locations,
                stationCandidates: stationCandidates,
                lineName: selectedLine,
                selectedStation: selectedStation,
              );
            }
          }
        }
      } else {
        // Bus
        final stationCandidates = _buildBusStationCandidates(segment);
        final fallbackLocalStationId = _resolveLocalStationId(segment);
        final localRouteId = _resolveLocalRouteId(segment);
        if (stationCandidates.isEmpty) {
          data = const RealtimePanelData.empty();
        } else {
          data = const RealtimePanelData.empty();
          for (final candidate in stationCandidates) {
            final arrivals = await _routeApiService.searchBusArrival(
              stationId: candidate.key,
              localStationId: candidate.value ?? fallbackLocalStationId,
              localRouteId: localRouteId,
            );
            final panel = RouteRealtimeAdapter.buildBus(
              arrivals,
              laneName: segment.laneName,
            );
            if (panel.headline.isNotEmpty || panel.message != null) {
              data = panel;
              break;
            }
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _realtimePanels[index] = data;
      });
      _saveRealtimeCache();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _realtimePanels[index] = const RealtimePanelData.empty();
      });
      _saveRealtimeCache();
    } finally {
      if (mounted) {
        setState(() {
          _loadingRealtimeSegments.remove(index);
        });
      }
    }
  }

  String? _resolveLocalStationId(RouteSegmentDetail segment) {
    final fromSegment = segment.localStationId?.trim();
    if (fromSegment != null && fromSegment.isNotEmpty) {
      return fromSegment;
    }

    final normalizedStart = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );
    for (final station in segment.stations) {
      if (RouteRealtimeAdapter.normalizeStationName(station.name) !=
          normalizedStart) {
        continue;
      }
      final candidate = station.localStationId?.trim();
      if (candidate != null && candidate.isNotEmpty) {
        return candidate;
      }
    }

    for (final station in segment.stations) {
      final candidate = station.localStationId?.trim();
      if (candidate != null && candidate.isNotEmpty) {
        return candidate;
      }
    }

    return null;
  }

  List<MapEntry<String, String?>> _buildBusStationCandidates(
    RouteSegmentDetail segment,
  ) {
    final candidates = <MapEntry<String, String?>>[];
    final seen = <String>{};

    void addCandidate(int? stationId, String? localStationId) {
      if (stationId == null) {
        return;
      }
      final stationValue = stationId.toString().trim();
      if (stationValue.isEmpty) {
        return;
      }
      final localValue = localStationId?.trim();
      final dedupeKey = '$stationValue|${localValue ?? ''}';
      if (!seen.add(dedupeKey)) {
        return;
      }
      candidates.add(MapEntry(stationValue, localValue));
    }

    final normalizedStart = RouteRealtimeAdapter.normalizeStationName(
      segment.startName,
    );
    for (final station in segment.stations) {
      if (RouteRealtimeAdapter.normalizeStationName(station.name) !=
          normalizedStart) {
        continue;
      }
      addCandidate(station.stationId, station.localStationId);
    }

    addCandidate(segment.stationId, segment.localStationId);

    for (final station in segment.stations) {
      addCandidate(station.stationId, station.localStationId);
    }

    return candidates;
  }

  String? _resolveLocalRouteId(RouteSegmentDetail segment) {
    final candidate = segment.busLocalId?.trim();
    if (candidate == null || candidate.isEmpty) {
      return null;
    }
    return candidate;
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

  String _segmentModeLabel(int trafficType, String? laneName) {
    return TransitLabels.buildModeLabel(trafficType, laneName);
  }

  bool _shouldShowLaneName(String modeLabel, String? laneName) {
    return TransitLabels.shouldShowLaneName(modeLabel, laneName);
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
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha((0.04 * 255).round()),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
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
                      Text(
                        widget.label,
                        style: AppTextStyles.body13Bold.copyWith(
                          color: AppColors.primaryBlue,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        _formatTimeRange(totalTime),
                        style: AppTextStyles.body15Bold.copyWith(
                          color: Colors.black87,
                        ),
                      ),
                      Text(
                        _fareText(totalFare),
                        style: AppTextStyles.body15Bold.copyWith(
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        '$totalTime분',
                        style: AppTextStyles.title20Bold.copyWith(fontSize: 32),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Horizontal Timeline Bar
                  if (segments.isNotEmpty && totalTime > 0)
                    _buildHorizontalTimeline(segments, totalTime),
                ],
              ),
            ),

            const Divider(height: 1, thickness: 1, color: Color(0xFFF0F0F0)),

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
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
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
              child: OutlinedButton.icon(
                onPressed: _isStartingGuidance
                    ? null
                    : () async {
                        final routeManager = RouteManager.instance;

                        if (_routeDetail == null) {
                          setState(() => _isStartingGuidance = true);
                          try {
                            await _loadRouteDetail();
                          } finally {
                            if (mounted) setState(() => _isStartingGuidance = false);
                          }
                        }

                        final routeDetail = _routeDetail;
                        if (routeDetail != null && routeDetail.segments.isNotEmpty) {
                          final steps = RouteMappingAdapter.buildRouteSteps(
                            routeDetail.segments,
                            destinationName: widget.destinationLocation.name,
                          );
                          routeManager.startJourney(steps, routeDetail.segments, replace: false);
                          return;
                        }

                  // 상세 정보가 없는 경우(카드를 누르지 않았거나 로딩 중)엔 기존처럼 단일 도착지형으로 fallback.
                  // 다만 목적지 좌표는 widget.destinationLocation에 이미 있으므로 이를 활용.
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
                    return;
                  }

                  if (context.mounted) {
                    Navigator.pushNamed(
                      context,
                      Routes.outdoorAr,
                      arguments: widget.destinationLocation.name,
                    );
                  }
                },
                icon: const Icon(Icons.directions_bus, size: 20),
                label: const Text('바로 안내시작'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primaryBlue,
                  side: const BorderSide(color: Color(0xFFE0E0E0)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: AppTextStyles.body15Bold,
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
      height: 36, // Increased height for circles and text
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            alignment: Alignment.center,
            children: [
              // Background connection line
              Positioned(
                left: 12,
                right: 12,
                child: Container(height: 4, color: const Color(0xFFEAEAEA)),
              ),

              // Segments (Lines and circles)
              Row(
                children: segments.map((segment) {
                  // Give every segment at least 15 flex so that text and icon don't overflow completely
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
                          height: 4,
                          width: double.infinity,
                          color: color,
                        ),
                        // The circle node
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: color, width: 3),
                          ),
                          child: Center(
                            child: Icon(
                              RouteColors.getIcon(segment.trafficType),
                              size: 14,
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
                              fontSize: 10,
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

    final realtime = _realtimePanels[index];
    final isLoading = _loadingRealtimeSegments.contains(index);
    final color = RouteColors.getColor(
      segment.trafficType,
      segment.laneName ?? segment.startName,
    );
    final modeLabel = _segmentModeLabel(segment.trafficType, segment.laneName);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: segment.trafficType == 3 ? Colors.white : color,
                    shape: BoxShape.circle,
                    border: segment.trafficType == 3
                        ? Border.all(color: color, width: 2)
                        : null,
                  ),
                  child: Icon(
                    RouteColors.getIcon(segment.trafficType),
                    size: 12,
                    color: segment.trafficType == 3 ? color : Colors.white,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: segment.trafficType == 3
                          ? color.withAlpha((0.3 * 255).round())
                          : color,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (segment.trafficType != 3) ...[
                              Text(
                                modeLabel,
                                style: AppTextStyles.body15Bold.copyWith(
                                  color: color,
                                ),
                              ),
                              if (_shouldShowLaneName(
                                modeLabel,
                                segment.laneName,
                              )) ...[
                                const SizedBox(height: 2),
                                Text(
                                  segment.laneName!,
                                  style: AppTextStyles.muted13,
                                ),
                              ],
                              const SizedBox(height: 2),
                            ],
                            Text(
                              segment.startName ??
                                  (segment.trafficType == 3
                                      ? '도보 이동'
                                      : (segment.trafficType >= 4
                                            ? '기차 이용'
                                            : '경유지')),
                              style: AppTextStyles.body15Bold.copyWith(
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${segment.sectionTime}분',
                        style: AppTextStyles.muted13.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),

                  if (isLoading)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '실시간 정보 확인 중...',
                        style: AppTextStyles.muted13.copyWith(fontSize: 12),
                      ),
                    )
                  else if (realtime != null &&
                      (realtime.headline.isNotEmpty ||
                          realtime.message != null))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF0F0),
                              border: Border.all(
                                color: const Color(0xFFFFCDCD),
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              '실시간',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD64545),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(child: _buildRealtimeHeadlineList(realtime)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRealtimeHeadlineList(RealtimePanelData realtime) {
    if (realtime.details.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: realtime.details.map((detail) {
          final isSubwayDetail = detail.contains('정거장');
          final displayDetail = detail.replaceAll('@@', ' | ');
          
          return Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              displayDetail,
              style: AppTextStyles.body13Bold.copyWith(
                color: isSubwayDetail || detail.contains('분') || detail.contains('곧 도착') 
                    ? const Color(0xFFD64545) 
                    : Colors.black87,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }).toList(),
      );
    }

    if (realtime.minutes != null || realtime.stops != null) {
      return RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: AppTextStyles.body13Bold.copyWith(color: Colors.black87),
          children: [
            if (realtime.minutes != null)
              TextSpan(
                text: '${realtime.minutes}분',
                style: const TextStyle(color: Color(0xFFD64545)),
              ),
            if (realtime.minutes != null && realtime.stops != null)
              const TextSpan(text: ' '),
            if (realtime.stops != null)
              TextSpan(
                text: '${realtime.stops}정거장',
                style: const TextStyle(
                  color: Color(0xFF99A1AD),
                  fontWeight: FontWeight.normal,
                ),
              ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(
                text: ' · ${realtime.extraInfo}',
                style: const TextStyle(color: Colors.black87),
              ),
          ],
        ),
      );
    }

    if (realtime.message != null && realtime.message!.isNotEmpty) {
      return RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: AppTextStyles.body13Bold.copyWith(color: Colors.black87),
          children: [
            TextSpan(
              text: realtime.message!,
              style: const TextStyle(color: Color(0xFFD64545)),
            ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(
                text: ' · ${realtime.extraInfo}',
                style: const TextStyle(color: Colors.black87),
              ),
          ],
        ),
      );
    }

    return Text(
      realtime.headline,
      style: AppTextStyles.body13Bold.copyWith(color: const Color(0xFFD64545)),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _EnrichedPath {
  final RoutePathSummary path;
  final double score;

  _EnrichedPath(this.path, this.score);
}
