import 'package:flutter/material.dart';
import '../../../css_style.dart';

class RouteCard extends StatelessWidget {
  const RouteCard({
    super.key,
    required this.startLabel,
    required this.destinationLabel,
    required this.onSearchStart,
    required this.onSearchDestination,
  });

  final String startLabel;
  final String destinationLabel;
  final VoidCallback onSearchStart;
  final VoidCallback onSearchDestination;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: AppDecorations.card(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(child: Text('경로 찾기', style: AppTextStyles.title20Bold)),
          const SizedBox(height: 12),
          _InputRow(
            label: '출발지점',
            value: startLabel,
            onSearch: onSearchStart,
          ),
          const SizedBox(height: 8),
          _InputRow(
            label: '도착지점',
            value: destinationLabel,
            onSearch: onSearchDestination,
          ),
        ],
      ),
    );
  }
}

class _InputRow extends StatelessWidget {
  const _InputRow({
    required this.label,
    required this.value,
    required this.onSearch,
  });

  final String label;
  final String value;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 100,
          child: Text(label, style: AppTextStyles.body15Bold),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: AppDecorations.input,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    style: AppTextStyles.body13Bold,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: onSearch,
                  borderRadius: BorderRadius.circular(20),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.search_rounded,
                      size: 28,
                      color: AppColors.iconMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
