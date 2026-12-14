import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../lyrics/lrc_parser.dart';
import '../../../lyrics/lyrics_providers.dart';
import '../../../playback/data/playback_providers.dart';

/// Inline lyrics block on the expanded portrait player, under the transport.
///
/// This is a preview, not the scrolling page: the shell's full-screen drag
/// surface owns vertical gestures, so the block only shows the active line
/// with its neighbours. Tapping it opens the full [LyricsPage] (offset,
/// editor, auto-follow) from the shell.
class DetailLyrics extends ConsumerWidget {
  const DetailLyrics({super.key, required this.itemId});

  final String itemId;

  static const double _lineHeight = 24;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final doc = ref.watch(lyricsForTrackProvider(itemId)).value;
    if (doc == null || doc.lines.isEmpty && doc.plainLines.isEmpty) {
      return const SizedBox.shrink();
    }

    final position =
        ref.watch(positionTickerProvider).value ?? Duration.zero;
    final synced = doc.isSynced && doc.lines.isNotEmpty;
    final active = synced
        ? LrcParser.activeIndexFor(doc.lines, position.inMilliseconds)
        : -1;

    final lines = synced
        ? [for (final line in doc.lines) line.text]
        : doc.plainLines;

    return LayoutBuilder(
      builder: (context, constraints) {
        final visible = (constraints.maxHeight / _lineHeight).floor().clamp(1, 5);
        // Centre the window on the active line, clamped to the document.
        var first = active < 0 ? 0 : active - visible ~/ 2;
        if (first < 0) first = 0;
        if (first + visible > lines.length) {
          first = (lines.length - visible).clamp(0, lines.length);
        }

        final children = <Widget>[];
        for (var i = first; i < first + visible && i < lines.length; i++) {
          final isActive = i == active;
          children.add(
            SizedBox(
              height: _lineHeight,
              child: Center(
                child: Text(
                  lines[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    height: 1.1,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                    color: isActive
                        ? theme.colorScheme.onSurface
                        : theme.colorScheme.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ),
          );
        }

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: children,
        );
      },
    );
  }
}
