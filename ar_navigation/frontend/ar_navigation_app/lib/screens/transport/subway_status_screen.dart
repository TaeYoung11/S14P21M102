import 'package:flutter/material.dart';
import 'dart:async';
import '../../css_style.dart';
import 'alighting_notification_screen.dart';

/// 실시간 지하철 위치 및 이동 상태 화면
/// 현재 탑승 중인 열차의 위치 정보와 에티켓 팁을 제공합니다.
class SubwayStatusScreen extends StatefulWidget {
  const SubwayStatusScreen({super.key});

  @override
  State<SubwayStatusScreen> createState() => _SubwayStatusScreenState();
}

class _SubwayStatusScreenState extends State<SubwayStatusScreen> {
  int _tipIndex = 0; // 현재 표시 중인 에티켓 팁 인덱스

  /// 화면 하단에 순환 표시될 팁 목록
  final List<Map<String, String>> _tips = [
    {"category": "지하철 에티켓", "content": "임산부 배려석은 비워두는 따뜻한 배려를 실천해 주세요."},
    {"category": "환승 안내", "content": "잠실역은 2호선과 8호선 환승역입니다. 환승 띠를 따라 이동하세요."},
    {"category": "안전 안내", "content": "열차와 승강장 사이의 간격이 넓으므로 발 빠짐에 주의하세요."},
    {"category": "지하철 에티켓", "content": "백팩은 앞으로 매거나 다리 사이에 놓으면 주변이 더 편안해집니다."},
    {"category": "안전 안내", "content": "비상시에는 객차 양끝의 비상 인터폰으로 승무원에게 연락하세요."}
  ];

  /// 전체 경로 타임라인 데이터
  final List<Map<String, dynamic>> _routeNodes = [
    {"name": "교대역", "type": "passed", "isPassed": true},
    {"name": "강남역", "type": "current", "isPassed": true},
    {"name": "역삼역", "type": "next", "isPassed": false},
    {"name": "선릉역", "type": "next", "isPassed": false},
    {"name": "삼성역", "type": "next", "isPassed": false},
    {"name": "잠실역", "type": "end", "isPassed": false},
  ];

  late Timer _tipTimer;
  final double _progressValue = 0.35; // 현재 이동 진행도 시뮬레이션 값

  @override
  void initState() {
    super.initState();
    // 20초마다 에티켓 팁 자동 변경
    _tipTimer = Timer.periodic(const Duration(seconds: 20), (timer) {
      if (mounted) {
        setState(() {
          _tipIndex = (_tipIndex + 1) % _tips.length;
        });
      }
    });
  }

  @override
  void dispose() {
    _tipTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      appBar: AppBar(
        title: const Text("실시간 열차 위치", style: AppTextStyles.title16Bold),
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            _buildLiveStatusCard(),
            const SizedBox(height: 10),
            _buildActionButtons(),
            const Spacer(),
            _buildTipBanner(),
          ],
        ),
      ),
    );
  }

  /// 실시간 열차 이동 현황 카드 위젯
  Widget _buildLiveStatusCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      margin: const EdgeInsets.all(20),
      decoration: AppDecorations.card(radius: 24),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _stationBox("강남역", isNext: false),
              const Icon(Icons.arrow_forward_rounded, color: AppColors.primary, size: 24),
              _stationBox("역삼역", isNext: true),
            ],
          ),
          const SizedBox(height: 30),
          // 커스텀 프로그레스 바 (열차 아이콘 포함)
          Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 6,
                width: double.infinity,
                decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(3)),
              ),
              FractionallySizedBox(
                widthFactor: _progressValue,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [AppColors.primary, AppColors.seed]),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Positioned(
                left: (MediaQuery.of(context).size.width - 88) * _progressValue,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    color: Colors.white, 
                    shape: BoxShape.circle, 
                    boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))]
                  ),
                  child: const Icon(Icons.train_rounded, color: AppColors.primary, size: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
              ),
              SizedBox(width: 8),
              Text(
                "역삼역으로 향하는 중 (약 2분 후 도착)", 
                style: TextStyle(color: AppColors.primary, fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 역 명칭 및 상태(현재/다음) 표시 박스
  Widget _stationBox(String name, {required bool isNext}) {
    return Column(
      children: [
        Text(
          isNext ? "다음 역" : "현재 역", 
          style: TextStyle(
            color: isNext ? AppColors.muted : AppColors.primary, 
            fontSize: 12, 
            fontWeight: isNext ? FontWeight.normal : FontWeight.bold
          )
        ),
        const SizedBox(height: 6),
        Text(
          name, 
          style: TextStyle(
            fontSize: isNext ? 20 : 22, 
            fontWeight: FontWeight.w800,
            color: isNext ? Colors.black87 : AppColors.primary
          )
        ),
      ],
    );
  }

  /// 전체 노선 확인 및 테스트용 버튼 그룹
  Widget _buildActionButtons() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          ElevatedButton.icon(
            onPressed: _showFullRouteSheet,
            icon: const Icon(Icons.format_list_bulleted_rounded, size: 18),
            label: const Text("전체 노선 정보 확인"),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppColors.primary,
              minimumSize: const Size(double.infinity, 54),
              elevation: 2,
              shadowColor: Colors.black12,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              side: BorderSide(color: AppColors.primary.withValues(alpha: 0.3)),
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AlightingNotificationScreen(destination: "잠실역")),
              );
            },
            icon: const Icon(Icons.notifications_active_outlined, size: 18),
            label: const Text("하차 알림 테스트"),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.redAccent,
              minimumSize: const Size(double.infinity, 54),
              elevation: 2,
              shadowColor: Colors.black12,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.3)),
            ),
          ),
        ],
      ),
    );
  }

  /// 전체 운행 노선을 보여주는 바텀 시트 호출
  void _showFullRouteSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.75,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          children: [
            Container(width: 50, height: 5, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(10))),
            const SizedBox(height: 24),
            const Text("전체 운행 노선", style: AppTextStyles.title16Bold),
            const SizedBox(height: 24),
            Expanded(
              child: ListView.builder(
                itemCount: _routeNodes.length,
                itemBuilder: (context, index) => _buildTimelineNode(_routeNodes[index], index == _routeNodes.length - 1),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 노선도의 각 역 노드를 렌더링
  Widget _buildTimelineNode(Map<String, dynamic> node, bool isLast) {
    final bool isCurrent = node['type'] == 'current';
    final bool isPassed = node['isPassed'];
    
    return IntrinsicHeight(
      child: Row(
        children: [
          Column(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: isCurrent ? AppColors.primary : (isPassed ? AppColors.primary.withValues(alpha: 0.2) : Colors.grey[200]),
                  shape: BoxShape.circle,
                  border: isCurrent ? Border.all(color: AppColors.seed, width: 3) : null,
                ),
                child: isCurrent ? const Icon(Icons.train_rounded, size: 14, color: Colors.white) : null,
              ),
              if (!isLast) 
                Expanded(
                  child: Container(
                    width: 2, 
                    color: isPassed ? AppColors.primary.withValues(alpha: 0.2) : Colors.grey[200],
                  )
                ),
            ],
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node['name'], 
                  style: TextStyle(
                    fontSize: isCurrent ? 18 : 15, 
                    fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                    color: isCurrent ? AppColors.primary : (isPassed ? Colors.black54 : Colors.grey),
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 하단 지하철 에티켓/안내 팁 배너 위젯
  Widget _buildTipBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(20),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 15, offset: const Offset(0, 5))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                child: Text(
                  _tips[_tipIndex]['category']!, 
                  style: const TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              const Spacer(),
              const Icon(Icons.timer_outlined, size: 12, color: Colors.grey),
              const SizedBox(width: 4),
              const Text("20s", style: TextStyle(color: Colors.grey, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            child: SizedBox(
              key: ValueKey<int>(_tipIndex),
              width: double.infinity,
              child: Text(
                _tips[_tipIndex]['content']!,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.6, color: Colors.black87),
              ),
            ),
          ),
        ],
      ),
    );
  }
}