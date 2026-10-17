import 'package:flutter/material.dart';

import 'press_scale.dart';

/// The full player's transport + utility rows (Screen-Spec §5).
///
/// Layout per the decompiled `fragment_player_motion_audio.xml`:
///   row 1: [previous] [play (largest)] [next]
///   row 2: [mode badge + queue] (right side; `action_mode_small` is a
///          DISPLAY-ONLY icon overlapping `action_list` — tapping the area
///          opens the queue, never cycles the mode)
class FullControls extends StatelessWidget {
  const FullControls({
    super.key,
    required this.isPlaying,
    required this.playModeIcon,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onOpenQueue,
  });

  final bool isPlaying;
  final IconData playModeIcon;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── transport row ───────────────────────────────────────────────
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PressScale(
              onTap: onPrevious,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(Icons.skip_previous, size: 40, color: scheme.onSurface),
              ),
            ),
            const SizedBox(width: 24),
            // action_play — the big centre button.
            PressScale(
              onTap: onPlayPause,
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isPlaying ? Icons.pause : Icons.play_arrow,
                  size: 40,
                  color: scheme.onPrimary,
                ),
              ),
            ),
            const SizedBox(width: 24),
            PressScale(
              onTap: onNext,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(Icons.skip_next, size: 40, color: scheme.onSurface),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // ── utility row ─────────────────────────────────────────────────
        Align(
          alignment: Alignment.centerRight,
          child: PressScale(
            // Tapping opens the queue; the mode icon is a badge, not a
            // button (player_behaviour.md row: action_mode_small —
            // setClickable(false)).
            onTap: onOpenQueue,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(Icons.queue_music, size: 28, color: scheme.onSurface),
                  // Badge, offset to overlap the corner like the Android
                  // layout stacks action_mode_small over action_list.
                  Positioned(
                    right: -8,
                    bottom: -4,
                    child: Icon(
                      playModeIcon,
                      size: 14,
                      color: scheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
