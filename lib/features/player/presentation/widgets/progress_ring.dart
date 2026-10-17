import 'package:flutter/material.dart';

/// The thin progress ring that circles the minibar's play button — Lark's
/// `CircleRingProgress#progress_mini_circular` (Screen-Spec §4). Progress
/// ticks come from `positionTickerProvider`; this widget is pure paint.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.progress,
    required this.color,
    required this.size,
    required this.child,
  });

  /// 0.0–1.0 (clamped). NaN/∞-safe.
  final double progress;
  final Color color;

  /// Outer diameter; stroke is 2 logical px.
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          progress: progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0,
          color: color,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide / 2) - 1; // 1px inset for the stroke
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color.withValues(alpha: 0.20);

    canvas.drawCircle(center, radius, track);

    if (progress <= 0) return;

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = color;

    // Start at 12 o'clock, sweep clockwise.
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -1.5707963267948966,
      6.283185307179586 * progress,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color;
}
