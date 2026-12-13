// M3 test — PlayerShell motion: hidden minibar with no track, expand/collapse
// with a track, queue panel toggle. Audio providers are stubbed (no
// AudioService / just_audio platform exists in a widget test — and
// PlaybackHandler must never be constructed here: its constructor creates a
// real AudioPlayer, so audioHandlerProvider stays un-overridden and is only
// read on user actions the tests never perform).
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/equalizer/data/eq_controller.dart';
import 'package:spotilark/features/library/data/art_cache.dart';
import 'package:spotilark/features/library/presentation/widgets/album_art.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/player/presentation/player_shell.dart';
import 'package:spotilark/features/player/presentation/widgets/eq_panel.dart';
import 'package:spotilark/features/player/presentation/widgets/full_controls.dart';
import 'package:spotilark/features/player/presentation/widgets/lyrics_page.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_controls.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_player.dart';
import 'package:spotilark/features/player/presentation/widgets/queue_panel.dart';
import 'package:spotilark/features/player/presentation/widgets/waveform_seek_bar.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

List<Override> _stubs({MediaItem? item}) => [
  mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(item)),
  playbackStateProvider.overrideWith(
    (ref) => Stream<PlaybackState>.value(PlaybackState()),
  ),
  // The player's heart reads the DB row behind the current item. This
  // render-only harness has no DB, so stub the lookup alongside the item.
  currentTrackProvider.overrideWith((ref) => Stream.value(null)),
  // Non-empty on purpose: an empty queue skips the ListTile branch, and
  // that hiding is exactly how the missing-Material bug survived M3's
  // tests and only appeared on device (session 11).
  queueProvider.overrideWith(
    (ref) => Stream<List<MediaItem>>.value(const [
      MediaItem(id: 'q1', title: 'Queue One'),
      MediaItem(id: 'q2', title: 'Queue Two'),
    ]),
  ),
  // Single emission (not the real 250 ms periodic stream): pumpAndSettle
  // must be able to settle.
  positionTickerProvider.overrideWith(
    (ref) => Stream<Duration>.value(Duration.zero),
  ),
  // The waveform prefers the engine's live duration. This harness has no real
  // PlaybackHandler, so mirror the MediaItem's duration.
  playbackDurationProvider.overrideWith((ref) => Stream<Duration?>.value(null)),
  // M5: no DB / path_provider in this harness — an empty document is
  // enough to exercise the page's shell wiring (open/close/back).
  lyricsForTrackProvider.overrideWith((ref, itemId) async => null),
  // Cover art is a platform-channel call in production; the harness only
  // asserts the albumId plumbing, so an immediate miss is enough.
  albumArtProvider.overrideWith((ref, albumId) async => null),
  // M8d: the empty state auto-fetches when online search is on; keep it
  // OFF so this harness never reaches a DB, path_provider or the network.
  lyricsOnlineProvider.overrideWith(_OnlineOff.new),
  // M6: the always-mounted EQ panel watches the session stream — stub a
  // null session so the real handler stays unconstructed here too (the
  // controller then renders its "start playing" state).
  eqSessionIdProvider.overrideWith((ref) => Stream<int?>.value(null)),
];

/// Opacity of the full-player control block (the Opacity ancestor of
/// [FullControls] the shell fades 0.35 → 0.75 during the expand).
double _fullControlsOpacity(WidgetTester tester) {
  final opacities = tester.widgetList<Opacity>(
    find.ancestor(
      of: find.byType(FullControls),
      matching: find.byType(Opacity),
    ),
  );
  expect(
    opacities,
    isNotEmpty,
    reason: 'FullControls must sit under an Opacity',
  );
  return opacities.first.opacity;
}

/// M7: fake for the fullscreen-hide contract (real one flips from the video
/// player's lifecycle).
class _HiddenShell extends ShellHiddenController {
  @override
  bool build() => true;
}

/// M8d: online lyrics search OFF (the real default is ON; enabling it here
/// would send this render-only harness into the network chain).
class _OnlineOff extends LyricsOnlineController {
  @override
  bool build() => false;
}

/// Widget tests default to an 800x600 landscape surface; this file exercises
/// the portrait player geometry. Every test gets a phone-shaped viewport, and
/// the landscape test overrides it explicitly.
void _shellTest(String description, WidgetTesterCallback body) {
  testWidgets(description, (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await body(tester);
  });
}

void main() {
  _shellTest('no track: content shows, minibar and player are absent', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: _stubs(),
        child: const MaterialApp(
          home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('LIBRARY CONTENT'), findsOneWidget);
    expect(find.byType(MiniControls), findsNothing);
    expect(find.byType(FullControls), findsNothing);
    expect(tester.takeException(), isNull);
  });

  _shellTest('cover art resolves from the media item albumId extras', (
    tester,
  ) async {
    final item = MediaItem(
      id: 'test-1',
      title: 'Test Song',
      extras: const {'albumId': 42},
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: _stubs(item: item),
        child: const MaterialApp(
          home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The morph cover is M4's AlbumArt, not M3's placeholder; the albumId
    // rides on the MediaItem (the shell has no DB row) and the morph supplies
    // the rounded-square radius.
    final art = tester.widget<AlbumArt>(find.byType(AlbumArt));
    expect(art.albumId, 42);
    expect(art.borderRadius, isNotNull);
    expect(tester.takeException(), isNull);
  });

  _shellTest('with track: minibar expands to the full player and back', (
    tester,
  ) async {
    final item = MediaItem(
      id: 'test-1',
      title: 'Test Song',
      artist: 'An Artist',
      duration: const Duration(minutes: 3),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: _stubs(item: item),
        child: const MaterialApp(
          home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Collapsed: minibar controls present, morph title visible, full player
    // faded out.
    expect(find.byType(MiniControls), findsOneWidget);
    expect(find.text('Test Song'), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-progress-line')), findsOneWidget);
    expect(find.byType(WaveformSeekBar), findsOneWidget);
    expect(_fullControlsOpacity(tester), lessThan(0.1));

    final size = tester.getSize(find.byType(PlayerShell));

    // The transport line floats inside the sheet, inset from its top edge, and
    // is a rounded pill rather than a sliver pinned to the border.
    final line = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('mini-progress-line')),
    );
    expect(line.borderRadius, isNot(BorderRadius.zero));
    final barTop = size.height - PlayerShell.miniBarHeight;
    // 1 dp of the measured offset is the sheet's top hairline border; the rest
    // is the hover gap the line must keep so it never looks pinned to the edge.
    expect(
      tester
          .getTopLeft(find.byKey(const ValueKey('mini-progress-line')))
          .dy,
      greaterThanOrEqualTo(barTop + 6),
      reason: 'line hovers clear of the collapsed sheet top',
    );
    // The reference player's mini line runs the full transport width (left 76,
    // right 12), starting a few dp clear of the cover — a short line was the
    // session-39 regression.
    expect(
      tester.getSize(find.byKey(const ValueKey('mini-progress-line'))).width,
      size.width - 88,
      reason: 'line spans the sheet, not just the title block',
    );

    // The locked mini transport is just a large filled play plus a tonal next;
    // repeat/mode and previous were deliberately removed from the bar.
    expect(find.byKey(const ValueKey('mini-play')), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-next')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MiniControls),
        matching: find.byIcon(Icons.skip_previous),
      ),
      findsNothing,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('mini-play'))),
      const Size(44, 44),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('mini-next'))),
      const Size(36, 36),
    );

    // Tap the empty left area of the minibar → expand (top_click_mask).
    await tester.tapAt(Offset(20, size.height - 32));
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), greaterThan(0.9));

    // Queue button (only hit-testable while expanded) opens the panel.
    // Assert geometry, not SlideTransition by type: the Navigator's page
    // transitions also contain SlideTransitions.
    expect(
      tester.getTopLeft(find.byType(QueuePanel)).dy,
      greaterThanOrEqualTo(size.height),
      reason: 'panel starts off-screen',
    );
    await tester.tap(find.byIcon(Icons.queue_music));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(QueuePanel)).dy,
      lessThan(size.height * 0.75),
      reason: 'panel slides up over the lower player face',
    );
    expect(find.text('Playing queue'), findsOneWidget);
    // Real rows render (a ListTile needs the shell's transparent Material —
    // regression guard for the device bug).
    expect(find.text('Queue One'), findsOneWidget);

    // While a page is open the compact header replaces iv_back (dump
    // sub-page states) — close the queue via its own drag handle first.
    // (Panels stay in the tree — assert geometry, never findsNothing.)
    await tester.tap(find.byKey(const ValueKey('queue-handle')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(QueuePanel)).dy,
      greaterThanOrEqualTo(size.height - 1),
      reason: 'queue slid back below the screen',
    );

    // Then a swipe DOWN on the player face collapses back to the minibar —
    // the drag surface is the only collapse affordance (no header chevron).
    // The release must pass the midpoint (t < 0.5) to snap to the minibar.
    await tester.dragFrom(
      Offset(size.width / 2, size.height * 0.25),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), lessThan(0.1));

    expect(tester.takeException(), isNull);
  });

  _shellTest('landscape uses the two-column player and can collapse', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1.0;

    final item = MediaItem(
      id: 'test-1',
      title: 'Test Song',
      artist: 'An Artist',
      duration: const Duration(minutes: 3),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: _stubs(item: item),
        child: const MaterialApp(
          home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final size = tester.getSize(find.byType(PlayerShell));
    await tester.tapAt(Offset(20, size.height - 32));
    await tester.pumpAndSettle();

    // The dedicated landscape stage has its own collapse control and a
    // height-constrained two-column layout (no 720-wide portrait geometry).
    expect(find.byTooltip('Collapse player'), findsOneWidget);
    expect(find.text('Test Song'), findsWidgets);
    expect(
      tester.takeException(),
      isNull,
      reason: 'landscape layout must not overflow',
    );

    await tester.tap(find.byTooltip('Collapse player'));
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), lessThan(0.1));
    expect(tester.takeException(), isNull);
  });

  _shellTest('lyrics pill opens the page; back closes lyrics then the player', (
    tester,
  ) async {
    final item = MediaItem(
      id: 'content://media/external/audio/media/1',
      title: 'Test Song',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: _stubs(item: item),
        child: const MaterialApp(
          home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final size = tester.getSize(find.byType(PlayerShell));
    await tester.tapAt(Offset(20, size.height - 32)); // expand
    await tester.pumpAndSettle();

    // The lyrics tab handle is on the expanded face; the page starts below
    // the screen (same geometry assertion style as the queue panel — the
    // panel widget exists in the tree even when closed, just translated
    // off-screen by its SlideTransition, and its header makes find.text
    // ambiguous with the pill label, hence the key).
    expect(
      tester.getTopLeft(find.byType(LyricsPage)).dy,
      greaterThanOrEqualTo(size.height),
      reason: 'page starts off-screen',
    );
    await tester.tap(find.byKey(const ValueKey('lyrics-tab')));
    await tester.pumpAndSettle();
    expect(find.byType(LyricsPage), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(LyricsPage)).dy,
      lessThan(size.height * 0.6),
      reason: 'lyrics page slides up over the lower player face',
    );
    expect(find.text('No lyrics found'), findsOneWidget); // empty stub doc

    // Back #1 → lyrics page closes, player stays expanded.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), greaterThan(0.9));
    expect(
      tester.getTopLeft(find.byType(LyricsPage)).dy,
      greaterThanOrEqualTo(size.height),
      reason: 'page must be back off-screen',
    );

    // Back #2 → player collapses to the minibar.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), lessThan(0.1));

    expect(tester.takeException(), isNull);
  });

  _shellTest('system back closes the queue first, then collapses the player', (
    tester,
  ) async {
    final item = MediaItem(id: 'test-1', title: 'Test Song');

    await tester.pumpWidget(
      ProviderScope(
        overrides: _stubs(item: item),
        child: const MaterialApp(
          home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Expand, then open the queue.
    final size = tester.getSize(find.byType(PlayerShell));
    await tester.tapAt(Offset(20, size.height - 32));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.queue_music));
    await tester.pumpAndSettle();

    // Back press #1 → queue closes, player stays expanded. (handlePopRoute is
    // the framework entry point for Android's popRoute; the shell's
    // WidgetsBindingObserver.didPopRoute intercepts it above the routes.)
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(
      _fullControlsOpacity(tester),
      greaterThan(0.9),
      reason: 'first back must only close the queue page',
    );

    // Back press #2 → player collapses to the minibar.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), lessThan(0.1));

    expect(tester.takeException(), isNull);
  });

  _shellTest(
    'M6b: eq tab opens the compact-header page; back restores the strip',
    (tester) async {
      final item = MediaItem(id: 'test-1', title: 'Test Song');

      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(item: item),
          child: const MaterialApp(
            home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(PlayerShell));
      await tester.tapAt(Offset(20, size.height - 32)); // expand
      await tester.pumpAndSettle();

      // Sub-page closed: no compact header (p≈0 → not in tree), no session →
      // the EQ page waits below the screen.
      expect(find.byKey(const ValueKey('play-top')), findsNothing);
      expect(
        tester.getTopLeft(find.byType(EqPanel)).dy,
        greaterThanOrEqualTo(size.height - 1),
        reason: 'EQ page starts off-screen',
      );

      await tester.tap(find.byKey(const ValueKey('eq-tab')));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(EqPanel)).dy,
        lessThan(size.height * 0.5),
        reason: 'EQ page slides in at 15.6%h (dump geometry)',
      );
      // Stubbed null session → the panel's empty state.
      expect(find.text('Start playing to use the equalizer'), findsOneWidget);
      // The compact header transport fades in with the page.
      expect(find.byKey(const ValueKey('play-top')), findsOneWidget);

      // Back #1 → EQ page closes (header fades out with it), player stays
      // expanded — the panel covered the strip while open, same as on device.
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(EqPanel)).dy,
        greaterThanOrEqualTo(size.height - 1),
        reason: 'EQ page must be back off-screen',
      );
      expect(find.byKey(const ValueKey('play-top')), findsNothing);
      expect(_fullControlsOpacity(tester), greaterThan(0.9));

      // The strip is reachable again — lyrics opens (sub-pages are mutually
      // exclusive by construction: each opening reverses the others).
      await tester.tap(find.byKey(const ValueKey('lyrics-tab')));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(LyricsPage)).dy,
        lessThan(size.height * 0.5),
      );
      expect(find.byKey(const ValueKey('play-top')), findsOneWidget);

      // Back #2 → lyrics closes, player stays expanded.
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(_fullControlsOpacity(tester), greaterThan(0.9));

      // Back #3 → collapse to the minibar.
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(_fullControlsOpacity(tester), lessThan(0.1));

      expect(tester.takeException(), isNull);
    },
  );

  _shellTest('M7: shellHiddenProvider hides the player chrome, not content', (
    tester,
  ) async {
    // The video player (a fullscreen route) flips this so the minibar cannot
    // float over the video. The routed content MUST stay mounted: removing
    // the Navigator rebuilds the route from its URL without `extra` (the
    // /video VideoArgs regression), and the video screen hides again.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._stubs(
            item: MediaItem(id: 'x', title: 'Now Playing'),
          ),
          shellHiddenProvider.overrideWith(() => _HiddenShell()),
        ],
        child: const MaterialApp(
          home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
        ),
      ),
    );

    expect(find.text('LIBRARY CONTENT'), findsOneWidget);
    expect(find.byType(MiniControls), findsNothing);
    // Minibar strip (MiniPlayer) must also be absent when hidden.
    expect(find.byType(MiniPlayer), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
