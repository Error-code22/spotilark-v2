// M5 test — lyrics page RENDER path. Resolution (file IO) lives in
// lyrics_resolution_test.dart: real dart:io completions hang inside the
// widget test's fake-async zone, so this file overrides
// lyricsForTrackProvider with fixed documents and touches no filesystem,
// no drift, no path_provider (all platform futures are stubbed or absent).
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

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
}
