import 'package:flutter/material.dart';

import '../../../../core/utils/format.dart';

/// Lark's main `SeekBar#progress` with the `pgs_current` / `pgs_total` time
/// labels flanking it (Screen-Spec §5 transport block).
///
/// Behaviour: tap anywhere = seek there; drag = scrub, showing the target
/// time, committing on release. While dragging, the reported position comes
/// from local state so the finger, not the audio, leads. The track draws
/// played (accent) over buffered (faint) over total.
class PlayerSeekBar extends StatefulWidget {
  const PlayerSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.onSeek,
    required this.accent,
    this.showLabels = true,
  });

  final Duration position;
  final Duration duration;
  final Duration buffered;
  final ValueChanged<Duration> onSeek;
  final Color accent;

  /// `pgs_current` / `pgs_total` time labels — the header `progress_top` of
  /// the sub-page states has none (dump `12_player_lyrics`), only the main
  /// `#progress` does.
  final bool showLabels;

  @override
  State<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<PlayerSeekBar> {
  /// Scrub target while the finger is down; null = following playback.
  Duration? _dragTarget;

  bool get _dragging => _dragTarget != null;

  Duration get _shown => _dragTarget ?? widget.position;

  double _fraction(Duration d) {
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (d.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Duration _durationAt(double fraction) =>
      Duration(milliseconds: (widget.duration.inMilliseconds * fraction).round());

  void _seekFrom(Offset local, double width) {
    if (widget.duration <= Duration.zero) return;
    final f = (local.dx / width).clamp(0.0, 1.0);
    setState(() => _dragTarget = _durationAt(f));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shownFraction = _fraction(_shown);
    final bufferedFraction = _fraction(widget.buffered);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The scrub track. Height 24 = ~16 of invisible touch padding.
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) => _seekFrom(d.localPosition, width),
              onHorizontalDragUpdate: (d) => _seekFrom(d.localPosition, width),
              onHorizontalDragEnd: (_) => _commit(),
              onHorizontalDragCancel: () => setState(() => _dragTarget = null),
              onTapDown: (d) => _seekFrom(d.localPosition, width),
              onTapUp: (_) => _commit(),
              child: SizedBox(
                height: 24,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    // Total track.
                    Container(
                      height: 3,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    // Buffered.
                    FractionallySizedBox(
                      widthFactor: bufferedFraction,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    // Played.
                    FractionallySizedBox(
                      widthFactor: shownFraction,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: widget.accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    // Thumb: grows while scrubbing (Material-ish affordance).
                    FractionallySizedBox(
                      widthFactor: shownFraction,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          width: _dragging ? 14 : 8,
                          height: _dragging ? 14 : 8,
                          decoration: BoxDecoration(
                            color: widget.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (widget.showLabels) ...[
          const SizedBox(height: 2),
          // pgs_current ............ pgs_total
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatDuration(_shown),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                formatDuration(widget.duration),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  void _commit() {
    final target = _dragTarget;
    setState(() => _dragTarget = null);
    if (target != null && widget.duration > Duration.zero) {
      widget.onSeek(target);
    }
  }
}
