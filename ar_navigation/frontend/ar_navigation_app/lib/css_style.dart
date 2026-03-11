import 'package:flutter/material.dart';

class AppColors {
  static const Color seed = Color(0xFF8ECFA8);
  static const Color scaffoldBg = Color(0xFFEFF8F1);

  static const Color primary = Color(0xFF2E8C63);
  static const Color primaryBlue = Color(0xFF0351C1);
  static const Color muted = Color(0xFF7A7A7A);

  static const Color cardBg = Colors.white;
  static const Color inputBg = Color(0xFFF3F6F3);
  static const Color inputBorder = Color(0xFFE3E7E3);
  static const Color iconMuted = Color(0xFF5C605C);
  static const Color locationTint = Color(0xFFE9F4EE);
}

class AppTextStyles {
  static const TextStyle navSelected = TextStyle(
    fontWeight: FontWeight.w700,
    fontSize: 12,
  );

  static const TextStyle navUnselected = TextStyle(fontSize: 12);

  static const TextStyle title20Bold = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w800,
  );

  static const TextStyle white20Bold = TextStyle(
    color: Colors.white,
    fontSize: 20,
    fontWeight: FontWeight.w800,
  );

  static const TextStyle body15Bold = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );

  static const TextStyle body13Bold = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
  );

  static const TextStyle caption10Bold = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w800,
  );

  static const TextStyle white12SemiBold = TextStyle(
    color: Colors.white,
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle title16Bold = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w800,
  );

  static const TextStyle white18 = TextStyle(color: Colors.white, fontSize: 18);

  static final TextStyle muted13 = TextStyle(
    color: Colors.grey[600],
    fontSize: 13,
  );

  static const TextStyle white16 = TextStyle(fontSize: 16, color: Colors.white);

  static const TextStyle guideHeaderSubtitle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: AppColors.muted,
    height: 1.4,
  );

  static const TextStyle guideSummaryLabel = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: AppColors.muted,
  );

  static const TextStyle guideSummaryValue = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w800,
    color: AppColors.primary,
  );

  static const TextStyle guideBullet = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.45,
    color: AppColors.iconMuted,
  );

  static const TextStyle body12Muted = TextStyle(
    fontSize: 12,
    color: AppColors.muted, // 혹은 Colors.grey
    fontWeight: FontWeight.normal,
  );
    static const TextStyle white16Bold = TextStyle(
    color: Colors.white,
    fontSize: 16,
    fontWeight: FontWeight.w700, // 혹은 w800
  );
  static const TextStyle white16Bold800 = TextStyle(
    color: Colors.white,
    fontSize: 16,
    fontWeight: FontWeight.w800,
  );
}

class AppDecorations {
  static BoxDecoration topRoundedNav = BoxDecoration(
    borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(0.08), // 변경
        blurRadius: 16,
        offset: const Offset(0, -2),
      ),
    ],
  );

  static BoxDecoration card({double radius = 16}) => BoxDecoration(
    color: AppColors.cardBg.withOpacity(0.96), // 변경
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(0.08), // 변경
        blurRadius: 12,
        offset: const Offset(0, 4),
      ),
    ],
  );

  static BoxDecoration input = BoxDecoration(
    color: AppColors.inputBg,
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: AppColors.inputBorder),
  );

  static BoxDecoration notice = BoxDecoration(
    color: Colors.black.withValues(alpha: 0.68),
    borderRadius: BorderRadius.circular(12),
  );

  static BoxDecoration permissionCard = BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(28),
  );

  static BoxDecoration arBadge = BoxDecoration(
    color: Colors.black54,
    borderRadius: BorderRadius.circular(20),
  );

  static BoxDecoration miniMapBox = BoxDecoration(
    border: Border.all(color: Colors.white, width: 2),
    borderRadius: BorderRadius.circular(15),
    color: Colors.grey[300],
  );

  static BoxDecoration infoPanel = const BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
  );

  static BoxDecoration proximityAlert = BoxDecoration(
    color: Colors.blue[800],
    borderRadius: BorderRadius.circular(15),
  );

  static BoxDecoration guideSummaryCard = BoxDecoration(
    color: const Color(0xFFF7FBF8),
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: const Color(0xFFDDEBE2)),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.03),
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ],
  );

  static BoxDecoration guideSectionCard = BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: const Color(0xFFE2EAE4)),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.04),
        blurRadius: 10,
        offset: const Offset(0, 3),
      ),
    ],
  );

  static BoxDecoration guideNumberBadge = BoxDecoration(
    gradient: const LinearGradient(
      colors: [Color(0xFF39A06B), Color(0xFF2E8C63)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    borderRadius: BorderRadius.circular(7),
  );

  static BoxDecoration guideBulletMarker = BoxDecoration(
    color: AppColors.primary.withValues(alpha: 0.15),
    borderRadius: BorderRadius.circular(99),
  );
}

class AppTheme {
  static ThemeData get light => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.seed),
    scaffoldBackgroundColor: AppColors.scaffoldBg,
  );
}
