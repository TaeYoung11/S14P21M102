import 'dart:async';

import 'package:flutter/material.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../ar/models/route_step.dart';
import '../ar/models/transport_type.dart';
import '../search/models/route_api_models.dart';
import '../search/models/route_ui_models.dart';
import '../search/services/route_realtime_loader.dart';

/// 탑승 확인 화면 (bus/subway).
class BoardingConfirmScreen extends StatefulWidget {
  final TransportType transportType;
  final String title;
  final RouteStep? routeStep;

  const BoardingConfirmScreen({
    super.key,
    this.transportType = TransportType.subway,
    this.title = '',
    this.routeStep,
  });

  @override
  State<BoardingConfirmScreen> createState() => _BoardingConfirmScreenState();
}

class _BoardingConfirmScreenState extends State<BoardingConfirmScreen> {
  final RouteRealtimeLoader _realtimeLoader = RouteRealtimeLoader();
  RouteStep? _routeStep;
  RouteSegmentDetail? _routeSegment;
  Timer? _realtimeTimer;
  bool _isRealtimeLoading = false;
  RealtimePanelData? _realtimePanel;

  IconData get _icon => switch (widget.transportType) {
    TransportType.bus => Icons.directions_bus_filled_rounded,
    TransportType.subway => Icons.directions_subway_filled_rounded,
    TransportType.walk => Icons.directions_walk_rounded,
  };

  String get _vehicleLabel => switch (widget.transportType) {
    TransportType.bus => '\uBC84\uC2A4',
    TransportType.subway => '\uC9C0\uD558\uCCA0',
    TransportType.walk => '\uB3C4\uBCF4',
  };

  String get _displayTitle =>
      widget.title.trim().isEmpty ? _vehicleLabel : widget.title.trim();

  @override
  void initState() {
    super.initState();
    _routeStep = widget.routeStep;
    _routeSegment = _routeStep?.segment;
    if (_routeSegment != null) {
      // 첫 로드는 initState 직후 단 1회만 실행
      _loadRealtimePanel();
      _startRealtimePolling();
    }
  }

  @override
  void dispose() {
    _realtimeTimer?.cancel();
    super.dispose();
  }

  void _startRealtimePolling() {
    _realtimeTimer?.cancel();
    // 탑승 안내 화면 - 사용자 요청에 따라 30초 주기로 통일
    _realtimeTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      if (_isRealtimeLoading) return;
      _loadRealtimePanel();
    });
  }

  Future<void> _loadRealtimePanel() async {
    final segment = _routeSegment;
    if (segment == null) return;
    if (_isRealtimeLoading) return;
    if (!mounted) return;

    setState(() => _isRealtimeLoading = true);
    try {
      final data = await _realtimeLoader.load(segment);
      if (!mounted) return;
      setState(() => _realtimePanel = data);
      _checkAutoBoarding();
    } catch (_) {
      if (!mounted) return;
      setState(() => _realtimePanel = const RealtimePanelData.empty());
    } finally {
      if (mounted) {
        setState(() => _isRealtimeLoading = false);
      }
    }
  }

  void _checkAutoBoarding() {
    final matched = _getBestMatchedBus();
    if (matched == null) return;

    // 만약 버스가 도착했거나(remainMinutes <= 0 혹은 stationsLeft <= 0) 도착 예정 상태라면 탑승으로 간주하고 자동 전환
    if (matched.remainMinutes <= 0 || matched.stationsLeft <= 0 || matched.isArrivingSoon) {
      debugPrint('🚩 [BoardingConfirmScreen] Target vehicle is arriving/arrived. Auto transitioning to next step.');
      if (RouteManager.instance.isActive) {
        RouteManager.instance.setMatchedVehicle(
          vehId: matched.vehId,
          plateNo: matched.plateNo,
        );
        RouteManager.instance.nextStep();
      }
    }
  }

  Widget _buildRealtimeInline() {
    final realtime = _realtimePanel;
    if (_routeSegment == null) {
      return const SizedBox.shrink();
    }

    // 로딩 중
    if (_isRealtimeLoading) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: AppColors.primarySurface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 18, height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '실시간 도착 정보를 불러오는 중...',
              style: AppTextStyles.muted14,
            ),
          ],
        ),
      );
    }

    // 정보 없음
    if (realtime == null ||
        (realtime.headline.isEmpty && realtime.message == null)) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: AppColors.inputBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.inputBorder),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.info_outline_rounded, size: 18, color: AppColors.mutedLight),
            const SizedBox(width: 8),
            Text('실시간 정보가 아직 없습니다', style: AppTextStyles.muted14),
          ],
        ),
      );
    }

    // 실시간 정보 카드 (핵심 UI)
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.06),
            AppColors.primary.withValues(alpha: 0.12),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          // "실시간" 배지 + 핵심 정보
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 깜빡이는 라이브 점
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0.3, end: 1.0),
                      duration: const Duration(milliseconds: 800),
                      builder: (context, value, child) {
                        // repeat 효과를 위해 curve 사용
                        return Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: value),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(color: Colors.white.withValues(alpha: value * 0.5), blurRadius: 4),
                            ],
                          ),
                        );
                      },
                      onEnd: () {},
                    ),
                    const SizedBox(width: 5),
                    const Text(
                      '실시간',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.5),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (_isRealtimeLoading)
                SizedBox(
                  width: 14, height: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.primary),
                ),
            ],
          ),
          const SizedBox(height: 12),
          // 메인 도착 정보 (크게!)
          _buildRealtimeHeadlineText(realtime),
        ],
      ),
    );
  }

  Widget _buildRealtimeHeadlineText(RealtimePanelData realtime) {
    if (realtime.minutes != null || realtime.stops != null) {
      final isArriving = realtime.minutes != null && realtime.minutes! <= 2;
      final color = isArriving ? const Color(0xFFEF4444) : AppColors.primary;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 첫 줄: 시간 + 정거장
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (realtime.minutes != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '${realtime.minutes}',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: color,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '분',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ],
                ),
              if (realtime.stops != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.primarySurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${realtime.stops}정거장 전',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
            ],
          ),
          // 둘째 줄: 부가 정보 (있을 때만)
          if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              realtime.extraInfo!,
              style: AppTextStyles.muted14,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      );
    }

    if (realtime.message != null && realtime.message!.isNotEmpty) {
      return Text(
        realtime.message!,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: Color(0xFFEF4444),
        ),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Text(
      realtime.headline,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: AppColors.primary,
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final routeManager = RouteManager.instance;

    return PopScope(
      canPop: !routeManager.isActive,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (routeManager.isActive) {
          await routeManager.previousStep();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0C1425),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(
              children: [
                const SizedBox(height: 12),
                // ── 상단 바: 뒤로가기 + 타이틀 ──
                Row(
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (routeManager.isActive) {
                          routeManager.previousStep();
                        } else {
                          Navigator.pop(context);
                        }
                      },
                      child: Container(
                        width: 42, height: 42,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.arrow_back, color: Colors.white, size: 22),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            widget.transportType == TransportType.bus ? Icons.directions_bus_rounded : Icons.subway_rounded,
                            size: 16, color: AppColors.primaryLight,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '탑승 대기',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                // ── 메인 카드 ──
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                  decoration: AppDecorations.cardElevated(radius: 24),
                  child: Column(
                    children: [
                      // 아이콘 + 타이틀
                      Container(
                        width: 56, height: 56,
                        decoration: BoxDecoration(
                          gradient: AppGradients.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(color: AppColors.primary.withValues(alpha: 0.3), blurRadius: 14, offset: const Offset(0, 5)),
                          ],
                        ),
                        child: Icon(_icon, color: Colors.white, size: 28),
                      ),
                      const SizedBox(height: 14),
                      Text(_buildVehicleTitle(), style: AppTextStyles.title20Bold, textAlign: TextAlign.center),
                      if (widget.transportType == TransportType.bus) ...[
                        const SizedBox(height: 4),
                        _buildMatchedBusInfo(),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        "'$_displayTitle' 탑승을 준비하세요",
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.muted),
                        textAlign: TextAlign.center,
                      ),
                      // ── 실시간 정보 ──
                      if (_routeSegment != null) ...[
                        const SizedBox(height: 14),
                        _buildRealtimeInline(),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _showWrongPlaceDialog(context),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                side: BorderSide(
                                  color: AppColors.inputBorder,
                                  width: 1.5,
                                ),
                              ),
                              child: const Text(
                                '잘못된 위치',
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: AppGradients.primary,
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(alpha: 0.3),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: ElevatedButton(
                                onPressed: () => _confirmBoarding(context),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                child: const Text(
                                  '탑승 확인',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showWrongPlaceDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
        title: Row(
          children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(gradient: AppGradients.orange, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.wrong_location_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            const Text('위치 재확인', style: AppTextStyles.title16Bold),
          ],
        ),
        content: Text('현재 위치가 안내된 경로와 다른가요?\n새로운 경로를 계산합니다.', style: AppTextStyles.muted14.copyWith(height: 1.5)),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.muted,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: BorderSide(color: AppColors.inputBorder),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('취소', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: AppGradients.primary,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 3))],
                  ),
                  child: ElevatedButton(
                    onPressed: () { Navigator.pop(ctx); RouteManager.instance.recalculateRoute(); },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent, shadowColor: Colors.transparent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('경로 재탐색', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _confirmBoarding(BuildContext context) {
    debugPrint('🚩 [BoardingConfirmScreen] Confirm boarding button clicked (Fallback).');
    if (RouteManager.instance.isActive) {
      final matched = _getBestMatchedBus();
      if (matched != null) {
        debugPrint('🏁 [BoardingConfirmScreen] Match Found: ${matched.plateNo} (${matched.vehId})');
        RouteManager.instance.setMatchedVehicle(
          vehId: matched.vehId,
          plateNo: matched.plateNo,
        );
      }
      RouteManager.instance.nextStep();
    }
  }

  /// 탑승 수단 + 번호를 합쳐서 표시.
  /// 버스: "버스 탑승\n241" / 지하철: "지하철 탑승\n2호선" / 미제공: "버스 탑승"
  String _buildVehicleTitle() {
    final laneName = _routeSegment?.laneName?.trim();
    final hasLane = laneName != null && laneName.isNotEmpty;
    return hasLane ? '$_vehicleLabel 탑승\n$laneName' : '$_vehicleLabel 탑승';
  }

  Widget _buildMatchedBusInfo() {
    final snapshot = _getBestMatchedBus();
    if (snapshot == null) return const SizedBox.shrink();

    // 사용자 요청: plateNo의 마지막 4자리를 '차대번호'로 명명하여 표시
    String chassId = '정보 없음';
    if (snapshot.plateNo != null && snapshot.plateNo!.isNotEmpty) {
      final p = snapshot.plateNo!;
      chassId = p.length >= 4 ? p.substring(p.length - 4) : p;
    }
    
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            '차대번호: $chassId',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.blue,
            ),
          ),
        ],
      ),
    );
  }

  /// 사용자 요청에 따른 매칭 로직 (개선: 가장 가까운 버스 우선)
  BusArrivalSnapshot? _getBestMatchedBus() {
    final panel = _realtimePanel;
    if (panel == null || panel.snapshots.isEmpty) return null;

    final busId = _routeSegment?.busId;
    final targetLane = _routeSegment?.laneName?.trim() ?? '';
    debugPrint('🚩 [Boarding-Confirm] Target Route: $targetLane, BusID: $busId');
    
    // 노선명이 일치하는 스냅샷들만 필터링
    final candidates = panel.snapshots.where((s) => s.routeNo.contains(targetLane)).toList();
    if (candidates.isEmpty) return panel.snapshots.first;

    // [Optimization] 도착 시간이 가장 짧거나 정거장이 가장 적게 남은 차량을 우선 매칭합니다. (사용자가 탈 확률이 가장 높음)
    candidates.sort((a, b) {
      final aTime = a.remainMinutes;
      final bTime = b.remainMinutes;
      if (aTime != bTime) return aTime.compareTo(bTime);
      
      final aStops = a.stationsLeft;
      final bStops = b.stationsLeft;
      return aStops.compareTo(bStops);
    });

    return candidates.first;
  }
}
