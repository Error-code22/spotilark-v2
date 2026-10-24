import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/utils/format.dart';

/// Full-player progress control: a deterministic, SoundCloud-style waveform
/// with the played portion filled in the accent colour.
///
/// The waveform is a **visual** representation, not decoded PCM. Bar heights
/// are seeded from the track id, so a track always draws the same shape and
/// changing tracks visibly changes it — without rasterising audio during
/// playback. This keeps the control cheap on a phone and matches the reference
/// player's behaviour.
///
/// Interaction mirrors [PlayerSeekBar]: tap to seek, drag to scrub. While the
/// finger is down the local target leads; the audio seek is committed once on
/// release rather than on every drag frame (which used to turn a slow drag into
/// dozens of engine seeks and made the position indicator stutter).
class WaveformSeekBar extends StatefulWidget {
  const WaveformSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.trackId,
    required this.onSeek,
    required this.accent,
    this.height = 56,
    this.barCount = 75,
    this.barGap = 2.5,
  });

  final Duration position;
  final Duration duration;

  /// Stable seed for the bar pattern. The MediaItem id (a content URI) is the
  /// natural choice; an empty string still draws a usable pattern.
  final String trackId;

  final ValueChanged<Duration> onSeek;
  final Color accent;
  final double height;
  final int barCount;
  final double barGap;

  @override
  State<WaveformSeekBar> createState() => _WaveformSeekBarState();
}

class _WaveformSeekBarState extends State<WaveformSeekBar> {
  /// Scrub target while the finger is down; null = follow playback.
  double? _dragFraction;
  late List<double> _bars;

  @override
  void initState() {
    super.initState();
    _bars = _generateBars(widget.trackId, widget.barCount);
  }

  @override
  void didUpdateWidget(WaveformSeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackId != widget.trackId ||
        oldWidget.barCount != widget.barCount) {
      _bars = _generateBars(widget.trackId, widget.barCount);
    }
  }

  double get _playbackFraction {
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return 0;
    final raw = widget.position.inMilliseconds / total;
    return raw.isFinite ? raw.clamp(0.0, 1.0) : 0.0;
  }

  double get _shownFraction => _dragFraction ?? _playbackFraction;

  void _setFraction(double fraction, double width) {
    if (widget.duration <= Duration.zero || width <= 0) return;
    setState(() => _dragFraction = (fraction / width).clamp(0.0, 1.0));
  }

  void _commit() {
    final fraction = _dragFraction;
    if (fraction == null) return;
    setState(() => _dragFraction = null);
    if (widget.duration <= Duration.zero) return;
    widget.onSeek(
      Duration(
        milliseconds: (widget.duration.inMilliseconds * fraction).round(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _shownFraction;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Semantics(
              label: 'Seek',
              value: '${formatClock(widget.position)} of '
                  '${formatClock(widget.duration)}',
              slider: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _setFraction(d.localPosition.dx, width),
                onTapUp: (_) => _commit(),
                onTapCancel: () => setState(() => _dragFraction = null),
                onHorizontalDragStart: (d) =>
                    _setFraction(d.localPosition.dx, width),
                onHorizontalDragUpdate: (d) =>
                    _setFraction(d.localPosition.dx, width),
                onHorizontalDragEnd: (_) => _commit(),
                onHorizontalDragCancel: () =>
                    setState(() => _dragFraction = null),
                child: SizedBox(
                  height: widget.height,
                  width: width,
                  child: CustomPaint(
                    painter: _WaveformPainter(
                      bars: _bars,
                      progress: shown,
                      showPlayhead: _dragFraction != null || shown > 0,
                      activeColor: widget.accent,
                      inactiveColor: scheme.onSurface.withValues(alpha: 0.28),
                      gap: widget.barGap,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              formatClock(_shownDuration(shown)),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              formatClock(widget.duration),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Duration _shownDuration(double fraction) => _dragFraction == null
      ? widget.position
      : Duration(
          milliseconds: (widget.duration.inMilliseconds * fraction).round(),
        );
}

/// FNV-1a so the same track id produces the same waveform on every launch
/// (Dart's `String.hashCode` is not stable across runs).
int _seedFor(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

List<double> _generateBars(String seed, int count) {
  if (count <= 0) return const [];
  final rng = math.Random(_seedFor(seed));
  return List<double>.generate(count, (i) {
    final envelope = math.sin(i / count * math.pi);
    final raw = 0.15 + rng.nextDouble() * 0.85;
    return (raw * 0.6 + envelope * 0.4).clamp(0.1, 1.0);
  });
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.bars,
    required this.progress,
    required this.showPlayhead,
    required this.activeColor,
    required this.inactiveColor,
    required this.gap,
  });

  final List<double> bars;
  final double progress;
  final bool showPlayhead;
  final Color activeColor;
  final Color inactiveColor;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty || size.width <= 0 || size.height <= 0) return;

    final totalGap = (bars.length - 1) * gap;
    final barWidth = math.max(1.0, (size.width - totalGap) / bars.length);
    final playedX = size.width * progress.clamp(0.0, 1.0);
    final paint = Paint();

    for (var i = 0; i < bars.length; i++) {
      final x = i * (barWidth + gap);
      final barHeight = math.max(2.0, bars[i] * (size.height - 4));
      final y = (size.height - barHeight) / 2;
      final mid = x + barWidth / 2;

      paint.color = mid < playedX ? activeColor : inactiveColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, barWidth, barHeight),
          Radius.circular(math.min(2.0, barWidth / 2)),
        ),
        paint,
      );
    }

    if (showPlayhead) {
      paint.color = activeColor.withValues(alpha: 0.9);
      canvas.drawRect(
        Rect.fromLTWH(
          (playedX - 1).clamp(0.0, math.max(0.0, size.width - 2)),
          0,
          2,
          size.height,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.showPlayhead != showPlayhead ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.gap != gap ||
        !_sameBars(oldDelegate.bars, bars);
  }

  static bool _sameBars(List<double> a, List<double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
