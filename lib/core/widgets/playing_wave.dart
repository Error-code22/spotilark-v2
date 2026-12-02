import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Lark's animated "now playing" wave: four rounded bars bouncing in place.
///
/// Shown over the current track's cover (song rows) and in the queue's
/// leading slot. [animate] follows the transport state so a paused player
/// freezes the bars instead of pretending to play.
class PlayingWave extends StatefulWidget {
  const PlayingWave({
    super.key,
    this.size = 20,
    this.color,
    this.animate = true,
  });

  /// Side of the square the bars are painted into.
  final double size;

  /// Bar colour; defaults to the theme's primary (the app accent).
  final Color? color;

  /// When false the bars hold their current heights (paused transport).
  final bool animate;

  @override
  State<PlayingWave> createState() => _PlayingWaveState();
}

class _PlayingWaveState extends State<PlayingWave>
    with SingleTickerProviderStateMixin {
  // One bar cycle. 900 ms reads as "playing" without strobing; Lark's list
  // indicator runs at a similar cadence.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant PlayingWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate == oldWidget.animate) return;
    if (widget.animate) {
      _controller.repeat();
    } else {
      // stop() keeps the current value: the bars freeze mid-bounce, exactly
      // how a paused equalizer reads.
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => CustomPaint(
              painter: _WavePainter(progress: _controller.value, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  const _WavePainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  /// Per-bar phase offsets keep the row from pulsing as one block.
  static const _phases = [0.0, 0.38, 0.72, 0.18];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..color = color;
    final barWidth = size.width * 0.16;
    final gap = (size.width - barWidth * _phases.length) / (_phases.length - 1);
    for (var i = 0; i < _phases.length; i++) {
      final wave = 0.5 + 0.5 * math.sin(2 * math.pi * (progress + _phases[i]));
      final height = size.height * (0.28 + 0.72 * wave);
      final left = i * (barWidth + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, size.height - height, barWidth, height),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
