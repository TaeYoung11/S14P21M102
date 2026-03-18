import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../app_settings.dart';
import '../../css_style.dart';
import '../../route_flow/route_manager.dart';
import '../../utils/vibration_util.dart';

/// 목적지 도착 화면(AR 화면과 독립).
///
/// 핵심 기능
/// - "경로 종료": `/main`으로 스택 정리 후 이동
/// - "즐겨찾기 추가": SharedPreferences(AppSettingsStorage)에 목적지(라벨/좌표) 저장
/// - "다시 검색": `/route_selection`으로 이동
class DestinationArrivedScreen extends StatefulWidget {
  final String destination;
  final Position? destinationPosition;

  const DestinationArrivedScreen({
    super.key,
    this.destination = "목적지",
    this.destinationPosition,
  });

  @override
  State<DestinationArrivedScreen> createState() =>
      _DestinationArrivedScreenState();
}

class _DestinationArrivedScreenState extends State<DestinationArrivedScreen> {
  bool _isSavingFavorite = false;

  @override
  void initState() {
    super.initState();
    // 최종 목적지 도착 알림 (강한 진동)
    VibrationUtil.notifyArrival();
  }

  Future<void> _addFavorite() async {
    // 즐겨찾기는 로컬 저장소(SharedPreferences)에 누적 저장하며, 동일 라벨+좌표는 중복 방지.
    final position = widget.destinationPosition;
    if (position == null) {
      _showSnackBar("목적지 좌표가 없어 즐겨찾기에 추가할 수 없어요.");
      return;
    }

    final label = widget.destination.trim().isEmpty
        ? "목적지"
        : widget.destination.trim();

    setState(() => _isSavingFavorite = true);
    try {
      final favorites = await AppSettingsStorage.getFavoriteDestinations();
      final candidate = FavoriteDestination(
        label: label,
        latitude: position.latitude,
        longitude: position.longitude,
      );

      final alreadyExists = favorites.any(candidate.isSamePlace);
      if (alreadyExists) {
        _showSnackBar("이미 즐겨찾기에 있어요.");
        return;
      }

      final next = List<FavoriteDestination>.from(favorites)..add(candidate);
      await AppSettingsStorage.setFavoriteDestinations(next);
      _showSnackBar("즐겨찾기에 추가했어요.");
    } finally {
      if (mounted) setState(() => _isSavingFavorite = false);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _endRoute() {
    // 경로 종료: 메인 화면으로 복귀(스택 정리).
    final routeManager = RouteManager.instance;
    if (routeManager.isActive) {
      routeManager.endRoute();
      return;
    }
    Navigator.pushNamedAndRemoveUntil(context, '/main', (route) => false);
  }

  void _searchAgain() {
    // 다시 검색: 경로 검색 화면으로 복귀(스택 정리).
    final routeManager = RouteManager.instance;
    if (routeManager.isActive) {
      routeManager.searchAgain();
      return;
    }
    Navigator.pushNamedAndRemoveUntil(
      context,
      '/route_selection',
      (route) => false,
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
          title: const Text("도착", style: AppTextStyles.title16Bold),
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          automaticallyImplyLeading: false,
          leading: routeManager.isActive
              ? IconButton(
                  onPressed: routeManager.previousStep,
                  icon: const Icon(Icons.arrow_back_rounded),
                )
              : null,
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(22),
                  decoration: AppDecorations.card(radius: 22),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.primary,
                          size: 64,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        "목적지에 도착했습니다",
                        style: AppTextStyles.title20Bold,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        widget.destination.trim().isEmpty
                            ? "목적지"
                            : widget.destination.trim(),
                        style: AppTextStyles.body13Bold.copyWith(
                          color: AppColors.muted,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                ElevatedButton(
                  onPressed: _endRoute,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    minimumSize: const Size(double.infinity, 54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    "경로 종료",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _isSavingFavorite ? null : _addFavorite,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    side: BorderSide(
                      color: AppColors.primary.withOpacity(0.3),
                      width: 2,
                    ),
                  ),
                  child: _isSavingFavorite
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        )
                      : const Text(
                          "즐겨찾기 추가",
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _searchAgain,
                  child: const Text(
                    "다시 검색",
                    style: TextStyle(
                      color: AppColors.muted,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
