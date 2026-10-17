import 'package:flutter/material.dart';

import 'press_scale.dart';
import 'progress_ring.dart';

/// The minibar's control cluster — Lark's `mini_button_background`
/// (Screen-Spec §4): [mode] [previous] [play + progress ring] [next].
///
/// The like button (`action_like_mini`) is deliberately absent until the
/// favorites schema lands (M8); the mode button cycles
/// shuffle → all → single (see `PlayerShell`).
class MiniControls extends StatelessWidget {
  const MiniControls({
    super.key,
    required this.isPlaying,
    required this.playModeIcon,
    required this.progress,
    required this.accent,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onCycleMode,
  });

  final bool isPlaying;

  /// Icon for the current cycle position (shuffle / repeat / repeat_one).
  final IconData playModeIcon;
  final double progress;
  final Color accent;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onCycleMode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // action_mode_mini — cycles the play mode (pill snackbar feedback).
        PressScale(
          onTap: onCycleMode,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(playModeIcon, size: 22, color: scheme.onSurface),
          ),
        ),
        const SizedBox(width: 4),
        // action_pre_mini
        PressScale(
          onTap: onPrevious,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(Icons.skip_previous, size: 28, color: scheme.onSurface),
          ),
        ),
        // play_mini_progress_container → CircleRingProgress + action_play_mini
        PressScale(
          onTap: onPlayPause,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: ProgressRing(
              progress: progress,
              color: accent,
              size: 40,
              child: Icon(
                isPlaying ? Icons.pause : Icons.play_arrow,
                size: 28,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
        // action_next_mini
        PressScale(
          onTap: onNext,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(Icons.skip_next, size: 28, color: scheme.onSurface),
          ),
        ),
      ],
    );
  }
}
