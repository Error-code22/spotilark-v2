import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../playback/data/playback_providers.dart';
import '../../../lyrics/lrc_parser.dart';
import '../../../lyrics/lyrics_fetcher.dart'
    show LyricsFetchResult, LyricsFetchStatus;
import '../../../lyrics/lyrics_providers.dart';
import 'dismiss_on_escape.dart';

/// The lyrics page — Lark's `MotionLyricsFragment` / `lyrics_root_container`
/// (Screen-Spec §6.1). Slides up over the lower full player on the same
/// 400 ms `Cubic(0.2, 0, 0.4, 1)` as the queue panel (`show_lyrics`), driven
/// by the shell; this widget owns the content.
///
/// Layout per §6.1: drag handle → header ("Lyrics" + auto-scroll toggle
/// `iv_scroll`) → synced list (`LpLyricsDetailView`: active line highlighted,
/// auto-follow centres it, tap seeks). Transport lives in the shell's compact
/// header (`progress_top` + `action_play_top`, M6b — dump `12_player_lyrics`
/// puts it ABOVE the panel, not inside it).
///
/// Plain (untimed) documents render as a static list — no highlight, no
/// seek — mirroring Lark's non-synced `view_txt_lyrics` fallback.
class LyricsPage extends ConsumerStatefulWidget {
  const LyricsPage({super.key, required this.itemId, required this.onDismiss});

  /// The current MediaItem.id (content URI) — the family key for
  /// [lyricsForTrackProvider].
  final String itemId;

  /// Handle tap or drag-down closes the page (back key does the same one
  /// level up via the shell's didPopRoute).
  final VoidCallback onDismiss;

  /// Vertical padding inside each row (top + bottom). Gives 1-line rows
  /// breathing room and lets 2-line rows grow naturally.
  static const double rowVerticalPadding = 12;

  @override
  ConsumerState<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends ConsumerState<LyricsPage> {
  final _scroll = ScrollController();

  /// Auto-follow state (`iv_scroll` toggle). A manual drag suspends it so
  /// the page never yanks the list out from under the user's finger.
  bool _following = true;

  int _lastActive = -1;

  /// Computed row heights for the current build (index → height in px).
  /// Includes vertical padding (rowVerticalPadding * 2).
  List<double> _rowHeights = [];

  /// Cumulative row top offsets (index → top in px), including the
  /// ListView's top padding (8). Used by `_centreOn` for exact centering
  /// with variable row heights.
  List<double> _rowTops = [];

  // ── v7 offset + editor ───────────────────────────────────────────────────
  /// Positive offset delays the highlighted line by that many milliseconds.
  /// Session-scoped on purpose: it never rewrites the .lrc file.
  int _offsetMs = 0;
  bool _showOffset = false;

  bool _editing = false;
  bool _saving = false;
  late final TextEditingController _editor;

  @override
  void initState() {
    super.initState();
    _editor = TextEditingController();
  }

  // ── M8d online fetch state ───────────────────────────────────────────────
  bool _fetching = false;

  /// Guards the one automatic search per opened track (Lark fetches without
  /// asking; the Settings toggle is the opt-out).
  bool _autoTried = false;

  LyricsFetchResult? _result;
  LrcDocument? _fetched;

  @override
  void didUpdateWidget(covariant LyricsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemId != widget.itemId) {
      // New song → no stale result, and the next resolve may auto-fetch.
      _fetching = false;
      _autoTried = false;
      _result = null;
      _fetched = null;
      _lastActive = -1;
      _offsetMs = 0;
      _showOffset = false;
      _editing = false;
      _saving = false;
    }
  }

  @override
  void dispose() {
    _editor.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Runs when local resolution says "no lyrics" — once per track, and only
  /// when the Settings toggle allows it. Deferred to a microtask so the
  /// listener callback (which can fire during build) never setStates mid-frame.
  void _maybeAutoFetch() {
    if (_autoTried || _fetching || _fetched != null) return;
    _autoTried = true;
    if (!ref.read(lyricsOnlineProvider)) return;
    Future.microtask(_fetch);
  }

  Future<void> _fetch() async {
    if (_fetching) return;
    setState(() {
      _fetching = true;
      _result = null;
    });

    final result = await ref
        .read(lyricsFetchControllerProvider)
        .fetchFor(widget.itemId);
    if (!mounted) return;

    setState(() {
      _fetching = false;
      _result = result;
      _fetched = result.document;
    });

    if (result.status == LyricsFetchStatus.found) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Lyrics found · ${result.source}'),
        ),
      );
    }
  }

  int _activeIndex(LrcDocument? doc, Duration position) {
    if (doc == null || !doc.isSynced) return -1;
    return LrcParser.activeIndexFor(doc.lines, position.inMilliseconds);
  }

  /// Centres [index] in the viewport using pre-computed row heights/tops.
  /// Target = rowTop + rowHeight/2 - viewport/2, clamped to scroll range.
  void _centreOn(int index) {
    if (!_scroll.hasClients) return;
    if (index < 0 || index >= _rowTops.length) return;
    final viewport = _scroll.position.viewportDimension;
    final rowTop = _rowTops[index];
    final rowHeight = _rowHeights[index];
    final target = (rowTop + rowHeight / 2 - viewport / 2)
        .clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _seekTo(LrcLine line) {
    final target = line.timeMs + _offsetMs;
    ref
        .read(audioHandlerProvider)
        .seek(Duration(milliseconds: target < 0 ? 0 : target));
  }

  /// Serialises a document back to LRCLIB-style text for the editor. Synced
  /// lines keep centisecond timestamps; plain lyrics stay plain.
  static String _documentText(LrcDocument? doc) {
    if (doc == null) return '';
    if (!doc.isSynced) return doc.plainLines.join('\n');
    return doc.lines
        .map((line) {
          final totalCs = (line.timeMs / 10).round();
          final minutes = totalCs ~/ 6000;
          final seconds = (totalCs % 6000) ~/ 100;
          final cs = totalCs % 100;
          return '[${minutes.toString().padLeft(2, '0')}:'
              '${seconds.toString().padLeft(2, '0')}.'
              '${cs.toString().padLeft(2, '0')}]${line.text}';
        })
        .join('\n');
  }

  void _beginEdit(LrcDocument? doc) {
    _editor.text = _documentText(doc);
    _editor.selection = TextSelection.collapsed(offset: _editor.text.length);
    setState(() => _editing = true);
  }

  Future<void> _saveEdit() async {
    if (_saving) return;
    final text = _editor.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Lyrics cannot be empty. Use Cancel to discard.'),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    final persisted = await ref
        .read(lyricsFetchControllerProvider)
        .saveFor(widget.itemId, text);
    if (!mounted) return;
    setState(() {
      _fetched = LrcParser.parse(text);
      _editing = false;
      _saving = false;
      _result = null;
    });
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          persisted
              ? 'Lyrics saved'
              : 'Lyrics updated for this session (storage unavailable)',
        ),
      ),
    );
  }

  String get _offsetLabel {
    final seconds = _offsetMs / 1000;
    return '${seconds >= 0 ? '+' : ''}${seconds.toStringAsFixed(1)}s';
  }

  void _bumpOffset(int deltaMs) {
    setState(() {
      _offsetMs = (_offsetMs + deltaMs).clamp(-10000, 10000).toInt();
      _lastActive = -1; // force re-centre on the next frame
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final docAsync = ref.watch(lyricsForTrackProvider(widget.itemId));
    final online = ref.watch(lyricsOnlineProvider);

    // M8d: a fetched document wins over the (re-resolving) file lookup, so
    // the result renders instantly even when the cache write failed.
    final doc = _fetched ?? docAsync.value;

    // Observe local resolution: "settled with nothing" is the auto-fetch
    // trigger. This only schedules; `_maybeAutoFetch` is the gatekeeper.
    ref.listen(lyricsForTrackProvider(widget.itemId), (_, next) {
      if (next.hasValue && next.value == null) _maybeAutoFetch();
    });

    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;

    // Positive offset delays the highlight; negative brings it forward.
    final active = _activeIndex(
      doc,
      position - Duration(milliseconds: _offsetMs),
    );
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

    // Compute row heights and cumulative tops deterministically in build,
    // using the same style/textScaler/maxLines/maxWidth as the rendered text.
    // Width = screen width − 48 (24 + 24 list horizontal padding).
    final List<double> rowHeights = [];
    final List<double> rowTops = [];
    if (rowCount > 0) {
      final d = doc!;
      final double vPad = LyricsPage.rowVerticalPadding;
      double cumulativeTop = 8; // ListView top padding
      final double maxWidth = MediaQuery.sizeOf(context).width - 48;
      final textScaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      final activeStyle =
          theme.textTheme.bodyLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ) ??
          const TextStyle(fontSize: 20, fontWeight: FontWeight.w600);
      final inactiveStyle =
          theme.textTheme.bodyLarge?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ) ??
          const TextStyle(fontSize: 16, fontWeight: FontWeight.w400);

      for (var i = 0; i < rowCount; i++) {
        final isActive = synced && i == active;
        final style = isActive ? activeStyle : inactiveStyle;
        final text = synced ? d.lines[i].text : d.plainLines[i];
        final tp = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: 2,
          textAlign: TextAlign.center,
          textDirection: direction,
          textScaler: textScaler,
        )..layout(minWidth: 0, maxWidth: maxWidth);
        final double rowHeight = tp.height + vPad * 2;
        tp.dispose();
        rowHeights.add(rowHeight);
        rowTops.add(cumulativeTop);
        cumulativeTop += rowHeight;
      }
    }
    _rowHeights = rowHeights;
    _rowTops = rowTops;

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
      child: DismissOnEscape(
        onDismiss: widget.onDismiss,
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
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => setState(() => _showOffset = !_showOffset),
                    child: Text(
                      _offsetMs == 0 ? 'Offset' : _offsetLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: _offsetMs == 0
                            ? theme.colorScheme.onSurface.withValues(alpha: 0.7)
                            : theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    onPressed: _editing ? null : () => _beginEdit(doc),
                  ),
                  IconButton(
                    // No Material tooltip: the shell lives above the Navigator
                    // (no Overlay ancestor until the M6b shell Overlay) and
                    // Lark shows none either.
                    visualDensity: VisualDensity.compact,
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
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: widget.onDismiss,
                  ),
                ],
              ),
            ),

            if (_showOffset)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => _bumpOffset(-500),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        _offsetLabel,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () => _bumpOffset(500),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: _offsetMs == 0
                          ? null
                          : () => setState(() {
                              _offsetMs = 0;
                              _lastActive = -1;
                            }),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              ),

            // ── the lines / editor ──────────────────────────────────────────
            Expanded(
              child: _editing
                  ? _LyricsEditor(
                      controller: _editor,
                      saving: _saving,
                      onCancel: () => setState(() => _editing = false),
                      onSave: _saveEdit,
                    )
                  : rowCount == 0
                  ? _EmptyState(
                      busy: _fetching || docAsync.isLoading,
                      busyLabel: _fetching
                          ? 'Searching online…'
                          : 'Loading lyrics…',
                      onlineEnabled: online,
                      outcome: _result?.status,
                      onSearch: _fetch,
                    )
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
                        itemExtentBuilder: (i, _) => rowHeights[i],
                        itemCount: rowCount,
                        itemBuilder: (context, index) {
                          // rowCount > 0 only when a document is present.
                          final LrcDocument d = doc!;
                          final isActive = synced && index == active;
                          if (synced) {
                            final line = d.lines[index];
                            if (isActive && line.hasWords) {
                              return _WordKaraokeLine(
                                line: line,
                                positionMs: position.inMilliseconds,
                                offsetMs: _offsetMs,
                                onSeekWord: (int timeMs) {
                                  final target = timeMs + _offsetMs;
                                  ref
                                      .read(audioHandlerProvider)
                                      .seek(
                                        Duration(
                                          milliseconds: target < 0 ? 0 : target,
                                        ),
                                      );
                                },
                                onSeekLine: () => _seekTo(line),
                              );
                            }
                            final text = line.text;
                            return InkWell(
                              onTap: () => _seekTo(line),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: LyricsPage.rowVerticalPadding,
                                  ),
                                  child: Text(
                                    text,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      fontSize: isActive ? 20 : 16,
                                      fontWeight: isActive
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: isActive
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.onSurface.withValues(
                                              alpha: 0.55,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }
                          // Plain (non-synced) document.
                          final text = d.plainLines[index];
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: LyricsPage.rowVerticalPadding,
                              ),
                              child: Text(
                                text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w400,
                                  color: theme.colorScheme.onSurface.withValues(
                                    alpha: 0.55,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders a single lyric line word-by-word (Enhanced LRC karaoke).
/// Only the active line uses this; inactive lines stay cheap [Text].
///
/// Stateful on purpose: a [TapGestureRecognizer] attached to a [TextSpan] is
/// not owned by the span, so one created in `build` would leak — and this
/// widget rebuilds on every position tick. One recognizer per word, created
/// once per line and disposed here.
class _WordKaraokeLine extends StatefulWidget {
  const _WordKaraokeLine({
    required this.line,
    required this.positionMs,
    required this.offsetMs,
    required this.onSeekWord,
    required this.onSeekLine,
  });

  final LrcLine line;
  final int positionMs;
  final int offsetMs;
  final void Function(int timeMs) onSeekWord;
  final VoidCallback onSeekLine;

  @override
  State<_WordKaraokeLine> createState() => _WordKaraokeLineState();
}

class _WordKaraokeLineState extends State<_WordKaraokeLine> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void didUpdateWidget(covariant _WordKaraokeLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The slot at this index is reused when the active line moves on.
    if (!identical(oldWidget.line, widget.line)) _disposeRecognizers();
    _ensureRecognizers();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _ensureRecognizers() {
    while (_recognizers.length < widget.line.words.length) {
      _recognizers.add(TapGestureRecognizer());
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureRecognizers();
    final theme = Theme.of(context);
    final effectivePos = widget.positionMs - widget.offsetMs;
    final primary = theme.colorScheme.primary;
    final dimmed = theme.colorScheme.onSurface.withValues(alpha: 0.55);
    final sung = theme.colorScheme.onSurface;

    // Find the active word index (the one currently being sung).
    int activeWordIndex = -1;
    for (var i = 0; i < widget.line.words.length; i++) {
      final w = widget.line.words[i];
      if (effectivePos >= w.timeMs && effectivePos < w.endMs) {
        activeWordIndex = i;
        break;
      }
    }

    // Build spans: words before active = sung (full), active = primary,
    // words after = dimmed.
    final spans = <InlineSpan>[];
    for (var i = 0; i < widget.line.words.length; i++) {
      final w = widget.line.words[i];
      final isActive = i == activeWordIndex;
      final isSung = i < activeWordIndex;
      final color = isActive ? primary : (isSung ? sung : dimmed);
      final weight = isActive ? FontWeight.w700 : FontWeight.w400;
      spans.add(
        TextSpan(
          text: w.text,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontSize: 20,
            fontWeight: weight,
            color: color,
          ),
          recognizer: _recognizers[i]
            ..onTap = () => widget.onSeekWord(w.timeMs),
        ),
      );
      // Preserve the space between words (the parser joins with single space).
      if (i < widget.line.words.length - 1) {
        spans.add(
          TextSpan(
            text: ' ',
            style: theme.textTheme.bodyLarge?.copyWith(
              fontSize: 20,
              fontWeight: weight,
              color: color,
            ),
          ),
        );
      }
    }

    // If no word matched (position before first word or after last),
    // fall back to line-level seek but keep word rendering.
    if (spans.isEmpty) {
      return InkWell(
        onTap: widget.onSeekLine,
        child: Center(
          child: Text(
            widget.line.text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: primary,
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      // Tap on whitespace seeks to line start.
      onTap: widget.onSeekLine,
      behavior: HitTestBehavior.opaque,
      child: Center(
        child: RichText(
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          text: TextSpan(children: spans, style: theme.textTheme.bodyLarge),
        ),
      ),
    );
  }
}

/// Inline editor for the lyrics cache. The shell sits above the Navigator, so
/// this replaces the line list instead of opening a dialog route.
class _LyricsEditor extends StatelessWidget {
  const _LyricsEditor({
    required this.controller,
    required this.saving,
    required this.onCancel,
    required this.onSave,
  });

  final TextEditingController controller;
  final bool saving;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        MediaQuery.viewPaddingOf(context).bottom + 8,
      ),
      child: Column(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
              decoration: InputDecoration(
                hintText:
                    'Paste plain lyrics or LRC lines like\n'
                    '[00:12.50]First line',
                alignLabelWithHint: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: saving ? null : onCancel,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: saving ? null : onSave,
                icon: saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined, size: 18),
                label: const Text('Save lyrics'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// §6.1 empty state + M8d online search: no lyrics on file → say so, point at
/// the sidecar convention, and offer the online chain (LRCLIB → optional
/// Genius → Lyrics.ovh) when the Settings toggle allows it.
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.busy,
    required this.busyLabel,
    required this.onlineEnabled,
    required this.onSearch,
    this.outcome,
  });

  final bool busy;
  final String busyLabel;
  final bool onlineEnabled;
  final VoidCallback onSearch;

  /// The LAST online search's status — drives both the message and whether
  /// the button reads "Search online" or "Try again".
  final LyricsFetchStatus? outcome;

  String? get _message => switch (outcome) {
    LyricsFetchStatus.notFound => 'Nothing found online for this song.',
    LyricsFetchStatus.failed =>
      "Couldn't reach the lyrics services. Check your connection.",
    LyricsFetchStatus.found => null, // transient; rows render instead
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                busyLabel,
                style: theme.textTheme.bodySmall?.copyWith(color: weak),
              ),
            ] else ...[
              Icon(
                Icons.lyrics,
                size: 48,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
              ),
              const SizedBox(height: 16),
              Text(
                'No lyrics found',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 8),
                Text(
                  _message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: weak),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'Put a .lrc file with the same name as the song '
                'in its folder to see synced lyrics here.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: weak),
              ),
              const SizedBox(height: 16),
              if (onlineEnabled)
                FilledButton.tonalIcon(
                  onPressed: onSearch,
                  icon: const Icon(Icons.search, size: 18),
                  label: Text(outcome == null ? 'Search online' : 'Try again'),
                )
              else
                Text(
                  'Online lyrics search is off in Settings.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: weak),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
