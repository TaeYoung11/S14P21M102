import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app_settings.dart';
import '../../background_navigation_service.dart';
import '../../css_style.dart';
import '../home/widgets/transit_guide_sheet.dart';

/// 앱 설정 화면.
///
/// - 백그라운드 길안내(알림/배터리 최적화 제외) 설정
/// - 개발/QA용 AR 기능 테스트 진입(`/ar_flow_test`)
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _isBackgroundPlaybackEnabled = false;

  static const String _appVersion = 'v0.1.0';

  @override
  void initState() {
    super.initState();
    _loadBackgroundPlaybackSetting();
  }

  Future<void> _loadBackgroundPlaybackSetting() async {
    final enabled = await AppSettingsStorage.getBackgroundPlaybackEnabled();
    if (!mounted) {
      return;
    }
    setState(() => _isBackgroundPlaybackEnabled = enabled);
    if (enabled) {
      await BackgroundNavigationService.start();
    }
  }

  Future<void> _toggleBackgroundPlayback(bool enabled) async {
    if (enabled) {
      final notificationAllowed = await _ensureNotificationPermission();
      if (!notificationAllowed) {
        return;
      }

      await _ensureBatteryOptimizationException();
    }

    setState(() => _isBackgroundPlaybackEnabled = enabled);
    await AppSettingsStorage.setBackgroundPlaybackEnabled(enabled);
    if (enabled) {
      await BackgroundNavigationService.start();
    } else {
      await BackgroundNavigationService.stop();
    }
  }

  Future<bool> _ensureNotificationPermission() async {
    final status = await Permission.notification.status;
    if (status.isGranted) {
      return true;
    }

    final result = await Permission.notification.request();
    if (result.isGranted) {
      return true;
    }

    if (mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('알림 권한 필요'),
          content: const Text(
            '백그라운드 길안내 알림을 표시하려면 알림 권한이 필요합니다.\n'
            '설정에서 알림을 허용해 주세요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('닫기'),
            ),
            TextButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await openAppSettings();
              },
              child: const Text('설정 열기'),
            ),
          ],
        ),
      );
    }

    return false;
  }

  Future<void> _ensureBatteryOptimizationException() async {
    final status = await Permission.ignoreBatteryOptimizations.status;
    if (status.isGranted) {
      return;
    }

    final result = await Permission.ignoreBatteryOptimizations.request();
    if (result.isGranted || !mounted) {
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('배터리 최적화 제외 권장'),
        content: const Text(
          '삼성 기기에서는 배터리 정책으로 백그라운드 갱신이 중단될 수 있습니다.\n'
          '설정에서 이 앱을 배터리 최적화 제외로 변경해 주세요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('닫기'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await openAppSettings();
            },
            child: const Text('설정 열기'),
          ),
        ],
      ),
    );
  }

  void _showPlaceholder(BuildContext context, String title) {
    return;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 헤더
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF3B82F6), Color(0xFF2563EB)],
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.settings_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Text('설정', style: AppTextStyles.title24Bold),
                ],
              ),
              const SizedBox(height: 24),

              // 기능 설정 섹션
              _SectionLabel(label: '기능'),
              const SizedBox(height: 10),
              Container(
                decoration: AppDecorations.card(),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SettingTile(
                      icon: Icons.directions_transit_rounded,
                      iconGradient: const [Color(0xFF10B981), Color(0xFF059669)],
                      title: '대중교통 요금/환승 안내',
                      subtitle: '환승 할인 규칙과 이용 가이드',
                      onTap: () => showTransitGuideSheet(context: context),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(height: 1, color: AppColors.divider),
                    ),
                    _SettingTile(
                      icon: Icons.bug_report_rounded,
                      iconGradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
                      title: 'AR 기능 테스트',
                      subtitle: '버스/지하철/도보 실외 AR 테스트',
                      onTap: () =>
                          Navigator.pushNamed(context, '/ar_flow_test'),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(height: 1, color: AppColors.divider),
                    ),
                    _SwitchTile(
                      icon: Icons.play_circle_outline_rounded,
                      iconGradient: const [Color(0xFF8B5CF6), Color(0xFF7C3AED)],
                      title: '백그라운드 재생',
                      subtitle: '길안내 백그라운드 동작 제어',
                      value: _isBackgroundPlaybackEnabled,
                      onChanged: _toggleBackgroundPlayback,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // 정보 섹션
              _SectionLabel(label: '정보'),
              const SizedBox(height: 10),
              Container(
                decoration: AppDecorations.card(),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SettingTile(
                      icon: Icons.description_outlined,
                      iconGradient: const [Color(0xFF64748B), Color(0xFF475569)],
                      title: '약관',
                      subtitle: '서비스 이용약관',
                      onTap: () => _showPlaceholder(context, '약관'),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(height: 1, color: AppColors.divider),
                    ),
                    _SettingTile(
                      icon: Icons.shield_outlined,
                      iconGradient: const [Color(0xFF64748B), Color(0xFF475569)],
                      title: '개인정보 처리방침',
                      subtitle: '개인정보 수집 및 처리 내용',
                      onTap: () => _showPlaceholder(context, '개인정보 처리방침'),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(height: 1, color: AppColors.divider),
                    ),
                    _SettingTile(
                      icon: Icons.info_outline_rounded,
                      iconGradient: const [Color(0xFF64748B), Color(0xFF475569)],
                      title: '버전',
                      subtitle: '현재 앱 버전',
                      trailingText: _appVersion,
                      onTap: () => _showPlaceholder(context, '버전'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.muted.withValues(alpha: 0.7),
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({
    required this.icon,
    required this.iconGradient,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingText,
  });

  final IconData icon;
  final List<Color> iconGradient;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailingText;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: iconGradient),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTextStyles.body15Bold),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTextStyles.muted13),
                  ],
                ),
              ),
              if (trailingText != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primarySurface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    trailingText!,
                    style: AppTextStyles.body13Bold.copyWith(color: AppColors.primary),
                  ),
                )
              else
                const Icon(Icons.chevron_right_rounded, color: AppColors.mutedLight, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.icon,
    required this.iconGradient,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final List<Color> iconGradient;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: iconGradient),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTextStyles.body15Bold),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTextStyles.muted13),
                  ],
                ),
              ),
              Switch.adaptive(
                value: value,
                onChanged: onChanged,
                activeTrackColor: AppColors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
