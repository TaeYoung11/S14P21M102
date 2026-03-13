import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../css_style.dart';
import '../../router.dart';
import '../home/map/kakao_map_html.dart';
import '../home/utils/address_formatter.dart';
import '../home/widgets/place_keyword_dialog.dart';
import '../home/widgets/place_selection_sheet.dart';
import 'models/route_api_models.dart';
import 'services/route_api_service.dart';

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

  @override
  void initState() {
    super.initState();
    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    _startController.text = widget.initialStart;
    _destinationController.text = widget.initialDestination;
    _startLocation = widget.initialStartLocation;
    _destinationLocation = widget.initialDestinationLocation;
    if (_supportsKakaoMap && _kakaoApiKey.isNotEmpty) {
      _initializeSearchWebMap();
    }
  }

  @override
  void dispose() {
    if (_searchResultCompleter != null &&
        !_searchResultCompleter!.isCompleted) {
      _searchResultCompleter!.complete(null);
    }
    _startController.dispose();
    _destinationController.dispose();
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
    _searchResultCompleter = completer;

    try {
      final encodedKeyword = jsonEncode(keyword.trim());
      await _searchWebViewController!.runJavaScript(
        'window.__searchPlace($encodedKeyword, "destination");',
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

      setState(() {
        _routes = response.paths;
        _isLoadingRoutes = false;
      });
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

  Future<void> _onSearchPlacePressed({required bool isStart}) async {
    // 키워드 입력 -> 후보 조회 -> 단일/다중 선택 -> 좌표 포함 위치 저장 순서로 처리한다.
    final keyword = await showPlaceKeywordDialog(
      context: context,
      title: isStart ? '출발지 검색' : '목적지 검색',
      hint: isStart ? '예: 강남역, 삼성역' : '예: 멀티캠퍼스, 코엑스',
    );

    if (!mounted || keyword == null || keyword.trim().isEmpty) {
      return;
    }

    final candidates = await _searchPlaceCandidates(keyword);
    if (!mounted) {
      return;
    }

    if (candidates.isEmpty) {
      _showSnackBar('검색 결과가 없습니다. 다른 키워드로 시도해 주세요.');
      return;
    }

    Map<String, String?>? selected;
    if (candidates.length == 1) {
      selected = candidates.first;
    } else {
      selected = await showPlaceSelectionSheet(
        context: context,
        target: isStart ? 'start' : 'destination',
        candidates: candidates,
      );
    }

    if (!mounted || selected == null) {
      return;
    }

    final location = RouteLocation.fromPlaceCandidate(selected);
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

  void _openRouteDetail(RoutePathSummary route) {
    if (_startLocation == null || _destinationLocation == null) {
      return;
    }

    Navigator.pushNamed(
      context,
      Routes.routeDetail,
      arguments: RouteDetailArguments(
        start: _startLocation!,
        destination: _destinationLocation!,
        selectedRoute: route,
      ),
    );
  }

  String _buildRouteLabel(RoutePathSummary route, int index) {
    // 첫 번째 경로는 백엔드 정렬 우선순위를 사용자 친화 라벨로 노출한다.
    if (index == 0) {
      return '혼잡도 추천';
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
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _buildLocationFields(),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isLoadingRoutes ? null : _onSearchPressed,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        _isLoadingRoutes ? '경로 불러오는 중...' : '경로 찾기',
                        style: AppTextStyles.body15Bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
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

    return ListView.separated(
      key: const ValueKey('route-list'),
      itemCount: _routes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final route = _routes[index];
        return RouteInfoCard(
          route: route,
          label: _buildRouteLabel(route, index),
          onTap: () => _openRouteDetail(route),
        );
      },
    );
  }

  Widget _buildLocationFields() {
    final startValue = _startController.text.trim().isEmpty
        ? '출발지를 검색하세요'
        : _startController.text.trim();
    final destinationValue = _destinationController.text.trim().isEmpty
        ? '목적지를 검색하세요'
        : _destinationController.text.trim();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppDecorations.card(),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(
                width: 52,
                child: Text('출발지', style: AppTextStyles.body13Bold),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _RouteSearchBar(
                  value: startValue,
                  onTap: () => _onSearchPlacePressed(isStart: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const SizedBox(
                width: 52,
                child: Text('목적지', style: AppTextStyles.body13Bold),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _RouteSearchBar(
                  value: destinationValue,
                  onTap: () => _onSearchPlacePressed(isStart: false),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RouteSearchBar extends StatelessWidget {
  const _RouteSearchBar({required this.value, required this.onTap});

  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFE9E9E9),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          height: 39,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              const Icon(Icons.search_rounded, size: 21, color: Colors.black87),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF646464),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RouteInfoCard extends StatelessWidget {
  const RouteInfoCard({
    super.key,
    required this.route,
    required this.label,
    required this.onTap,
  });

  final RoutePathSummary route;
  final String label;
  final VoidCallback onTap;

  String _fareText(int value) {
    final numberText = value.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => ',',
    );
    return '$numberText원';
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F8F5),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: AppTextStyles.body13Bold.copyWith(
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${route.totalTime}분',
                  style: AppTextStyles.title20Bold.copyWith(fontSize: 28),
                ),
                Text(
                  _fareText(route.totalFare),
                  style: AppTextStyles.body15Bold,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(Icons.directions_bus, size: 18),
                      const SizedBox(width: 4),
                      Text(
                        '${route.busCount}',
                        style: AppTextStyles.body13Bold,
                      ),
                      const SizedBox(width: 14),
                      const Icon(Icons.subway, size: 18),
                      const SizedBox(width: 4),
                      Text(
                        '${route.subwayCount}',
                        style: AppTextStyles.body13Bold,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '총 환승 횟수: ${route.transferCount}회',
                          style: AppTextStyles.muted13,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
