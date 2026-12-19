// Spotilark landscape now-playing redesign (big screens).
// Dependency-free: only Flutter. Wire the callbacks to your existing player
// state. Colors come from Theme.of(context).colorScheme, so your current
// maroon/rose theme (or dynamic artwork colors later) is picked up automatically.

import 'package:flutter/material.dart';

// ---------------------------------------------------------------------------
// 1. Thin waveform seek bar (replaces the thick one)
// ---------------------------------------------------------------------------

class ThinWaveformSeekBar extends StatefulWidget {
  const ThinWaveformSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.samples,
    this.height = 44,
    this.barWidth = 2.5,
    this.gap = 2.0,
    this.playedColor,
    this.unplayedColor,
    this.inlineLabels = false,
  });

  /// Fixed width of each time label when [inlineLabels] is true.
  static const double inlineLabelWidth = 40;

  /// Gap between each inline time label and the waveform.
  static const double inlineLabelGap = 6;

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;

  /// Normalized 0..1 amplitudes. If null, a placeholder shape is drawn.
  final List<double>? samples;

  final double height;
  final double barWidth;
  final double gap;
  final Color? playedColor;
  final Color? unplayedColor;

  /// When true the position/duration labels flank the waveform inline
  /// (`0:30 [wave] 3:00`) instead of sitting in a row beneath it. The parent
  /// must reserve [inlineLabelWidth] + [inlineLabelGap] on each side so the
  /// waveform itself stays centred.
  final bool inlineLabels;

  @override
  State<ThinWaveformSeekBar> createState() => _ThinWaveformSeekBarState();
}

class _ThinWaveformSeekBarState extends State<ThinWaveformSeekBar> {
  double? _drag; // 0..1 while the user is dragging

  double get _fraction {
    if (_drag != null) return _drag!;
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (widget.position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Duration _toDuration(double f) =>
      Duration(milliseconds: (widget.duration.inMilliseconds * f).round());

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final played = widget.playedColor ?? cs.primary;
    final unplayed =
        widget.unplayedColor ?? cs.onSurface.withValues(alpha: 0.22);
    final shownPos = _drag != null ? _toDuration(_drag!) : widget.position;

    Widget buildWave() {
      return LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth;
          double frac(double dx) => (dx / w).clamp(0.0, 1.0);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) =>
                widget.onSeek(_toDuration(frac(d.localPosition.dx))),
            onHorizontalDragStart: (d) =>
                setState(() => _drag = frac(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) =>
                setState(() => _drag = frac(d.localPosition.dx)),
            onHorizontalDragEnd: (_) {
              final f = _drag;
              setState(() => _drag = null);
              if (f != null) widget.onSeek(_toDuration(f));
            },
            child: SizedBox(
              height: widget.height,
              width: w,
              child: CustomPaint(
                painter: _WavePainter(
                  samples: widget.samples,
                  fraction: _fraction,
                  barWidth: widget.barWidth,
                  gap: widget.gap,
                  played: played,
                  unplayed: unplayed,
                ),
              ),
            ),
          );
        },
      );
    }

    if (widget.inlineLabels) {
      final labelStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      return Row(
        children: [
          SizedBox(
            width: ThinWaveformSeekBar.inlineLabelWidth,
            child: Text(
              _fmt(shownPos),
              style: labelStyle,
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.end,
            ),
          ),
          const SizedBox(width: ThinWaveformSeekBar.inlineLabelGap),
          Expanded(child: buildWave()),
          const SizedBox(width: ThinWaveformSeekBar.inlineLabelGap),
          SizedBox(
            width: ThinWaveformSeekBar.inlineLabelWidth,
            child: Text(
              _fmt(widget.duration),
              style: labelStyle,
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        buildWave(),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_fmt(shownPos), style: Theme.of(context).textTheme.bodySmall),
            Text(
              _fmt(widget.duration),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ],
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.samples,
    required this.fraction,
    required this.barWidth,
    required this.gap,
    required this.played,
    required this.unplayed,
  });

  final List<double>? samples;
  final double fraction;
  final double barWidth;
  final double gap;
  final Color played;
  final Color unplayed;

  double _value(int i, int count) {
    final s = samples;
    if (s != null && s.isNotEmpty) {
      if (s.length >= count) {
        // Downsample: max of each bucket keeps narrow peaks visible.
        final start = (i * s.length / count).floor();
        final end = (((i + 1) * s.length / count).ceil()).clamp(
          start + 1,
          s.length,
        );
        var m = 0.0;
        for (var k = start; k < end; k++) {
          if (s[k] > m) m = s[k];
        }
        return m.clamp(0.0, 1.0);
      }
      // Upsample: interpolate between samples so wide bars keep smooth
      // flowing peaks instead of repeating the same bucket value.
      if (count <= 1 || s.length == 1) return s.first.clamp(0.0, 1.0);
      final pos = i * (s.length - 1) / (count - 1);
      final lo = pos.floor();
      final hi = lo < s.length - 1 ? lo + 1 : lo;
      final frac = pos - lo;
      final value = s[lo] + (s[hi] - s[lo]) * frac;
      return value.clamp(0.0, 1.0);
    }
    // Placeholder shape until real peaks exist.
    final a = (i * 0.37).remainder(6.28);
    return (0.35 + 0.45 * (1 + _sin(a)) / 2 + 0.2 * ((i * 7919) % 10) / 10)
        .clamp(0.1, 1.0);
  }

  static double _sin(double x) {
    // tiny sine so we avoid importing dart:math just for this
    x = x % 6.283185307;
    if (x > 3.14159265) x -= 6.283185307;
    final x2 = x * x;
    return x * (1 - x2 / 6 * (1 - x2 / 20));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final step = barWidth + gap;
    final count = ((size.width + gap) / step).floor().clamp(1, 4000);
    final paint = Paint()..style = PaintingStyle.fill;
    final midY = size.height / 2;

    for (var i = 0; i < count; i++) {
      final h = (_value(i, count) * size.height).clamp(3.0, size.height);
      final x = i * step;
      paint.color = (i / count) < fraction ? played : unplayed;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, midY - h / 2, barWidth, h),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }

    // Playhead line.
    final px = (fraction * size.width).clamp(0.0, size.width);
    canvas.drawRect(
      Rect.fromLTWH(px - 1, 0, 2, size.height),
      Paint()..color = played,
    );
  }

  @override
  bool shouldRepaint(_WavePainter o) =>
      o.fraction != fraction ||
      o.samples != samples ||
      o.played != played ||
      o.unplayed != unplayed ||
      o.barWidth != barWidth ||
      o.gap != gap;
}

// ---------------------------------------------------------------------------
// 2. Lyrics panel: fills the free space, active line large, soft fade edges
// ---------------------------------------------------------------------------

class LyricsPanel extends StatefulWidget {
  const LyricsPanel({
    super.key,
    required this.lines,
    required this.activeIndex,
  });

  final List<String> lines;
  final int activeIndex;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  late List<GlobalKey> _keys;

  @override
  void initState() {
    super.initState();
    _keys = List.generate(widget.lines.length, (_) => GlobalKey());
  }

  @override
  void didUpdateWidget(LyricsPanel old) {
    super.didUpdateWidget(old);
    if (old.lines.length != widget.lines.length) {
      _keys = List.generate(widget.lines.length, (_) => GlobalKey());
    }
    if (old.activeIndex != widget.activeIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = widget.activeIndex >= 0 && widget.activeIndex < _keys.length
            ? _keys[widget.activeIndex].currentContext
            : null;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.4,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (widget.lines.isEmpty) {
      return Center(
        child: Text(
          'No lyrics for this song',
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      );
    }
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: [0.0, 0.15, 0.85, 1.0],
      ).createShader(r),
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < widget.lines.length; i++)
              AnimatedDefaultTextStyle(
                key: _keys[i],
                duration: const Duration(milliseconds: 250),
                style: TextStyle(
                  fontSize: i == widget.activeIndex ? 24 : 16,
                  fontWeight: i == widget.activeIndex
                      ? FontWeight.w600
                      : FontWeight.w400,
                  height: 1.35,
                  color: i == widget.activeIndex
                      ? cs.onSurface
                      : cs.onSurface.withValues(alpha: 0.45),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(widget.lines[i]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. The landscape layout
// ---------------------------------------------------------------------------

class LandscapeNowPlaying extends StatelessWidget {
  const LandscapeNowPlaying({
    super.key,
    required this.artwork,
    required this.title,
    required this.artist,
    required this.position,
    required this.duration,
    required this.isPlaying,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onSeek,
    required this.onBack10,
    required this.onForward10,
    required this.onCollapse,
    this.samples,
    this.lyricLines = const [],
    this.activeLyricIndex = -1,
    this.showLyrics = true,
    this.isFavorite = false,
    this.speedLabel = '1.0x',
    this.onFavorite,
    this.onEqualizer,
    this.onSpeed,
    this.onToggleLyrics,
    this.onQueue,
    this.onRepeat,
  });

  /// Your existing artwork / video widget. It is scaled to the available height.
  final Widget artwork;
  final String title;
  final String artist;
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final List<double>? samples;
  final List<String> lyricLines;
  final int activeLyricIndex;
  final bool showLyrics;
  final bool isFavorite;
  final String speedLabel;

  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onBack10;
  final VoidCallback onForward10;
  final VoidCallback onCollapse;
  final VoidCallback? onFavorite;
  final VoidCallback? onEqualizer;
  final VoidCallback? onSpeed;
  final VoidCallback? onToggleLyrics;
  final VoidCallback? onQueue;
  final VoidCallback? onRepeat;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 24, 40, 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left: artwork, vertically centered, as large as the height allows.
          Expanded(
            flex: 4,
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: cs.primary.withValues(alpha: 0.25),
                        blurRadius: 32,
                        offset: const Offset(0, 16),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: artwork,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 48),

          // Right: info, seek bar, controls, then lyrics filling the rest.
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.titleMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Collapse player',
                      onPressed: onCollapse,
                      icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ThinWaveformSeekBar(
                  position: position,
                  duration: duration,
                  samples: samples,
                  onSeek: onSeek,
                ),
                const SizedBox(height: 12),
                _Controls(
                  isPlaying: isPlaying,
                  isFavorite: isFavorite,
                  onPlayPause: onPlayPause,
                  onNext: onNext,
                  onPrevious: onPrevious,
                  onBack10: onBack10,
                  onForward10: onForward10,
                  onFavorite: onFavorite,
                  onRepeat: onRepeat,
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Chip(
                      key: const ValueKey('eq-tab'),
                      icon: Icons.equalizer_rounded,
                      label: 'Equalizer',
                      onTap: onEqualizer,
                    ),
                    _Chip(
                      key: const ValueKey('speed-tab'),
                      label: speedLabel,
                      onTap: onSpeed,
                    ),
                    _Chip(
                      key: const ValueKey('lyrics-tab'),
                      icon: Icons.lyrics_outlined,
                      label: 'Lyrics',
                      selected: showLyrics,
                      onTap: onToggleLyrics,
                    ),
                    _Chip(
                      key: const ValueKey('queue-tab'),
                      icon: Icons.queue_music_rounded,
                      label: 'Queue',
                      onTap: onQueue,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: showLyrics
                      ? LyricsPanel(
                          lines: lyricLines,
                          activeIndex: activeLyricIndex,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.isPlaying,
    required this.isFavorite,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onBack10,
    required this.onForward10,
    this.onFavorite,
    this.onRepeat,
  });

  final bool isPlaying;
  final bool isFavorite;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onBack10;
  final VoidCallback onForward10;
  final VoidCallback? onFavorite;
  final VoidCallback? onRepeat;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: const ValueKey('detail-heart'),
          tooltip: 'Favorite',
          onPressed: onFavorite,
          icon: Icon(
            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Back 10 seconds',
          onPressed: onBack10,
          icon: const Icon(Icons.replay_10_rounded),
        ),
        IconButton(
          tooltip: 'Previous',
          iconSize: 32,
          onPressed: onPrevious,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 64,
          height: 64,
          child: FilledButton(
            style: FilledButton.styleFrom(
              shape: const CircleBorder(),
              padding: EdgeInsets.zero,
              backgroundColor: cs.primary,
              foregroundColor: cs.onPrimary,
            ),
            onPressed: onPlayPause,
            child: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 34,
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Next',
          iconSize: 32,
          onPressed: onNext,
          icon: const Icon(Icons.skip_next_rounded),
        ),
        IconButton(
          tooltip: 'Forward 10 seconds',
          onPressed: onForward10,
          icon: const Icon(Icons.forward_10_rounded),
        ),
        const SizedBox(width: 8),
        IconButton(
          key: const ValueKey('mode-tab'),
          tooltip: 'Repeat',
          onPressed: onRepeat,
          icon: const Icon(Icons.repeat_rounded),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    this.icon,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final IconData? icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = selected ? cs.onPrimary : cs.onSurfaceVariant;
    return Material(
      color: selected ? cs.primary : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(color: selected ? cs.primary : cs.outlineVariant),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 6),
              ],
              Text(label, style: TextStyle(color: fg, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}
