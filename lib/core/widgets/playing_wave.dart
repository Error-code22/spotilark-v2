import 'dart:async';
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

  /// How often the bars step while playing. Deliberately much slower than the
  /// display refresh: a 60 fps repeating ticker here keeps Flutter producing a
  /// full window frame forever, which pegs integrated GPUs on Windows for a
  /// tiny decorative indicator. 10 fps still reads as a lively bounce.
  static const Duration tickInterval = Duration(milliseconds: 100);

  /// One full bar cycle.
  static const Duration cycle = Duration(milliseconds: 900);

  @override
  State<PlayingWave> createState() => _PlayingWaveState();
}

class _PlayingWaveState extends State<PlayingWave> {
  Timer? _timer;
  double _progress = 0;

  void _start() {
    if (_timer != null) return;
    _timer = Timer.periodic(PlayingWave.tickInterval, (_) {
      if (!mounted) return;
      setState(() {
        _progress =
            (_progress +
                PlayingWave.tickInterval.inMilliseconds /
                    PlayingWave.cycle.inMilliseconds) %
            1.0;
      });
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void initState() {
    super.initState();
    if (widget.animate) _start();
  }

  @override
  void didUpdateWidget(covariant PlayingWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate == oldWidget.animate) return;
    if (widget.animate) {
      _start();
    } else {
      // Keep _progress: the bars freeze mid-bounce, exactly how a paused
      // equalizer reads.
      _stop();
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _WavePainter(progress: _progress, color: color),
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
