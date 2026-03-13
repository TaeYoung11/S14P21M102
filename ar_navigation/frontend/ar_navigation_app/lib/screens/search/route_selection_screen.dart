import 'dart:convert';
import 'dart:async';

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

/// 경로 선택 화면으로 전달되는 인자 클래스
class RouteSelectionArguments {
  const RouteSelectionArguments({
    this.initialStart = '',
    this.initialDestination = '',
  });

  final String initialStart;
  final String initialDestination;
}

/// 단일 경로 정보를 담는 데이터 모델
class RouteInfo {
  const RouteInfo({
    required this.totalFare,
    required this.duration,
    required this.transferCount,
    required this.busCount,
    required this.subwayCount,
    required this.label,
  });

  final int totalFare;
  final String duration;
  final int transferCount;
  final int busCount;
  final int subwayCount;
  final String label;
}

/// 출발지와 목적지 간의 다양한 경로 리스트를 보여주는 화면
class RouteSelectionScreen extends StatefulWidget {
  const RouteSelectionScreen({
    super.key,
    this.initialStart = '',
    this.initialDestination = '',
  });

  final String initialStart;
  final String initialDestination;

  @override
  State<RouteSelectionScreen> createState() => _RouteSelectionScreenState();
}

class _RouteSelectionScreenState extends State<RouteSelectionScreen> {
  static const double _fallbackLat = 37.499907;
  static const double _fallbackLng = 127.030719;

  final TextEditingController _startController = TextEditingController();
  final TextEditingController _destinationController = TextEditingController();
  final bool _supportsKakaoMap = !kIsWeb;

  WebViewController? _searchWebViewController;
  Completer<List<Map<String, String?>>?>? _searchResultCompleter;
  bool _isSearchMapReady = false;
  late final String _kakaoApiKey;

  bool _showRouteList = false;

  /// 서버 연동 전 테스트용 더미 데이터
  final List<RouteInfo> _dummyRoutes = const [
    RouteInfo(
      totalFare: 1250,
      duration: '25분',
      transferCount: 1,
      busCount: 1,
      subwayCount: 0,
      label: '최단 시간',
    ),
    RouteInfo(
      totalFare: 1150,
      duration: '31분',
      transferCount: 1,
      busCount: 0,
      subwayCount: 1,
      label: '최소 요금',
    ),
    RouteInfo(
      totalFare: 1400,
      duration: '28분',
      transferCount: 2,
      busCount: 1,
      subwayCount: 1,
      label: '균형 추천',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _kakaoApiKey = dotenv.env['KAKAO_JS_KEY'] ?? '';
    _startController.text = widget.initialStart;
    _destinationController.text = widget.initialDestination;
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

      final ok = decoded['ok'] == true;
      if (!ok) {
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

  /// 경로 검색 버튼 클릭 핸들러
  void _onSearchPressed() {
    setState(() {
      _showRouteList = true;
    });
  }

  Future<void> _onSearchPlacePressed({required bool isStart}) async {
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('검색 결과가 없습니다. 다른 키워드로 시도해 주세요.')),
      );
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

    final selectedName = (selected['name'] ?? '').trim();
    if (selectedName.isEmpty) {
      return;
    }

    setState(() {
      if (isStart) {
        _startController.text = selectedName;
      } else {
        _destinationController.text = selectedName;
      }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("경로 선택", style: AppTextStyles.title16Bold),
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
                      onPressed: _onSearchPressed,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        '경로 찾기',
                        style: AppTextStyles.body15Bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: _showRouteList
                          ? ListView.separated(
                              key: const ValueKey('route-list'),
                              itemCount: _dummyRoutes.length,
                              separatorBuilder: (_, index) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                return RouteInfoCard(
                                  route: _dummyRoutes[index],
                                );
                              },
                            )
                          : Center(
                              key: const ValueKey('route-empty'),
                              child: Text(
                                '출발지와 목적지를 입력하고 경로를 찾아보세요.',
                                style: AppTextStyles.muted13,
                                textAlign: TextAlign.center,
                              ),
                            ),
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

  /// 출발지 및 목적지 입력 필드 영역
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

/// 검색 결과 중 단일 경로 요약 정보를 보여주는 카드 위젯
class RouteInfoCard extends StatelessWidget {
  const RouteInfoCard({super.key, required this.route});

  final RouteInfo route;

  /// 요금을 천 단위 콤마 형식으로 변환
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
      onTap: () => Navigator.pushNamed(context, Routes.routeDetail),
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
              route.label,
              style: AppTextStyles.body13Bold.copyWith(
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  route.duration,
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
