import 'package:flutter/material.dart';

import '../../app_settings.dart';
import '../../background_navigation_service.dart';
import '../../css_style.dart';
import '../home/widgets/transit_guide_sheet.dart';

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
    setState(() => _isBackgroundPlaybackEnabled = enabled);
    await AppSettingsStorage.setBackgroundPlaybackEnabled(enabled);
    if (enabled) {
      await BackgroundNavigationService.start();
    } else {
      await BackgroundNavigationService.stop();
    }
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enabled
              ? '백그라운드 재생이 켜졌습니다.'
              : '백그라운드 재생이 꺼졌습니다.',
        ),
      ),
    );
  }

  void _showPlaceholder(BuildContext context, String title) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$title 항목은 준비 중입니다.')),
    );
  }

  Widget _settingItem({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    String? trailingText,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: CircleAvatar(
        backgroundColor: AppColors.inputBg,
        child: Icon(icon, color: AppColors.primary),
      ),
      title: Text(title, style: AppTextStyles.body15Bold),
      subtitle: Text(
        subtitle,
        style: AppTextStyles.body13Bold.copyWith(
          color: AppColors.muted,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: trailingText == null
          ? const Icon(Icons.chevron_right_rounded)
          : Text(
              trailingText,
              style: AppTextStyles.body13Bold.copyWith(color: AppColors.muted),
            ),
      onTap: onTap,
    );
  }

  Widget _switchSettingItem({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: CircleAvatar(
        backgroundColor: AppColors.inputBg,
        child: Icon(icon, color: AppColors.primary),
      ),
      title: Text(title, style: AppTextStyles.body15Bold),
      subtitle: Text(
        subtitle,
        style: AppTextStyles.body13Bold.copyWith(
          color: AppColors.muted,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: Switch.adaptive(value: value, onChanged: onChanged),
      onTap: () => onChanged(!value),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('설정', style: AppTextStyles.title20Bold),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                decoration: AppDecorations.card(radius: 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _settingItem(
                      context: context,
                      icon: Icons.directions_transit_rounded,
                      title: '대중교통 요금/환승 안내',
                      subtitle: '환승 할인 규칙과 이용 가이드를 확인하세요.',
                      onTap: () => showTransitGuideSheet(context: context),
                    ),
                    const Divider(height: 1),
                    _switchSettingItem(
                      icon: Icons.play_circle_outline_rounded,
                      title: '백그라운드 재생',
                      subtitle: '현재는 설정 ON/OFF로 동작 여부를 제어합니다.',
                      value: _isBackgroundPlaybackEnabled,
                      onChanged: _toggleBackgroundPlayback,
                    ),
                    const Divider(height: 1),
                    _settingItem(
                      context: context,
                      icon: Icons.description_outlined,
                      title: '약관',
                      subtitle: '서비스 이용약관을 확인하세요.',
                      onTap: () => _showPlaceholder(context, '약관'),
                    ),
                    const Divider(height: 1),
                    _settingItem(
                      context: context,
                      icon: Icons.privacy_tip_outlined,
                      title: '개인정보 처리방침',
                      subtitle: '개인정보 수집 및 처리 내용을 확인하세요.',
                      onTap: () => _showPlaceholder(context, '개인정보 처리방침'),
                    ),
                    const Divider(height: 1),
                    _settingItem(
                      context: context,
                      icon: Icons.info_outline,
                      title: '버전',
                      subtitle: '현재 앱 버전 정보입니다.',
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
