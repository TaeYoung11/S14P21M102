import 'package:flutter/material.dart';

class RouteCard extends StatelessWidget {
  const RouteCard({
    super.key,
    required this.destinationLabel,
    required this.onSearchDestination,
    required this.onAddFavoriteDestination,
    required this.onOpenRouteSelection,
  });

  final String destinationLabel;
  final VoidCallback onSearchDestination;
  final VoidCallback onAddFavoriteDestination;
  final VoidCallback onOpenRouteSelection;

  @override
  Widget build(BuildContext context) {
    final displayDestination = destinationLabel.trim().isEmpty
        ? '강남구 역삼동'
        : destinationLabel;

    return Row(
      children: [
        Expanded(
          child: _SearchBar(
            value: displayDestination,
            onTap: onSearchDestination,
          ),
        ),
        const SizedBox(width: 10),
        _FavoriteButton(onPressed: onAddFavoriteDestination),
        const SizedBox(width: 8),
        _DirectionButton(onPressed: onOpenRouteSelection),
      ],
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 39,
      height: 39,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFFFFF2CF),
          foregroundColor: const Color(0xFFE1A900),
          elevation: 0,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          padding: const EdgeInsets.all(0),
        ),
        child: const Icon(Icons.star_rounded, size: 20),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.value, required this.onTap});

  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFE9E9E9),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          height: 39,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              const Icon(Icons.search_rounded, size: 21, color: Colors.black87),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF646464),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DirectionButton extends StatelessWidget {
  const _DirectionButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 39,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF2D6FDE),
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        ),
        child: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.turn_right_rounded, size: 15),
              SizedBox(height: 1),
              Text(
                '길찾기',
                style: TextStyle(fontSize: 7, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
