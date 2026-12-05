/// Audio visualizer widget for the player.
///
/// Renders a frequency-domain waveform from the audio engine's FFT data.
/// The bars bounce to the music in real time, giving a visual representation
/// of the current sound spectrum.
///
/// Based on Namida's animating thumbnail & particles and Riff's WebGL/canvas
/// visualizers. Pure Dart — no native dependency, works on all platforms.
///
/// [waveData] should be updated from the audio handler on each frame while
/// playing. The widget interpolates between frames for smooth motion.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// A bouncing audio wave visualizer.
///
/// [data] is a list of amplitude values (0.0–1.0), one per bar. [count]
/// controls how many bars are drawn. [color] is the bar color; when null the
/// theme's accent color is used.
///
/// The widget animates between the previous and current data set so the bars
/// don't jump abruptly when the audio thread updates at a lower rate than the
/// display refresh.
class AudioVisualizer extends StatefulWidget {
  const AudioVisualizer({
    super.key,
    required this.data,
    this.count = 8,
    this.color,
    this.height = 48.0,
    this.barWidth = 4.0,
    this.barGap = 2.0,
    this.baseHeight = 4.0,
  });

  /// Normalized amplitude values (0.0–1.0), one per frequency band.
  final List<double> data;

  /// Number of bars to draw.
  final int count;

  /// Bar color; defaults to the theme's accent color.
  final Color? color;

  /// Total height of the visualizer area.
  final double height;

  /// Width of each bar.
  final double barWidth;

  /// Gap between bars.
  final double barGap;

  /// Minimum bar height (always visible floor).
  final double baseHeight;

  @override
  State<AudioVisualizer> createState() => _AudioVisualizerState();
}

class _AudioVisualizerState extends State<AudioVisualizer>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  final List<double> _previous = <double>[];
  final List<double> _current = <double>[];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 80),
    )..addListener(() {
        setState(() {}); // interpolate between previous and current
      });
    _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant AudioVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newData = widget.data;
    if (newData.length != _current.length) {
      _previous.clear();
      _current.clear();
      _current.addAll(List.filled(newData.length, 0.0));
    }
    _previous
      ..clear()
      ..addAll(_current);
    _current
      ..clear()
      ..addAll(newData);
    _controller
      ..value = 0.0
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _interpolated(int i) {
    if (i >= _current.length) return 0.0;
    final prev = _previous.length > i ? _previous[i] : 0.0;
    final curr = _current[i];
    return prev + (curr - prev) * _controller.value;
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ??
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        Theme.of(context).colorScheme.primary;

    return SizedBox(
      height: widget.height,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(widget.count, (i) {
          final t = _interpolated(i.clamp(0, widget.data.length - 1));
          final barHeight = widget.baseHeight +
              (widget.height - widget.baseHeight) * t.clamp(0.0, 1.0);
          return Container(
            width: widget.barWidth,
            height: barHeight,
            margin: EdgeInsets.symmetric(horizontal: widget.barGap / 2),
            decoration: BoxDecoration(
              color: color.withValues(
                alpha: 0.4 + 0.6 * t.clamp(0.0, 1.0),
              ),
              borderRadius: BorderRadius.circular(widget.barWidth / 2),
            ),
          );
        }),
      ),
    );
  }
}

/// A circular audio visualizer that radiates from the center.
///
/// Useful as a behind-the-cover animation in the now-playing screen.
class AudioVisualizerCircle extends StatefulWidget {
  const AudioVisualizerCircle({
    super.key,
    required this.data,
    this.size = 64.0,
    this.color,
    this.barCount = 16,
  });

  final List<double> data;
  final double size;
  final Color? color;
  final int barCount;

  @override
  State<AudioVisualizerCircle> createState() => _AudioVisualizerCircleState();
}

class _AudioVisualizerCircleState extends State<AudioVisualizerCircle>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  final List<double> _previous = <double>[];
  final List<double> _current = <double>[];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
    )..addListener(() {
        setState(() {});
      });
    _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant AudioVisualizerCircle oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newData = widget.data;
    if (newData.length != _current.length) {
      _previous.clear();
      _current.clear();
      _current.addAll(List.filled(newData.length, 0.0));
    }
    _previous..clear()..addAll(_current);
    _current..clear()..addAll(newData);
    _controller..value = 0.0..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ??
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        Theme.of(context).colorScheme.primary;
    final radius = widget.size / 2;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: CustomPaint(
        painter: _CircleWavePainter(
          data: _current,
          previous: _previous,
          t: _controller.value,
          color: color,
          radius: radius,
          barCount: widget.barCount,
        ),
      ),
    );
  }
}

/// Paints a circular wave around the center.
class _CircleWavePainter extends CustomPainter {
  _CircleWavePainter({
    required this.data,
    required this.previous,
    required this.t,
    required this.color,
    required this.radius,
    required this.barCount,
  });

  final List<double> data;
  final List<double> previous;
  final double t;
  final Color color;
  final double radius;
  final int barCount;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (var i = 0; i < barCount; i++) {
      final angle = (2 * math.pi / barCount) * i;
      final idx = i.clamp(0, data.length - 1);
      final prev = previous.length > idx ? previous[idx] : 0.0;
      final curr = data[idx];
      final value = prev + (curr - prev) * t.clamp(0.0, 1.0);

      final start = center;
      final end = Offset(
        center.dx + math.cos(angle) * radius * value.clamp(0.0, 1.0),
        center.dy + math.sin(angle) * radius * value.clamp(0.0, 1.0),
      );

      final paint = Paint()
        ..color = color.withValues(
          alpha: 0.3 + 0.7 * value.clamp(0.0, 1.0),
        )
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(start, end, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CircleWavePainter old) =>
      old.t != t || old.data != data;
}
