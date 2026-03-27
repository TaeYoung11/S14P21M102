import 'package:flutter/material.dart';

class AppColors {
  static const Color seed = Color(0xFF8CB8FF);
  static const Color scaffoldBg = Color(0xFFF5F7FB);
  static const Color primary = Color(0xFF2563EB);
  static const Color primaryBlue = Color(0xFF1D4ED8);
  static const Color primaryLight = Color(0xFF3B82F6);
  static const Color primarySurface = Color(0xFFEFF6FF);
  static const Color muted = Color(0xFF6B7280);
  static const Color mutedLight = Color(0xFF9CA3AF);
  static const Color cardBg = Colors.white;
  static const Color inputBg = Color(0xFFF8FAFC);
  static const Color inputBorder = Color(0xFFE2E8F0);
  static const Color iconMuted = Color(0xFF475569);
  static const Color locationTint = Color(0xFFEFF6FF);
  static const Color divider = Color(0xFFF1F5F9);
  static const Color danger = Color(0xFFEF4444);
  static const Color amber = Color(0xFFF59E0B);
  static const Color success = Color(0xFF10B981);
}

class AppTextStyles {
  static const TextStyle title24Bold = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.5,
    color: Color(0xFF0F172A),
  );
  static const TextStyle title20Bold = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.3,
    color: Color(0xFF0F172A),
  );
  static const TextStyle title16Bold = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: Color(0xFF0F172A),
  );
  static const TextStyle body15Bold = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: Color(0xFF1E293B),
  );
  static const TextStyle body14 = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: Color(0xFF334155),
  );
  static const TextStyle body13Bold = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: Color(0xFF1E293B),
  );
  static const TextStyle muted13 = TextStyle(
    color: AppColors.muted,
    fontSize: 13,
    fontWeight: FontWeight.w400,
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

class AppDecorations {
  static BoxDecoration card({double radius = 20}) => BoxDecoration(
    color: AppColors.cardBg,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(color: const Color(0xFF64748B).withValues(alpha: 0.06), blurRadius: 20, offset: const Offset(0, 4)),
      BoxShadow(color: const Color(0xFF64748B).withValues(alpha: 0.04), blurRadius: 6, offset: const Offset(0, 2)),
    ],
  );

  static BoxDecoration cardElevated({double radius = 20}) => BoxDecoration(
    color: AppColors.cardBg,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(color: const Color(0xFF64748B).withValues(alpha: 0.10), blurRadius: 24, offset: const Offset(0, 8)),
      BoxShadow(color: const Color(0xFF64748B).withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2)),
    ],
  );

  static BoxDecoration permissionCard = BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(28),
    boxShadow: [
      BoxShadow(color: const Color(0xFF1E293B).withValues(alpha: 0.12), blurRadius: 32, offset: const Offset(0, 8)),
    ],
  );
  static BoxDecoration guideSummaryCard = BoxDecoration(color: const Color(0xFFF8FAFF), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE2E8F0)));
  static BoxDecoration guideSectionCard = BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE2E8F0)));
  static BoxDecoration guideNumberBadge = BoxDecoration(
    gradient: const LinearGradient(colors: [Color(0xFF3B82F6), Color(0xFF2563EB)]),
    borderRadius: BorderRadius.circular(8),
  );
  static BoxDecoration guideBulletMarker = BoxDecoration(color: AppColors.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99));

  static BoxDecoration notice = BoxDecoration(
    color: const Color(0xFF1E293B).withValues(alpha: 0.80),
    borderRadius: BorderRadius.circular(14),
  );
  static BoxDecoration arBadge = BoxDecoration(color: Colors.black.withValues(alpha: 0.54), borderRadius: BorderRadius.circular(20));
  static BoxDecoration miniMapBox = BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(15), color: Colors.grey[300]);
  static BoxDecoration infoPanel = const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(25)));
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
      selectedLabelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: -0.2),
      unselectedLabelStyle: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.divider, thickness: 1, space: 0),
  );
}
