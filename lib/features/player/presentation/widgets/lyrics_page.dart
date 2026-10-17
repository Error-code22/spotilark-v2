import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../playback/data/playback_providers.dart';
import '../../../lyrics/lrc_parser.dart';
import '../../../lyrics/lyrics_providers.dart';
import 'player_seek_bar.dart';

/// The lyrics page — Lark's `MotionLyricsFragment` / `lyrics_root_container`
/// (Screen-Spec §6.1). Slides up over the lower full player on the same
/// 400 ms `Cubic(0.2, 0, 0.4, 1)` as the queue panel (`show_lyrics`), driven
/// by the shell; this widget owns the content.
///
/// Layout per §6.1: drag handle → header ("Lyrics" + auto-scroll toggle
/// `iv_scroll`) → synced list (`LpLyricsDetailView`: active line highlighted,
/// auto-follow centres it, tap seeks) → slim bottom transport, because the
/// panel covers the main controls in the `audio_lyrics_state`.
///
/// Plain (untimed) documents render as a static list — no highlight, no
/// seek — mirroring Lark's non-synced `view_txt_lyrics` fallback.
class LyricsPage extends ConsumerStatefulWidget {
  const LyricsPage({
    super.key,
    required this.itemId,
    required this.onDismiss,
  });

  /// The current MediaItem.id (content URI) — the family key for
  /// [lyricsForTrackProvider].
  final String itemId;

  /// Handle tap or drag-down closes the page (back key does the same one
  /// level up via the shell's didPopRoute).
  final VoidCallback onDismiss;

  /// Fixed row height: makes auto-follow exact (`offset = index * extent`)
  /// instead of estimated, and lets the active line grow its font inside a
  /// stable slot.
  static const double lineExtent = 48;

  @override
  ConsumerState<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends ConsumerState<LyricsPage> {
  final _scroll = ScrollController();

  /// Auto-follow state (`iv_scroll` toggle). A manual drag suspends it so
  /// the page never yanks the list out from under the user's finger.
  bool _following = true;

  int _lastActive = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  int _activeIndex(LrcDocument? doc, Duration position) {
    if (doc == null || !doc.isSynced) return -1;
    return LrcParser.activeIndexFor(doc.lines, position.inMilliseconds);
  }

  /// Centres [index] in the viewport (`alignment: 0.5` of the line slot).
  void _centreOn(int index) {
    if (!_scroll.hasClients) return;
    final viewport = _scroll.position.viewportDimension;
    final target =
        (index * LyricsPage.lineExtent - (viewport - LyricsPage.lineExtent) / 2)
            .clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _seekTo(LrcLine line) {
    ref.read(audioHandlerProvider).seek(Duration(milliseconds: line.timeMs));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final docAsync = ref.watch(lyricsForTrackProvider(widget.itemId));
    final doc = docAsync.value;
    final position =
        ref.watch(positionTickerProvider).value ?? Duration.zero;
    final isPlaying = ref.watch(isPlayingProvider);
    final item = ref.watch(mediaItemProvider).value;

    final active = _activeIndex(doc, position);
    if (active != _lastActive) {
      _lastActive = active;
      if (_following && active >= 0 && doc?.isSynced == true) {
        // Post-frame: the list must lay out the new extent before scrolling.
        WidgetsBinding.instance.addPostFrameCallback((_) => _centreOn(active));
      }
    }

    final synced = doc != null && doc.isSynced && doc.lines.isNotEmpty;
    final plain = doc != null && !doc.isSynced && doc.plainLines.isNotEmpty;
    final int rowCount = synced
        ? doc.lines.length
        : plain
            ? doc.plainLines.length
            : 0;

    // The panel surface IS the rows' Material (same pattern + rationale as
    // QueuePanel): clips the rounded corners, gives the texts a background,
    // and accepts ink on the header buttons.
    return Material(
      color: theme.colorScheme.surface,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Column(
        children: [
          // ── drag handle (tap or drag down to close) ─────────────────────
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onDismiss,
            onVerticalDragEnd: (d) {
              if (d.velocity.pixelsPerSecond.dy >= 0) widget.onDismiss();
            },
            child: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),

          // ── header: title + auto-scroll toggle (iv_scroll) ──────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(
              children: [
                Text(
                  'Lyrics',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                IconButton(
                  tooltip:
                      _following ? 'Auto-scroll: on' : 'Auto-scroll: off',
                  icon: Icon(
                    _following
                        ? Icons.vertical_align_center
                        : Icons.sync_disabled,
                    size: 22,
                  ),
                  color: theme.colorScheme.onSurface.withValues(
                    alpha: _following ? 0.8 : 0.45,
                  ),
                  onPressed: () {
                    setState(() => _following = !_following);
                    if (_following && _lastActive >= 0) {
                      _centreOn(_lastActive);
                    }
                  },
                ),
              ],
            ),
          ),

          // ── the lines ───────────────────────────────────────────────────
          Expanded(
            child: rowCount == 0
                ? _EmptyState(loading: docAsync.isLoading)
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      // A finger on the list suspends auto-follow; programmatic
                      // scrolls don't (dragDetails is null for those).
                      if (n is ScrollStartNotification &&
                          n.dragDetails != null &&
                          _following) {
                        setState(() => _following = false);
                      }
                      return false;
                    },
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                      itemExtent: LyricsPage.lineExtent,
                      itemCount: rowCount,
                      itemBuilder: (context, index) {
                        // rowCount > 0 only when a document is present.
                        final LrcDocument d = doc!;
                        final isActive = synced && index == active;
                        final text = synced
                            ? d.lines[index].text
                            : d.plainLines[index];
                        return InkWell(
                          // Seeking an untimed document is meaningless.
                          onTap: synced ? () => _seekTo(d.lines[index]) : null,
                          child: Center(
                            child: Text(
                              text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontSize: isActive ? 20 : 16,
                                fontWeight: isActive
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: isActive
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface
                                        .withValues(alpha: 0.55),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),

          // ── slim bottom transport (progress_top + action_play_top) ──────
          Container(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: MediaQuery.viewPaddingOf(context).bottom + 8,
            ),
            child: Row(
              children: [
                IconButton(
                  iconSize: 32,
                  icon: Icon(
                    isPlaying ? Icons.pause : Icons.play_arrow,
                  ),
                  onPressed: () {
                    final handler = ref.read(audioHandlerProvider);
                    if (isPlaying) {
                      handler.pause();
                    } else {
                      handler.play();
                    }
                  },
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: PlayerSeekBar(
                    position: position,
                    duration: item?.duration ?? Duration.zero,
                    buffered: Duration.zero,
                    accent: theme.colorScheme.primary,
                    onSeek: (target) =>
                        ref.read(audioHandlerProvider).seek(target),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// §6.1 empty state: no lyrics on file → say so and point at the sidecar
/// convention (the only source v1 ships).
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading) ...[
              const CircularProgressIndicator(),
            ] else ...[
              Icon(
                Icons.lyrics,
                size: 48,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
              ),
              const SizedBox(height: 16),
              Text(
                'No lyrics found',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'Put a .lrc file with the same name as the song '
                'in its folder to see synced lyrics here.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
