// M5 test — lyrics page RENDER path. Resolution (file IO) lives in
// lyrics_resolution_test.dart: real dart:io completions hang inside the
// widget test's fake-async zone, so this file overrides
// lyricsForTrackProvider with fixed documents and touches no filesystem,
// no drift, no path_provider (all platform futures are stubbed or absent).
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/audio_handler.dart';
import 'package:spotilark/features/lyrics/lrc_parser.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/player/presentation/widgets/lyrics_page.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

List<Override> _stubs({MediaItem? item, Duration position = Duration.zero}) => [
  mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(item)),
  playbackStateProvider.overrideWith(
    (ref) => Stream<PlaybackState>.value(PlaybackState()),
  ),
  positionTickerProvider.overrideWith(
    (ref) => Stream<Duration>.value(position),
  ),
  // M8d: the empty state auto-fetches when online search is on — keep it
  // OFF: this file is the RENDER path, no DB / path_provider / network.
  lyricsOnlineProvider.overrideWith(_OnlineOff.new),
];

/// The online-search toggle, forced off for the render tests.
class _OnlineOff extends LyricsOnlineController {
  @override
  bool build() => false;
}

const _itemId = 'content://media/external/audio/media/1';

/// The page body under test, with the resolver stubbed per test.

void _noop() {}

void main() {
  testWidgets('synced doc: lines render, active line is highlighted', (
    tester,
  ) async {
    const doc = LrcDocument.synced([
      LrcLine(timeMs: 10000, text: 'first line'),
      LrcLine(timeMs: 20000, text: 'second line'),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(position: const Duration(milliseconds: 15000)),
          lyricsForTrackProvider.overrideWith((ref, itemId) async => doc),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('first line'), findsOneWidget);
    expect(find.text('second line'), findsOneWidget);
    expect(find.text('Lyrics'), findsOneWidget); // §6.1 header
    expect(
      find.byIcon(Icons.vertical_align_center),
      findsOneWidget,
    ); // iv_scroll toggle, following

    // Position 15 s → line at 10 s is active (accent, larger); the 20 s line
    // is not.
    final active = tester.widget<Text>(find.text('first line'));
    final inactive = tester.widget<Text>(find.text('second line'));
    expect(active.style?.fontWeight, FontWeight.w600);
    expect(active.style?.fontSize, 20);
    expect(inactive.style?.fontWeight, FontWeight.w400);
    expect(inactive.style?.fontSize, 16);

    expect(tester.takeException(), isNull);
  });

  testWidgets('position before the first line: no highlight, no crash', (
    tester,
  ) async {
    const doc = LrcDocument.synced([
      LrcLine(timeMs: 10000, text: 'first line'),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(), // position zero → active index -1
          lyricsForTrackProvider.overrideWith((ref, itemId) async => doc),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final line = tester.widget<Text>(find.text('first line'));
    expect(line.style?.fontWeight, FontWeight.w400);
    expect(tester.takeException(), isNull);
  });

  testWidgets('null doc → §6.1 empty state with sidecar hint', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(),
          lyricsForTrackProvider.overrideWith((ref, itemId) async => null),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No lyrics found'), findsOneWidget);
    expect(find.textContaining('.lrc'), findsOneWidget);
    // M8d: the toggle is stubbed OFF in this harness, so the empty state
    // points at Settings instead of offering a search button.
    expect(
      find.text('Online lyrics search is off in Settings.'),
      findsOneWidget,
    );
    expect(find.text('Search online'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('plain doc: static list, no active styling', (tester) async {
    const doc = LrcDocument.plain(['some words', 'more words']);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(position: const Duration(seconds: 5)),
          lyricsForTrackProvider.overrideWith((ref, itemId) async => doc),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('some words'), findsOneWidget);
    final line = tester.widget<Text>(find.text('more words'));
    expect(line.style?.fontWeight, FontWeight.w400);
    // Plain rows are not seekable → no InkWell semantics on them is asserted
    // via absence of an accent-styled line (all dimmed equally).
    expect(tester.takeException(), isNull);
  });

  // ── Word-level karaoke (Enhanced LRC) ────────────────────────────────────

  testWidgets('word-synced line renders full text with word spans', (
    tester,
  ) async {
    const line = LrcLine(
      timeMs: 10000,
      text: 'hello world',
      words: [
        LyricWord(timeMs: 10000, endMs: 11000, text: 'hello'),
        LyricWord(timeMs: 11000, endMs: 12000, text: 'world'),
      ],
    );
    const doc = LrcDocument.synced([line]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(position: const Duration(milliseconds: 10500)),
          lyricsForTrackProvider.overrideWith((ref, itemId) async => doc),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The line renders via RichText; verify the combined text content.
    final richText = tester.widget<RichText>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('hello world'),
      ),
    );
    expect(richText.text.toPlainText(), 'hello world');
    expect(tester.takeException(), isNull);
  });

  testWidgets('active word is highlighted, unsung words are dimmed', (
    tester,
  ) async {
    const line = LrcLine(
      timeMs: 10000,
      text: 'hello world',
      words: [
        LyricWord(timeMs: 10000, endMs: 11000, text: 'hello'),
        LyricWord(timeMs: 11000, endMs: 12000, text: 'world'),
      ],
    );
    const doc = LrcDocument.synced([line]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(position: const Duration(milliseconds: 10500)),
          lyricsForTrackProvider.overrideWith((ref, itemId) async => doc),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Find the lyric line's RichText (not header RichText widgets).
    final richText = tester.widget<RichText>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('hello world'),
      ),
    );
    final textSpan = richText.text as TextSpan;
    final spans = textSpan.children!.whereType<TextSpan>().toList();

    // Two word spans + one space span = 3 spans with text.
    // Span 0: 'hello' (active → primary, bold)
    // Span 1: ' ' (space, same style as active)
    // Span 2: 'world' (unsung → dimmed, normal)
    final activeWord = spans.firstWhere((s) => s.text == 'hello');
    final unsungWord = spans.firstWhere((s) => s.text == 'world');

    // Primary color comes from theme; just verify it's not the dimmed color.
    expect(activeWord.style?.color, isNotNull);
    expect(activeWord.style?.fontWeight, FontWeight.w700);
    expect(
      unsungWord.style?.color?.alpha,
      lessThan(255),
    ); // dimmed has alpha < 1.0
    expect(unsungWord.style?.fontWeight, FontWeight.w400);

    expect(tester.takeException(), isNull);
  });

  testWidgets('plain LRC line (no words) renders as before, unaffected', (
    tester,
  ) async {
    const doc = LrcDocument.synced([
      LrcLine(timeMs: 10000, text: 'plain line'),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(position: const Duration(milliseconds: 15000)),
          lyricsForTrackProvider.overrideWith((ref, itemId) async => doc),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Should be a simple Text widget with correct active styling.
    // Header may have RichText widgets; find the lyric line specifically.
    final text = tester.widget<Text>(
      find.byWidgetPredicate((w) => w is Text && w.data == 'plain line'),
    );
    expect(text.style?.fontWeight, FontWeight.w600);
    expect(text.style?.fontSize, 20);
    expect(text.style?.color, isNotNull); // primary color for active line

    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a word seeks to that word time', (tester) async {
    const line = LrcLine(
      timeMs: 10000,
      text: 'hello world',
      words: [
        LyricWord(timeMs: 10000, endMs: 11000, text: 'hello'),
        LyricWord(timeMs: 11000, endMs: 12000, text: 'world'),
      ],
    );
    const doc = LrcDocument.synced([line]);

    Duration capturedSeek = Duration.zero;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(position: const Duration(milliseconds: 10500)),
          lyricsForTrackProvider.overrideWith((ref, itemId) async => doc),
          audioHandlerProvider.overrideWith(
            (ref) => _TestPlaybackHandler(onSeek: (d) => capturedSeek = d),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap the 'world' word (second word) via its TextSpan recognizer.
    final richText = tester.widget<RichText>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('hello world'),
      ),
    );
    final textSpan = richText.text as TextSpan;
    final worldSpan = textSpan.children!.whereType<TextSpan>().firstWhere(
      (s) => s.text == 'world',
    );
    final recognizer = worldSpan.recognizer as TapGestureRecognizer?;
    recognizer?.onTap?.call();
    await tester.pump();

    // Seek target = word timeMs (11000) + offsetMs (0) = 11000ms.
    expect(capturedSeek, const Duration(milliseconds: 11000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping whitespace on word line seeks to line start', (
    tester,
  ) async {
    const line = LrcLine(
      timeMs: 10000,
      text: 'hello world',
      words: [
        LyricWord(timeMs: 10000, endMs: 11000, text: 'hello'),
        LyricWord(timeMs: 11000, endMs: 12000, text: 'world'),
      ],
    );
    const doc = LrcDocument.synced([line]);

    Duration capturedSeek = Duration.zero;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(position: const Duration(milliseconds: 10500)),
          lyricsForTrackProvider.overrideWith((ref, itemId) async => doc),
          audioHandlerProvider.overrideWith(
            (ref) => _TestPlaybackHandler(onSeek: (d) => capturedSeek = d),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: LyricsPage(itemId: _itemId, onDismiss: _noop),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap the GestureDetector wrapping the lyric line (not the drag handle).
    final gestureDetector = tester.widget<GestureDetector>(
      find.byWidgetPredicate(
        (w) =>
            w is GestureDetector &&
            w.behavior == HitTestBehavior.opaque &&
            w.onTap != null &&
            w.child is Center &&
            (w.child as Center).child is RichText,
      ),
    );
    gestureDetector.onTap?.call();
    await tester.pump();

    // Seek target = line timeMs (10000) + offsetMs (0) = 10000ms.
    expect(capturedSeek, const Duration(milliseconds: 10000));
    expect(tester.takeException(), isNull);
  });
}

/// Test-only PlaybackHandler that captures seek calls without initializing
/// the audio engine. Used to verify word/line tap seek behaviour.
class _TestPlaybackHandler extends PlaybackHandler {
  _TestPlaybackHandler({required this.onSeek})
    : super(
        onTrackStarted: (_) {},
        onListened: (_, __) {},
        onResumePosition: (_) async => null,
        onProgress: (_, __) {},
        onCompleted: (_) {},
        onRefreshSource: null,
        onAutoPaused: () {},
      );

  final void Function(Duration) onSeek;

  @override
  Future<void> seek(Duration position) async {
    onSeek(position);
  }

  // Avoid binding to the real audio player in tests.
  @override
  void _bindPlayerToSession() {}
}
