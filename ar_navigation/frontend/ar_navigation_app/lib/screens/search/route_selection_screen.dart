import 'package:flutter/material.dart';
import '../../css_style.dart';
import '../../router.dart';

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
  final TextEditingController _startController = TextEditingController();
  final TextEditingController _destinationController = TextEditingController();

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
    _startController.text = widget.initialStart;
    _destinationController.text = widget.initialDestination;
  }

  @override
  void dispose() {
    _startController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  /// 경로 검색 버튼 클릭 핸들러
  void _onSearchPressed() {
    setState(() {
      _showRouteList = true;
    });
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
      body: SafeArea(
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
                  child: const Text('경로 찾기', style: AppTextStyles.body15Bold),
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
                            return RouteInfoCard(route: _dummyRoutes[index]);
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
    );
  }

  /// 출발지 및 목적지 입력 필드 영역
  Widget _buildLocationFields() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppDecorations.card(),
      child: Column(
        children: [
          TextField(
            controller: _startController,
            decoration: const InputDecoration(
              labelText: '출발지',
              prefixIcon: Icon(Icons.trip_origin),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _destinationController,
            decoration: const InputDecoration(
              labelText: '목적지',
              prefixIcon: Icon(Icons.place),
              border: OutlineInputBorder(),
            ),
          ),
        ],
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
              style: AppTextStyles.body13Bold.copyWith(color: AppColors.primary),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  route.duration,
                  style: AppTextStyles.title20Bold.copyWith(fontSize: 28),
                ),
                Text(_fareText(route.totalFare), style: AppTextStyles.body15Bold),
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
                      Text('${route.busCount}', style: AppTextStyles.body13Bold),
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