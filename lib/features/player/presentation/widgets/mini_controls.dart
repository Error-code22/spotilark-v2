import 'package:flutter/material.dart';

import 'press_scale.dart';

/// The minibar's transport: [play/pause] [next].
///
/// LOCKED (final for v1) — the collapsed bar is frozen as designed in sessions
/// 41-44: a 44 dp filled accent play/pause circle with a soft accent glow, a
/// 36 dp tonal next, 4 dp below the row centre, with the 56 dp cover. Do not
/// resize, restyle or reorder these controls without an explicit request.
///
/// The collapsed bar is deliberately quiet — the like button
/// (`action_like_mini`) and the mode/previous buttons were dropped so the two
/// controls that matter on a 64 dp sheet read at a glance: a filled accent
/// play/pause circle lifted by a soft accent glow, with a tonal circular next
/// beside it. The progress ring is gone; the floating sheet line carries
/// progress instead (see `PlayerShell`).
class MiniControls extends StatelessWidget {
  const MiniControls({
    super.key,
    required this.isPlaying,
    required this.onPlayPause,
    required this.onNext,
  });

  final bool isPlaying;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // action_play_mini — the bar's single focal control.
        PressScale(
          onTap: onPlayPause,
          scaleDown: 0.92,
          child: Container(
            key: const ValueKey('mini-play'),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primary,
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.32),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 26,
              color: scheme.onPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        // action_next_mini — a tonal sibling, quieter than the accent play.
        PressScale(
          onTap: onNext,
          scaleDown: 0.88,
          child: Container(
            key: const ValueKey('mini-next'),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.onSurface.withValues(alpha: 0.08),
            ),
            child: Icon(
              Icons.skip_next_rounded,
              size: 22,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}
