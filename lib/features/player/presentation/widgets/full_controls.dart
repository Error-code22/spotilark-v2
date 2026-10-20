import 'package:flutter/material.dart';

import 'press_scale.dart';

/// The full player's transport row (Screen-Spec §5) — **transport only**.
///
/// Lark's dump (`10_player_detail`) puts the queue/mode OUTSIDE this row in
/// the bottom tab strip (`action_list` / `action_mode_container` at
/// y≈95.9%h), so M6b moved them there (player_shell's strip). What remains
/// is `fragment_player_motion_audio.xml` row 1: [previous] [play] [next].
class FullControls extends StatelessWidget {
  const FullControls({
    super.key,
    required this.isPlaying,
    required this.isFavorite,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onToggleFavorite,
  });

  final bool isPlaying;
  final bool isFavorite;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: const ValueKey('like-button'),
          onPressed: onToggleFavorite,
          iconSize: 28,
          icon: Icon(
            isFavorite ? Icons.favorite : Icons.favorite_border,
            color: isFavorite ? scheme.primary : scheme.onSurface,
          ),
        ),
        const SizedBox(width: 8),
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
    );
  }
}
