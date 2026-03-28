import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app_settings.dart';
import '../../background_navigation_service.dart';
import '../../css_style.dart';
import '../home/widgets/transit_guide_sheet.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with SingleTickerProviderStateMixin {
  bool _isBackgroundPlaybackEnabled = false;
  static const String _appVersion = 'v0.1.0';
  late final AnimationController _entryController;

  @override
  void initState() {
    super.initState();
    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();
    _loadBackgroundPlaybackSetting();
  }

  @override
  void dispose() {
    _entryController.dispose();
    super.dispose();
  }

  Future<void> _loadBackgroundPlaybackSetting() async {
    final enabled = await AppSettingsStorage.getBackgroundPlaybackEnabled();
    if (!mounted) return;
    setState(() => _isBackgroundPlaybackEnabled = enabled);
    if (enabled) await BackgroundNavigationService.start();
  }

  Future<void> _toggleBackgroundPlayback(bool enabled) async {
    if (enabled) {
      final notificationAllowed = await _ensureNotificationPermission();
      if (!notificationAllowed) return;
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
    if (status.isGranted) return true;
    final result = await Permission.notification.request();
    if (result.isGranted) return true;
    if (mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('알림 권한 필요'),
          content: const Text('백그라운드 길안내 알림을 표시하려면 알림 권한이 필요합니다.\n설정에서 알림을 허용해 주세요.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('닫기')),
            TextButton(
              onPressed: () async { Navigator.of(context).pop(); await openAppSettings(); },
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
    if (status.isGranted) return;
    final result = await Permission.ignoreBatteryOptimizations.request();
    if (result.isGranted || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('배터리 최적화 제외 권장'),
        content: const Text('삼성 기기에서는 배터리 정책으로 백그라운드 갱신이 중단될 수 있습니다.\n설정에서 이 앱을 배터리 최적화 제외로 변경해 주세요.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('닫기')),
          TextButton(
            onPressed: () async { Navigator.of(context).pop(); await openAppSettings(); },
            child: const Text('설정 열기'),
          ),
        ],
      ),
    );
  }

  void _showPlaceholder(BuildContext context, String title) { return; }

  void _showTermsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => Column(
          children: [
            const SizedBox(height: 12),
            Container(width: 48, height: 5, decoration: BoxDecoration(color: AppColors.mutedLight, borderRadius: BorderRadius.circular(99))),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Container(
                    width: 40, height: 40,
                    decoration: BoxDecoration(gradient: AppGradients.slate, borderRadius: BorderRadius.circular(13)),
                    child: const Icon(Icons.description_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('이용약관', style: AppTextStyles.title20Bold)),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 36, height: 36,
                      decoration: BoxDecoration(color: AppColors.inputBg, borderRadius: BorderRadius.circular(11)),
                      child: const Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Divider(height: 1, color: AppColors.divider),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 앱 로고 배너
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: AppGradients.primary,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.near_me_rounded, color: Colors.white, size: 24),
                          SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('나어디가', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                              Text('AR 기반 대중교통 길 안내 서비스', style: TextStyle(color: Colors.white70, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    _termsSection(
                      article: '제1조',
                      title: '목적',
                      content: '본 약관은 \'나어디가\'가 제공하는 AR 기반 대중교통 길 안내 서비스(이하 \'서비스\')의 이용 조건 및 절차, 이용자와 회사의 권리, 의무 및 책임 사항을 규정함을 목적으로 합니다.',
                    ),
                    _termsSection(
                      article: '제2조',
                      title: '서비스의 내용',
                      content: '회사는 이용자에게 다음과 같은 서비스를 제공합니다.',
                      bullets: const [
                        '실시간 GPS 기반 위치 확인 및 이동 경로 안내',
                        '카메라를 활용한 증강현실(AR) 길 안내 및 주변 지형지물 인식',
                        '대중교통 하차 알림 및 경로 이탈 알림 서비스',
                        '백그라운드 상태에서의 위치 추적 기능',
                      ],
                    ),
                    _termsSection(
                      article: '제3조',
                      title: '서비스 이용 시 유의사항',
                      bullets: const [
                        'AR 길 안내 서비스는 주변 환경(날씨, 조도 등) 및 통신 상태에 따라 오차가 발생할 수 있습니다.',
                        '이용자는 서비스 이용 중 주변의 실제 상황(보행자, 차량, 장애물 등)을 반드시 확인해야 하며, 전방 주시 소홀로 인한 사고의 책임은 이용자 본인에게 있습니다.',
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _termsSection({required String article, required String title, String? content, List<String>? bullets}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(8)),
                child: Text(article, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary)),
              ),
              const SizedBox(width: 8),
              Text(title, style: AppTextStyles.body15Bold),
            ],
          ),
          if (content != null) ...[
            const SizedBox(height: 8),
            Text(content, style: AppTextStyles.muted13.copyWith(height: 1.6)),
          ],
          if (bullets != null)
            ...bullets.map((text) => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(width: 5, height: 5, decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.3), shape: BoxShape.circle)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(text, style: AppTextStyles.muted13.copyWith(height: 1.6))),
                ],
              ),
            )),
        ],
      ),
    );
  }

  void _showPrivacySheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => Column(
          children: [
            const SizedBox(height: 12),
            Container(width: 48, height: 5, decoration: BoxDecoration(color: AppColors.mutedLight, borderRadius: BorderRadius.circular(99))),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Container(
                    width: 40, height: 40,
                    decoration: BoxDecoration(gradient: AppGradients.emerald, borderRadius: BorderRadius.circular(13)),
                    child: const Icon(Icons.shield_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('개인정보 처리방침', style: AppTextStyles.title20Bold)),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 36, height: 36,
                      decoration: BoxDecoration(color: AppColors.inputBg, borderRadius: BorderRadius.circular(11)),
                      child: const Icon(Icons.close_rounded, size: 18, color: AppColors.muted),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Divider(height: 1, color: AppColors.divider),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 안내 배너
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.success.withValues(alpha: 0.15)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.verified_user_rounded, size: 20, color: AppColors.success),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '\'나어디가\'는 이용자의 개인정보를 소중히 다루며, 특정 목적을 위해서만 권한을 사용합니다.',
                              style: TextStyle(fontSize: 13, color: AppColors.iconMuted, height: 1.5, fontWeight: FontWeight.w500),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 1. 수집 및 이용 목적
                    _termsSection(
                      article: '1',
                      title: '개인정보의 수집 및 이용 목적',
                      content: '회사는 다음의 목적을 위해 이용자의 기기 권한에 접근하고 정보를 처리합니다.',
                    ),
                    _permissionItem(
                      icon: Icons.location_on_rounded,
                      gradient: AppGradients.primary,
                      name: '위치 정보',
                      tag: '필수',
                      tagColor: AppColors.danger,
                      description: '이용자의 현재 위치를 확인하여 실시간 경로를 안내하고, 대중교통 하차 시점 및 경로 이탈 여부를 판별하기 위해 사용합니다.',
                    ),
                    _permissionItem(
                      icon: Icons.camera_alt_rounded,
                      gradient: AppGradients.violet,
                      name: '카메라',
                      tag: '필수',
                      tagColor: AppColors.danger,
                      description: 'AR 모드 실행 시 실제 화면 위에 가상의 안내선을 투사하고, 주변 지형지물을 인식하여 정확한 방향을 제시하기 위해 사용합니다.\n(이미지는 분석 후 즉시 휘발되며 별도로 저장되지 않습니다.)',
                    ),
                    _permissionItem(
                      icon: Icons.notifications_rounded,
                      gradient: AppGradients.amber,
                      name: '알림',
                      tag: '선택',
                      tagColor: AppColors.primary,
                      description: '하차 지점 도착 안내, 경로 이탈 경고 등 서비스 이용 중 필수적인 정보를 실시간으로 전달하기 위해 사용합니다.',
                    ),
                    const SizedBox(height: 16),

                    // 2. 백그라운드 및 특수 권한
                    _termsSection(
                      article: '2',
                      title: '백그라운드 및 특수 권한 사용 안내',
                    ),
                    _permissionItem(
                      icon: Icons.sync_rounded,
                      gradient: AppGradients.teal,
                      name: '백그라운드 위치 액세스',
                      description: '이용자가 화면을 끄거나 다른 앱을 사용하는 중에도 중단 없는 하차 알림 및 경로 추적을 제공하기 위해 사용합니다.',
                    ),
                    // [주석] 다른 앱 위에 표시 기능 현재 미사용
                    // _permissionItem(
                    //   icon: Icons.picture_in_picture_alt_rounded,
                    //   gradient: AppGradients.rose,
                    //   name: '다른 앱 위에 표시',
                    //   description: '\'미니 네비게이션\' 모드를 통해 다른 앱 이용 중에도 작은 창으로 길 안내 정보를 지속적으로 제공하기 위해 사용합니다.',
                    // ),
                    const SizedBox(height: 16),

                    // 3. 보유 및 파기
                    _termsSection(
                      article: '3',
                      title: '정보의 보유 및 파기',
                      content: '이용자의 실시간 위치 정보는 서비스 제공 목적이 달성되면 즉시 파기되거나 익명화 처리되어 통계적 용도로만 활용됩니다. 단, 법령에 의하여 보존할 필요가 있는 경우 해당 기간까지 보관합니다.',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _permissionItem({
    required IconData icon,
    required LinearGradient gradient,
    required String name,
    required String description,
    String? tag,
    Color? tagColor,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(name, style: AppTextStyles.body15Bold),
                    if (tag != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: (tagColor ?? AppColors.primary).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(tag, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: tagColor ?? AppColors.primary)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(description, style: AppTextStyles.muted13.copyWith(height: 1.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _anim(int index, Widget child) {
    final d = (index * 0.08).clamp(0.0, 0.7);
    final e = (d + 0.4).clamp(0.0, 1.0);
    return SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.1), end: Offset.zero).animate(
        CurvedAnimation(parent: _entryController, curve: Interval(d, e, curve: Curves.easeOutCubic)),
      ),
      child: FadeTransition(
        opacity: CurvedAnimation(parent: _entryController, curve: Interval(d, e)),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── 프로필 헤더 배너 ──
              _anim(0, Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: AppGradients.primary,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(color: AppColors.primary.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6)),
                  ],
                ),
                child: Row(
                  children: [
                    // 아바타
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.person_rounded, color: Colors.white, size: 28),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '나어디가',
                            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'AR 내비게이션 · $_appVersion',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _appVersion,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              )),
              const SizedBox(height: 24),

              // ── 퀵 액션 그리드 ──
              _anim(1, Row(
                children: [
                  _QuickTile(
                    icon: Icons.directions_transit_rounded,
                    label: '요금/환승',
                    gradient: AppGradients.emerald,
                    onTap: () => showTransitGuideSheet(context: context),
                  ),
                  const SizedBox(width: 12),
                  _QuickTile(
                    icon: Icons.view_in_ar_rounded,
                    label: 'AR 테스트',
                    gradient: AppGradients.orange,
                    onTap: () => Navigator.pushNamed(context, '/ar_flow_test'),
                  ),
                  const SizedBox(width: 12),
                  _QuickTile(
                    icon: _isBackgroundPlaybackEnabled ? Icons.play_circle_rounded : Icons.pause_circle_rounded,
                    label: _isBackgroundPlaybackEnabled ? '백그라운드' : '일시정지',
                    gradient: _isBackgroundPlaybackEnabled ? AppGradients.violet : AppGradients.slate,
                    onTap: () => _toggleBackgroundPlayback(!_isBackgroundPlaybackEnabled),
                    badge: _isBackgroundPlaybackEnabled ? 'ON' : 'OFF',
                  ),
                ],
              )),
              const SizedBox(height: 24),

              // ── 설정 목록 ──
              _anim(2, _SectionLabel(label: '설정')),
              const SizedBox(height: 10),
              _anim(3, Container(
                decoration: AppDecorations.card(),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    _SettingTile(
                      icon: Icons.notifications_active_rounded,
                      iconColor: AppColors.amber,
                      title: '백그라운드 재생',
                      subtitle: _isBackgroundPlaybackEnabled ? '활성화됨' : '비활성화',
                      trailing: Switch.adaptive(
                        value: _isBackgroundPlaybackEnabled,
                        onChanged: _toggleBackgroundPlayback,
                        activeTrackColor: AppColors.primary,
                      ),
                      onTap: () => _toggleBackgroundPlayback(!_isBackgroundPlaybackEnabled),
                    ),
                    _divider(),
                    _SettingTile(
                      icon: Icons.description_outlined,
                      iconColor: AppColors.muted,
                      title: '이용약관',
                      subtitle: '서비스 이용약관',
                      onTap: () => _showTermsSheet(context),
                    ),
                    _divider(),
                    _SettingTile(
                      icon: Icons.shield_outlined,
                      iconColor: AppColors.muted,
                      title: '개인정보 처리방침',
                      subtitle: '개인정보 수집 및 처리 내용',
                      onTap: () => _showPrivacySheet(context),
                    ),
                    _divider(),
                    _SettingTile(
                      icon: Icons.info_outline_rounded,
                      iconColor: AppColors.primary,
                      title: '버전',
                      subtitle: '현재 앱 버전',
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.primarySurface,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(_appVersion, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primary)),
                      ),
                      onTap: () => _showPlaceholder(context, '버전'),
                    ),
                  ],
                ),
              )),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _divider() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 18),
    child: Divider(height: 1, color: AppColors.divider),
  );
}

// ── 퀵 타일 (상단 3개 정사각 카드) ──
class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.icon,
    required this.label,
    required this.gradient,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final LinearGradient gradient;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.divider),
            boxShadow: [
              BoxShadow(color: AppColors.primary.withValues(alpha: 0.04), blurRadius: 10, offset: const Offset(0, 3)),
            ],
          ),
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: gradient,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 6, offset: const Offset(0, 3)),
                      ],
                    ),
                    child: Icon(icon, color: Colors.white, size: 22),
                  ),
                  if (badge != null)
                    Positioned(
                      top: -4,
                      right: -8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF374151)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 섹션 라벨 ──
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: AppColors.muted.withValues(alpha: 0.5),
          letterSpacing: 1.5,
        ),
      ),
    );
  }
}

// ── 설정 타일 (리스트 아이템) ──
class _SettingTile extends StatelessWidget {
  const _SettingTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 20),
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
              if (trailing != null)
                trailing!
              else
                const Icon(Icons.chevron_right_rounded, color: AppColors.mutedLight, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}
