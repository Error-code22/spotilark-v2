import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../playback/data/playback_providers.dart';
import 'press_scale.dart';

/// The full player's transport row, following the reference player's now
/// playing look: `[like] [−10s] [previous] [play] [next] [+10s]`.
///
/// Lark's dump (`10_player_detail`) keeps the queue/mode OUTSIDE this row (the
/// bottom strip in `player_shell`); its `fragment_player_motion_audio.xml`
/// row 1 is [previous] [play] [next]. The like button is Lark's `action_like`;
/// the ±10 s jumps and the accent glow on the centre button come from the
/// reference player's transport.
class FullControls extends ConsumerWidget {
  const FullControls({
    super.key,
    required this.isPlaying,
    required this.isFavorite,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onToggleFavorite,
    this.showFavorite = true,
  });

  final bool isPlaying;
  final bool isFavorite;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onToggleFavorite;

  /// The portrait detail stack places the heart at the end of the title, so
  /// the transport row hides it; landscape keeps it inline here.
  final bool showFavorite;

  /// Jump by ±[delta], clamped to the track. Reads the live clock rather than
  /// watching the ticker, so the 4 Hz tick never rebuilds this row.
  void _seekBy(WidgetRef ref, Duration delta) {
    final handler = ref.read(audioHandlerProvider);
    final position =
        ref.read(positionTickerProvider).value ?? handler.position;
    final duration = ref.read(playbackDurationProvider).value;

    var target = position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (duration != null &&
        duration > Duration.zero &&
        target > duration) {
      target = duration;
    }
    handler.seek(target);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;

    // FittedBox: the six controls total ~324 dp, which still fits a 390 dp
    // phone with the shell's 32 dp side padding but would overflow a 320 dp
    // one — scaling down keeps the row intact instead of throwing a flex
    // overflow.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showFavorite) ...[
            PressScale(
              key: const ValueKey('like-button'),
              onTap: onToggleFavorite,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  isFavorite ? Icons.favorite : Icons.favorite_border,
                  size: 26,
                  color: isFavorite ? scheme.primary : scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          _TransportButton(
            icon: Icons.replay_10,
            onTap: () => _seekBy(ref, const Duration(seconds: -10)),
          ),
          const SizedBox(width: 2),
          _TransportButton(
            icon: Icons.skip_previous,
            size: 38,
            onTap: onPrevious,
          ),
          const SizedBox(width: 10),
          // action_play — the big centre button, with the reference player's
          // accent glow.
          PressScale(
            onTap: onPlayPause,
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.45),
                    blurRadius: 22,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Icon(
                isPlaying ? Icons.pause : Icons.play_arrow,
                size: 38,
                color: scheme.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          _TransportButton(icon: Icons.skip_next, size: 38, onTap: onNext),
          const SizedBox(width: 2),
          _TransportButton(
            icon: Icons.forward_10,
            onTap: () => _seekBy(ref, const Duration(seconds: 10)),
          ),
        ],
      ),
    );
  }
}

/// A compact transport glyph with the player's shared press feedback.
class _TransportButton extends StatelessWidget {
  const _TransportButton({
    required this.icon,
    required this.onTap,
    this.size = 30,
  });

  final IconData icon;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(
          icon,
          size: size,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}
