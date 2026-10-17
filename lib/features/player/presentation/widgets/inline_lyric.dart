import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../lyrics/lrc_parser.dart';
import '../../../lyrics/lyrics_providers.dart';
import '../../../playback/data/playback_providers.dart';

/// The single current lyric under the artist line on the expanded player
/// face — Lark's `tv_lyrics_content` (`view_lyrics` inline synced line,
/// Screen-Spec §5 player fragment). Crossfades on line change; the paused
/// state keeps it visible (Lark's `tv_stop_lyrics_content` is the same text,
/// frozen).
///
/// Decorative: lives inside the morph layer's IgnorePointer, so it never
/// takes input. Watches the 4 Hz position ticker itself — it is a leaf, so
/// the tick stops here (PLAN §2.4).
class InlineLyricLine extends ConsumerWidget {
  const InlineLyricLine({
    super.key,
    required this.itemId,
    required this.width,
  });

  final String itemId;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final doc = ref.watch(lyricsForTrackProvider(itemId)).value;
    if (doc == null || !doc.isSynced || doc.lines.isEmpty) {
      return const SizedBox.shrink();
    }

    final position =
        ref.watch(positionTickerProvider).value ?? Duration.zero;
    final index =
        LrcParser.activeIndexFor(doc.lines, position.inMilliseconds);
    // Before the first timestamp there is no current line yet.
    final text = index >= 0 ? doc.lines[index].text : '';

    return SizedBox(
      width: width,
      height: 20,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: text.isEmpty
            ? const SizedBox.shrink()
            : Text(
                text,
                key: ValueKey(text),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
                ),
              ),
      ),
    );
  }
}
