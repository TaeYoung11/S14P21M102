import 'package:flutter/material.dart';

class AppColors {
  // ── 남색(네이비 블루) 계열 ──
  static const Color seed = Color(0xFF2650C8);
  static const Color scaffoldBg = Color(0xFFF3F5FA);
  static const Color primary = Color(0xFF2650C8);           // 메인: 선명한 남색
  static const Color primaryBlue = Color(0xFF1A3FA6);        // 깊은 남색
  static const Color primaryLight = Color(0xFF5A7FE6);       // 밝은 남색
  static const Color primarySurface = Color(0xFFE9EDFB);     // 남색 배경 틴트
  static const Color muted = Color(0xFF6B7280);
  static const Color mutedLight = Color(0xFF9CA3AF);
  static const Color cardBg = Colors.white;
  static const Color inputBg = Color(0xFFF2F4F9);
  static const Color inputBorder = Color(0xFFD5DAE8);
  static const Color iconMuted = Color(0xFF4B5563);
  static const Color locationTint = Color(0xFFE9EDFB);
  static const Color divider = Color(0xFFEBEEF4);
  static const Color danger = Color(0xFFEF4444);
  static const Color amber = Color(0xFFF59E0B);
  static const Color success = Color(0xFF10B981);
  static const Color teal = Color(0xFF14B8A6);
  static const Color rose = Color(0xFFF43F5E);
  static const Color violet = Color(0xFF8B5CF6);
  static const Color orange = Color(0xFFF97316);
}

class AppTextStyles {
  static const TextStyle title28Bold = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.8,
    color: Color(0xFF0F1629),
    height: 1.2,
  );
  static const TextStyle title24Bold = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.5,
    color: Color(0xFF0F1629),
  );
  static const TextStyle title20Bold = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.3,
    color: Color(0xFF0F1629),
  );
  static const TextStyle title16Bold = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: Color(0xFF0F1629),
  );
  static const TextStyle body15Bold = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: Color(0xFF1C2540),
  );
  static const TextStyle body14 = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: Color(0xFF374151),
  );
  static const TextStyle body13Bold = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: Color(0xFF1C2540),
  );
  static const TextStyle muted13 = TextStyle(
    color: AppColors.muted,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );
  static const TextStyle muted14 = TextStyle(
    color: AppColors.muted,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  static const TextStyle guideHeaderSubtitle = TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted, height: 1.4);
  static const TextStyle guideSummaryLabel = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted);
  static const TextStyle guideSummaryValue = TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.primary);
  static const TextStyle guideBullet = TextStyle(fontSize: 13, fontWeight: FontWeight.w500, height: 1.45, color: AppColors.iconMuted);

  static const TextStyle white20Bold = TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3);
  static const TextStyle white16Bold = TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700);
  static const TextStyle white12SemiBold = TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600);
  static const TextStyle body12Muted = TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.normal);
  static const TextStyle white16 = TextStyle(fontSize: 16, color: Colors.white, fontWeight: FontWeight.w600);
}

class AppGradients {
  // ── 메인: 밝은 남색 → 남색 ──
  static const LinearGradient primary = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF5A7FE6), Color(0xFF2650C8)],
  );
  static const LinearGradient teal = LinearGradient(
    colors: [Color(0xFF2DD4BF), Color(0xFF14B8A6)],
  );
  static const LinearGradient rose = LinearGradient(
    colors: [Color(0xFFFB7185), Color(0xFFF43F5E)],
  );
  static const LinearGradient amber = LinearGradient(
    colors: [Color(0xFFFBBF24), Color(0xFFF59E0B)],
  );
  static const LinearGradient violet = LinearGradient(
    colors: [Color(0xFFA78BFA), Color(0xFF8B5CF6)],
  );
  static const LinearGradient sky = LinearGradient(
    colors: [Color(0xFF7DD3FC), Color(0xFF38BDF8)],
  );
  static const LinearGradient emerald = LinearGradient(
    colors: [Color(0xFF34D399), Color(0xFF10B981)],
  );
  static const LinearGradient orange = LinearGradient(
    colors: [Color(0xFFFB923C), Color(0xFFF97316)],
  );
  static const LinearGradient slate = LinearGradient(
    colors: [Color(0xFF9CA3AF), Color(0xFF6B7280)],
  );
}

class AppDecorations {
  static BoxDecoration card({double radius = 22}) => BoxDecoration(
    color: AppColors.cardBg,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(color: const Color(0xFF2650C8).withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 6)),
      BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 2)),
    ],
  );

  static BoxDecoration cardElevated({double radius = 22}) => BoxDecoration(
    color: AppColors.cardBg,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(color: const Color(0xFF2650C8).withValues(alpha: 0.14), blurRadius: 28, offset: const Offset(0, 10)),
      BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.04), blurRadius: 8, offset: const Offset(0, 2)),
    ],
  );

  static BoxDecoration permissionCard = BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(32),
    boxShadow: [
      BoxShadow(color: const Color(0xFF0F1629).withValues(alpha: 0.14), blurRadius: 40, offset: const Offset(0, 12)),
    ],
  );
  static BoxDecoration guideSummaryCard = BoxDecoration(color: const Color(0xFFF2F4FA), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFD5DAE8)));
  static BoxDecoration guideSectionCard = BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFD5DAE8)));
  static BoxDecoration guideNumberBadge = BoxDecoration(
    gradient: AppGradients.primary,
    borderRadius: BorderRadius.circular(8),
  );
  static BoxDecoration guideBulletMarker = BoxDecoration(color: AppColors.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99));

  static BoxDecoration notice = BoxDecoration(
    color: const Color(0xFF0F1629).withValues(alpha: 0.84),
    borderRadius: BorderRadius.circular(16),
  );
  static BoxDecoration arBadge = BoxDecoration(color: Colors.black.withValues(alpha: 0.54), borderRadius: BorderRadius.circular(20));
  static BoxDecoration miniMapBox = BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(15), color: Colors.grey[300]);
  static BoxDecoration infoPanel = const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(28)));
}

class AppTheme {
  static ThemeData get light => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      surface: AppColors.scaffoldBg,
    ),
    scaffoldBackgroundColor: AppColors.scaffoldBg,
    splashFactory: InkSparkle.splashFactory,
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: Colors.white,
      elevation: 0,
      selectedItemColor: AppColors.primary,
      unselectedItemColor: AppColors.mutedLight,
      type: BottomNavigationBarType.fixed,
      selectedLabelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: -0.2),
      unselectedLabelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF0F1629)),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.divider, thickness: 1, space: 0),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
