import 'package:flutter/material.dart';
import '../../../css_style.dart';

class LocationCard extends StatelessWidget {
  const LocationCard({super.key, required this.locationText});

  final String locationText;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: AppDecorations.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('현재 위치', style: AppTextStyles.body15Bold),
          const SizedBox(height: 2),
          Text(
            locationText,
            style: AppTextStyles.caption10Bold,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
