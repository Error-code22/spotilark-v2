import 'dart:async';

import 'package:flutter/material.dart';

/// Single-line text that scrolls itself when it overflows its box, then eases
/// back to the start — the "now playing" ticker the reference player's mini bar
/// uses for long song titles.
///
/// The text holds at the start, scrolls at [speed] until its tail is readable,
/// holds at the end, then returns over a short fixed duration. When the text
/// fits, or when [enabled] is false (the shell is morphing, where a moving
/// title would fight the layout), it renders a plain ellipsised [Text].
///
/// The cycle is driven by [Timer]s and a forward/reverse controller, so it
/// parks on frame-free holds: widget tests can still `pumpAndSettle` and the
/// app doesn't burn a frame budget while the title rests.
class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.text,
    required this.style,
    this.enabled = true,
    this.startDelay = const Duration(milliseconds: 900),
    this.pause = const Duration(milliseconds: 2400),
    this.speed = 26,
  });

  final String text;
  final TextStyle style;

  /// When false, the text is static (used while the player morphs).
  final bool enabled;

  /// Quiet time before the first scroll so the start of the title is readable.
  final Duration startDelay;

  /// Hold at the end of the title and again after the return.
  final Duration pause;

  /// Scroll speed in logical pixels per second.
  final double speed;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  static const _returnDuration = Duration(milliseconds: 420);
  static const _returnSettle = Duration(milliseconds: 460);

  late final AnimationController _controller;

  Timer? _timer;
  double _distance = 0;
  bool _active = false;

  /// Text + measured overflow + enabled state, so build only re-syncs on a real
  /// change (the shell rebuilds on every morph tick).
  String? _signature;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
      reverseDuration: _returnDuration,
    )..addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _timer?.cancel();
    _timer = Timer(widget.pause, () {
      if (!mounted || !_active) return;
      _controller.reverse();
      _timer = Timer(_returnSettle, () {
        if (!mounted || !_active) return;
        _timer = Timer(widget.pause, _forward);
      });
    });
  }

  void _forward() {
    if (!mounted || !_active) return;
    _controller.forward();
  }

  void _activate(double overflow) {
    _timer?.cancel();
    _controller.stop();
    _controller.value = 0;
    _active = true;
    _distance = overflow;
    final ms = (overflow / widget.speed * 1000).round().clamp(1200, 12000);
    _controller.duration = Duration(milliseconds: ms);
    _timer = Timer(widget.startDelay, _forward);
  }

  void _deactivate() {
    _timer?.cancel();
    _timer = null;
    _controller.stop();
    _controller.value = 0;
    _active = false;
    _distance = 0;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final overflow = painter.width - constraints.maxWidth;

        if (!widget.enabled || overflow <= 0.5) {
          if (_active) {
            _active = false;
            _signature = null;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _deactivate();
            });
          }
          return Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          );
        }

        final signature = '${widget.text}|${overflow.round()}|${widget.enabled}';
        if (signature != _signature) {
          _signature = signature;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _activate(overflow);
          });
        }

        return ClipRect(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => Transform.translate(
              offset: Offset(-_distance * _controller.value, 0),
              child: child,
            ),
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              maxWidth: double.infinity,
              child: Text(
                widget.text,
                maxLines: 1,
                softWrap: false,
                style: widget.style,
              ),
            ),
          ),
        );
      },
    );
  }
}
