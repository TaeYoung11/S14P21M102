import 'dart:async';

import 'package:flutter/material.dart';

import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../../utils/vibration_util.dart';
import '../ar/models/route_step.dart';
import '../ar/models/step_type.dart';
import '../search/models/route_api_models.dart';
import '../search/services/route_realtime_adapter.dart';
import '../search/services/route_realtime_loader.dart';
import '../ar/models/transport_type.dart';

/// 이동(탑승 중) 화면(버스/지하철 공통).
///
/// - 실제 서비스에서는 실시간 차량 위치/현재 정류장 등을 API로 연동
/// - 본 구현은 RouteStep 기반 화면 전환/뒤로가기 검증을 위해 UI + nextStep 버튼 제공
class RidingScreen extends StatefulWidget {
  final TransportType transportType;
  final String title;
  final RouteStep? routeStep;

  const RidingScreen({
    super.key,
    this.transportType = TransportType.SUBWAY,
    this.title = '',
    this.routeStep,
  });

  @override
  State<RidingScreen> createState() => _RidingScreenState();
}

class _RidingScreenState extends State<RidingScreen> {
  late final Timer _tipTimer;
  int _tipIndex = 0;

  final RouteRealtimeLoader _realtimeLoader = RouteRealtimeLoader();
  RouteStep? _routeStep;
  RouteSegmentDetail? _routeSegment;
  Timer? _realtimeTimer;
  bool _isRealtimeLoading = false;
  RealtimePanelData? _realtimePanel;
  bool _approachingNotified = false;

  List<String> get _tips => switch (widget.transportType) {
    TransportType.BUS => const [
      "버스에서는 하차벨을 미리 눌러 주세요.",
      "문이 완전히 열린 뒤 천천히 승/하차하세요.",
      "안전을 위해 이동 중 통로 이동을 자제해 주세요.",
    ],
    TransportType.SUBWAY => const [
      "승강장 안전선 안쪽에서 대기하세요.",
      "문이 닫힐 때 무리하게 탑승하지 마세요.",
      "비상 상황 시 비상통화장치로 승무원에게 알려 주세요.",
    ],
    TransportType.WALK => const ["안전을 위해 횡단보도에서 주위를 살펴 주세요."],
  };

  IconData get _icon => switch (widget.transportType) {
    TransportType.BUS => Icons.directions_bus_filled_rounded,
    TransportType.SUBWAY => Icons.train_rounded,
    TransportType.WALK => Icons.directions_walk_rounded,
  };

  String get _label => switch (widget.transportType) {
    TransportType.BUS => "버스 이동",
    TransportType.SUBWAY => "지하철 이동",
    TransportType.WALK => "이동",
  };

  @override
  void initState() {
    super.initState();
    _routeStep = widget.routeStep;
    _routeSegment = _routeStep?.segment;
    if (_routeSegment != null) {
      _loadRealtimePanel();
      _startRealtimePolling();
    }
    _tipTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      setState(() => _tipIndex = (_tipIndex + 1) % _tips.length);
    });
  }

  @override
  void dispose() {
    _tipTimer.cancel();
    _realtimeTimer?.cancel();
    super.dispose();
  }

  void _startRealtimePolling() {
    _realtimeTimer?.cancel();
    _realtimeTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      _loadRealtimePanel();
    });
  }

  Future<void> _loadRealtimePanel() async {
    final segment = _routeSegment;
    if (segment == null) return;
    if (_isRealtimeLoading) return;

    setState(() => _isRealtimeLoading = true);
    try {
      final data = await _realtimeLoader.load(segment);
      if (!mounted) return;
      setState(() {
        _realtimePanel = data;

        // 도착 직전(1정거장 전) 알림 처리
        if (data.stops == 1) {
          if (!_approachingNotified) {
            VibrationUtil.notifyApproaching();
            _approachingNotified = true;
          }
        } else if (data.stops == 0 || (data.message?.contains('곧 도착') ?? false)) {
          // 도착 (0정거장 전 또는 곧 도착)
          // 하차 알림 화면으로 자동 전환
          if (RouteManager.instance.isActive &&
              RouteManager.instance.currentStep?.stepType == StepType.RIDING) {
            RouteManager.instance.nextStep();
          }
        } else {
          // 1정거장 전이 아니면 플래그 리셋 (다시 1정거장 전이 되면 진동할 수 있도록)
          _approachingNotified = false;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _realtimePanel = const RealtimePanelData.empty());
    } finally {
      if (mounted) {
        setState(() => _isRealtimeLoading = false);
      }
    }
  }

  Widget _buildRealtimeInline() {
    final realtime = _realtimePanel;
    if (_routeSegment == null) {
      return const SizedBox.shrink();
    }
    if (_isRealtimeLoading) {
      return Text('\uC2E4\uC2DC\uAC04 \uB3C4\uCC29 \uC815\uBCF4\uB97C \uBD88\uB7EC\uC624\uB294 \uC911...', style: AppTextStyles.muted13);
    }
    if (realtime == null ||
        (realtime.headline.isEmpty && realtime.message == null)) {
      return Text('\uC2E4\uC2DC\uAC04 \uC815\uBCF4\uAC00 \uC544\uC9C1 \uC5C6\uC2B5\uB2C8\uB2E4.', style: AppTextStyles.muted13);
    }

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF0F0),
            border: Border.all(color: const Color(0xFFFFCDCD)),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            '\uC2E4\uC2DC\uAC04',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Color(0xFFD64545),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(child: _buildRealtimeHeadlineText(realtime)),
      ],
    );
  }

  Widget _buildRealtimeHeadlineText(RealtimePanelData realtime) {
    if (realtime.minutes != null || realtime.stops != null) {
      return RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: AppTextStyles.body13Bold.copyWith(color: Colors.black87),
          children: [
            if (realtime.minutes != null)
              TextSpan(
                text: '${realtime.minutes}\uBD84 ',
                style: const TextStyle(color: Color(0xFFD64545)),
              ),
            if (realtime.stops != null)
              TextSpan(
                text: '${realtime.stops}\uC815\uAC70\uC7A5 \uC804',
                style: const TextStyle(
                  color: Color(0xFF99A1AD),
                  fontWeight: FontWeight.normal,
                ),
              ),
            if (realtime.extraInfo != null && realtime.extraInfo!.isNotEmpty)
              TextSpan(text: ' ? ${realtime.extraInfo}'),
          ],
        ),
      );
    }

    if (realtime.message != null && realtime.message!.isNotEmpty) {
      return Text(
        realtime.message!,
        style: AppTextStyles.body13Bold.copyWith(
          color: const Color(0xFFD64545),
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Text(
      realtime.headline,
      style: AppTextStyles.body13Bold.copyWith(
        color: const Color(0xFFD64545),
      ),
      maxLines: 1,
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
        backgroundColor: AppColors.scaffoldBg,
        appBar: AppBar(
          title: Text(_label, style: AppTextStyles.title16Bold),
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            onPressed: () {
              if (routeManager.isActive) {
                routeManager.previousStep();
              } else {
                Navigator.pop(context);
              }
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: AppDecorations.card(radius: 18),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.locationTint,
                        child: Icon(_icon, color: AppColors.primary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text("현재 단계", style: AppTextStyles.body12Muted),
                            const SizedBox(height: 6),
                            Text(
                              widget.title.trim().isEmpty
                                  ? "이동 중"
                                  : widget.title.trim(),
                              style: AppTextStyles.body15Bold,
                            ),
                          ],
                        ),
                      ),
                      if (routeManager.isActive)
                        Text(
                          "${routeManager.currentIndex + 1}/${routeManager.steps.length}",
                          style: AppTextStyles.muted13,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (_routeSegment != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: AppDecorations.card(radius: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('\uC2E4\uC2DC\uAC04 \uB3C4\uCC29', style: AppTextStyles.body12Muted),
                        const SizedBox(height: 8),
                        _buildRealtimeInline(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                const SizedBox(height: 14),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: routeManager.isActive
                      ? routeManager.nextStep
                      : null,
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text("다음 단계로 이동(테스트)"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _showErrorReportDialog(context),
                  icon: const Icon(Icons.report_problem_outlined, size: 18),
                  label: const Text("잘못 타셨나요? 경로 재탐색"),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 44),
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent, width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showErrorReportDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("경로 이탈 알림"),
        content: const Text("다른 노선을 타셨거나 경로를 벗어나셨나요? 현재 위치에서 경로를 다시 검색합니다."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("취소")),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              RouteManager.instance.recalculateRoute();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text("경로 재계산"),
          ),
        ],
      ),
    );
  }
}
