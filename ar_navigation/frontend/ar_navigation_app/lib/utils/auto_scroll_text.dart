import 'dart:async';
import 'package:flutter/material.dart';

/// 텍스트가 영역을 넘으면 자동으로 좌→우 스크롤하는 위젯.
/// 넘지 않으면 그냥 정적으로 표시합니다.
class AutoScrollText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final int maxLines;
  final Duration pauseDuration;
  final Duration scrollDuration;

  const AutoScrollText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 1,
    this.pauseDuration = const Duration(seconds: 2),
    this.scrollDuration = const Duration(seconds: 4),
  });

  @override
  State<AutoScrollText> createState() => _AutoScrollTextState();
}

class _AutoScrollTextState extends State<AutoScrollText> {
  final ScrollController _scrollController = ScrollController();
  Timer? _timer;
  bool _scrollForward = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startAutoScroll());
  }

  @override
  void didUpdateWidget(covariant AutoScrollText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _scrollController.jumpTo(0);
      _timer?.cancel();
      _scrollForward = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _startAutoScroll());
    }
  }

  void _startAutoScroll() {
    _timer?.cancel();
    if (!_scrollController.hasClients) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    if (maxExtent <= 0) return; // 넘치지 않으면 스크롤 불필요

    _timer = Timer.periodic(widget.pauseDuration, (_) {
      if (!mounted || !_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      if (max <= 0) return;

      if (_scrollForward) {
        _scrollController.animateTo(
          max,
          duration: widget.scrollDuration,
          curve: Curves.easeInOut,
        );
      } else {
        _scrollController.animateTo(
          0,
          duration: widget.scrollDuration,
          curve: Curves.easeInOut,
        );
      }
      _scrollForward = !_scrollForward;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Text(
        widget.text,
        style: widget.style,
        maxLines: widget.maxLines,
        softWrap: false,
      ),
    );
  }
}
