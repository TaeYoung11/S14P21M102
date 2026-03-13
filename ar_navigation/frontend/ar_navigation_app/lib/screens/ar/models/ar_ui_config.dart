import 'package:flutter/material.dart';

enum ArGuidanceMode { subwayIndoor, subwayOutdoor, busOutdoor }

class ArUiConfig {
  final ArGuidanceMode mode;
  final String title;
  final String subtitle;
  final String infoLabel;
  final String infoValue;
  final String primaryButtonText;
  final VoidCallback onPrimaryButtonTap;
  final List<ArQuickGuideItem>? quickGuides;
  final Widget? extraOverlay; // 미니맵 등 추가 위젯

  ArUiConfig({
    required this.mode,
    required this.title,
    required this.subtitle,
    required this.infoLabel,
    required this.infoValue,
    required this.primaryButtonText,
    required this.onPrimaryButtonTap,
    this.quickGuides,
    this.extraOverlay,
  });
}

class ArQuickGuideItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  ArQuickGuideItem({
    required this.icon, 
    required this.label, 
    required this.onTap
  });
}
