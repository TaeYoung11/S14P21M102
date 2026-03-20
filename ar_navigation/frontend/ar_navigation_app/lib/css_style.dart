import 'package:flutter/material.dart';

class AppColors {
  static const Color seed = Color(0xFF8CB8FF);
  static const Color scaffoldBg = Color(0xFFEFF4FF);
  static const Color primary = Color(0xFF1F67D8);
  static const Color primaryBlue = Color(0xFF0351C1);
  static const Color muted = Color(0xFF7A7A7A);
  static const Color cardBg = Colors.white;
  static const Color inputBg = Color(0xFFF2F6FF);
  static const Color inputBorder = Color(0xFFDCE6FA);
  static const Color iconMuted = Color(0xFF5C605C);
  static const Color locationTint = Color(0xFFEAF2FF);
}

class AppTextStyles {
  static const TextStyle title20Bold = TextStyle(fontSize: 20, fontWeight: FontWeight.w800);
  static const TextStyle title16Bold = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
  static const TextStyle body15Bold = TextStyle(fontSize: 15, fontWeight: FontWeight.w700);
  static const TextStyle body13Bold = TextStyle(fontSize: 13, fontWeight: FontWeight.w700);
  static const TextStyle muted13 = TextStyle(color: AppColors.muted, fontSize: 13);
  
  static const TextStyle guideHeaderSubtitle = TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.muted, height: 1.4);
  static const TextStyle guideSummaryLabel = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted);
  static const TextStyle guideSummaryValue = TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.primary);
  static const TextStyle guideBullet = TextStyle(fontSize: 13, fontWeight: FontWeight.w500, height: 1.45, color: AppColors.iconMuted);
  
  static const TextStyle white20Bold = TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800);
  static const TextStyle white16Bold = TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700);
  static const TextStyle white12SemiBold = TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600);
  static const TextStyle body12Muted = TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.normal);
  static const TextStyle white16 = TextStyle(fontSize: 16, color: Colors.white);
}

class AppDecorations {
  static BoxDecoration card({double radius = 16}) => BoxDecoration(
    color: AppColors.cardBg.withValues(alpha: 0.96),
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 12, offset: const Offset(0, 4)),
    ],
  );

  static BoxDecoration permissionCard = BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(28));
  static BoxDecoration guideSummaryCard = BoxDecoration(color: const Color(0xFFF4F8FF), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFD7E3FA)));
  static BoxDecoration guideSectionCard = BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFDDE6F7)));
  static BoxDecoration guideNumberBadge = BoxDecoration(
    gradient: const LinearGradient(colors: [Color(0xFF4A8BFF), Color(0xFF1F67D8)]),
    borderRadius: BorderRadius.circular(7),
  );
  static BoxDecoration guideBulletMarker = BoxDecoration(color: AppColors.primary.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(99));

  static BoxDecoration notice = BoxDecoration(color: Colors.black.withValues(alpha: 0.68), borderRadius: BorderRadius.circular(12));
  static BoxDecoration arBadge = BoxDecoration(color: Colors.black.withValues(alpha: 0.54), borderRadius: BorderRadius.circular(20));
  static BoxDecoration miniMapBox = BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(15), color: Colors.grey[300]);
  static BoxDecoration infoPanel = const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(25)));
}

class AppTheme {
  static ThemeData get light => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.seed),
    scaffoldBackgroundColor: AppColors.scaffoldBg,
  );
}