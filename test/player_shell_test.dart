// M3 test — PlayerShell motion: hidden minibar with no track, expand/collapse
// with a track, queue panel toggle. Audio providers are stubbed (no
// AudioService / just_audio platform exists in a widget test — and
// PlaybackHandler must never be constructed here: its constructor creates a
// real AudioPlayer, so audioHandlerProvider stays un-overridden and is only
// read on user actions the tests never perform).
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/presentation/connect_now_playing_status.dart';
import 'package:spotilark/features/equalizer/data/eq_controller.dart';
import 'package:spotilark/features/library/data/art_cache.dart';
import 'package:spotilark/features/library/presentation/widgets/album_art.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/player/presentation/player_shell.dart';
import 'package:spotilark/features/player/presentation/widgets/eq_panel.dart';
import 'package:spotilark/features/player/presentation/widgets/lyrics_page.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_controls.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_player.dart';
import 'package:spotilark/features/player/presentation/widgets/now_playing_portrait.dart';
import 'package:spotilark/features/player/presentation/widgets/now_playing_vinyl.dart';
import 'package:spotilark/features/player/presentation/widgets/queue_panel.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

List<Override> _stubs({
  MediaItem? item,
  Stream<PlaybackState>? playbackState,
}) => [
  // Widget tests run on a Windows host; force the mobile pill layout so the
  // marquee does not loop forever inside pumpAndSettle.
  miniPlayerDesktopProvider.overrideWithValue(false),
  mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(item)),
  playbackStateProvider.overrideWith(
    (ref) => playbackState ?? Stream<PlaybackState>.value(PlaybackState()),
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
  // The mini progress line and waveforms prefer the engine's live duration;
  // mirror the item's duration when one is supplied.
  playbackDurationProvider.overrideWith(
    (ref) => Stream<Duration?>.value(item?.duration),
  ),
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
  // Android-only EQ stack: the test VM is not Android, so force the supported
  // path (with a null session below) to exercise the "start playing" state.
  eqPlatformSupportedProvider.overrideWithValue(true),
  eqSessionIdProvider.overrideWith((ref) => Stream<int?>.value(null)),
  // Connect status is rendered only in the full player and normally restores
  // the saved pairing from the DB on first read (a drift timer in the test
  // binding); the shell harness has no Connect session.
  connectNowPlayingStatusProvider.overrideWithValue(null),
];

/// Opacity of the redesigned now-playing layer (wraps [PortraitNowPlaying] /
/// [VinylNowPlaying]). Returns 0 while the layer is unmounted (collapsed).
double _nowPlayingOpacity(WidgetTester tester) {
  final host = find.byWidgetPredicate(
    (widget) => widget is PortraitNowPlaying || widget is VinylNowPlaying,
  );
  if (host.evaluate().isEmpty) return 0;
  final opacities = tester.widgetList<Opacity>(
    find.ancestor(of: host, matching: find.byType(Opacity)),
  );
  expect(
    opacities,
    isNotEmpty,
    reason: 'the now-playing face must sit under an Opacity',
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
    expect(find.byType(PortraitNowPlaying), findsNothing);
    expect(find.byType(VinylNowPlaying), findsNothing);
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

    // Collapsed: the existing MiniPlayer pill is mounted, the morph title is
    // visible, and the full player is unmounted.
    expect(find.byType(MiniControls), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.text('Test Song'), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-progress')), findsOneWidget);
    // Collapsed shell does not mount the now-playing tree at all.
    expect(find.byType(PortraitNowPlaying), findsNothing);
    expect(_nowPlayingOpacity(tester), lessThan(0.1));

    final size = tester.getSize(find.byType(PlayerShell));

    // The mobile pill carries its own transport (previous / play / next).
    expect(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byIcon(Icons.skip_previous),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byIcon(Icons.skip_next),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byIcon(Icons.play_circle_fill),
      ),
      findsOneWidget,
    );

    // Tap the empty left area of the minibar → expand (top_click_mask).
    await tester.tapAt(Offset(20, size.height - 32));
    await tester.pumpAndSettle();
    expect(_nowPlayingOpacity(tester), greaterThan(0.9));

    // Queue button (only hit-testable while expanded) opens the panel.
    // Assert geometry, not SlideTransition by type: the Navigator's page
    // transitions also contain SlideTransitions.
    expect(
      tester.getTopLeft(find.byType(QueuePanel)).dy,
      greaterThanOrEqualTo(size.height),
      reason: 'panel starts off-screen',
    );
    await tester.tap(find.byKey(const ValueKey('queue-tab')));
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
    expect(_nowPlayingOpacity(tester), lessThan(0.1));

    expect(tester.takeException(), isNull);
  });

  _shellTest(
    'collapse after a rebuild while expanded leaves the app interactive',
    (tester) async {
      final playback = StreamController<PlaybackState>();
      addTearDown(playback.close);
      playback.add(PlaybackState());
      final item = MediaItem(
        id: 'test-1',
        title: 'Test Song',
        artist: 'An Artist',
        duration: const Duration(minutes: 3),
      );
      var taps = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(item: item, playbackState: playback.stream),
          child: MaterialApp(
            home: PlayerShell(
              child: Scaffold(
                body: Center(
                  child: TextButton(
                    key: const ValueKey('library-action'),
                    onPressed: () => taps++,
                    child: const Text('LIBRARY CONTENT'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(PlayerShell));
      await tester.tapAt(Offset(20, size.height - 32));
      await tester.pumpAndSettle();
      expect(_nowPlayingOpacity(tester), greaterThan(0.9));

      // Rebuild the shell while the full player is open (a playlist track
      // change or play/pause does this on device).
      playback.add(PlaybackState(playing: true));
      await tester.pump();
      await tester.pump();
      expect(_nowPlayingOpacity(tester), greaterThan(0.9));

      // Collapse back to the mini pill without any further shell rebuild.
      await tester.dragFrom(
        Offset(size.width / 2, size.height * 0.25),
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();
      expect(_nowPlayingOpacity(tester), lessThan(0.1));

      // The app content under the shell must accept taps again.
      await tester.tap(find.byKey(const ValueKey('library-action')));
      await tester.pump();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    },
  );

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

    // Shape routing picks the vinyl landscape layout; it owns collapse and a
    // height-constrained two-column body.
    expect(find.byType(VinylNowPlaying), findsOneWidget);
    expect(find.byType(PortraitNowPlaying), findsNothing);
    expect(find.byTooltip('Collapse player'), findsOneWidget);
    expect(find.text('Test Song'), findsWidgets);
    expect(
      tester.takeException(),
      isNull,
      reason: 'landscape layout must not overflow',
    );

    await tester.tap(find.byTooltip('Collapse player'));
    await tester.pumpAndSettle();
    expect(find.byType(VinylNowPlaying), findsNothing);
    expect(_nowPlayingOpacity(tester), lessThan(0.1));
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

    // The lyrics tab pill toggles the inline card; the card itself opens the
    // full-screen lyrics page. The page starts below the screen (same
    // geometry assertion style as the queue panel — the panel widget exists
    // in the tree even when closed, just translated off-screen).
    expect(
      tester.getTopLeft(find.byType(LyricsPage)).dy,
      greaterThanOrEqualTo(size.height),
      reason: 'page starts off-screen',
    );
    await tester.tap(find.byKey(const ValueKey('lyrics-card')));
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
    expect(_nowPlayingOpacity(tester), greaterThan(0.9));
    expect(
      tester.getTopLeft(find.byType(LyricsPage)).dy,
      greaterThanOrEqualTo(size.height),
      reason: 'page must be back off-screen',
    );

    // Back #2 → player collapses to the minibar.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_nowPlayingOpacity(tester), lessThan(0.1));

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
    await tester.tap(find.byKey(const ValueKey('queue-tab')));
    await tester.pumpAndSettle();

    // Back press #1 → queue closes, player stays expanded. (handlePopRoute is
    // the framework entry point for Android's popRoute; the shell's
    // WidgetsBindingObserver.didPopRoute intercepts it above the routes.)
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(
      _nowPlayingOpacity(tester),
      greaterThan(0.9),
      reason: 'first back must only close the queue page',
    );

    // Back press #2 → player collapses to the minibar.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_nowPlayingOpacity(tester), lessThan(0.1));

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
      expect(_nowPlayingOpacity(tester), greaterThan(0.9));

      // The strip is reachable again — the lyrics card opens the full-screen
      // page (sub-pages are mutually exclusive by construction: each opening
      // reverses the others).
      await tester.tap(find.byKey(const ValueKey('lyrics-card')));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(LyricsPage)).dy,
        lessThan(size.height * 0.5),
      );
      expect(find.byKey(const ValueKey('play-top')), findsOneWidget);

      // Back #2 → lyrics closes, player stays expanded.
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(_nowPlayingOpacity(tester), greaterThan(0.9));

      // Back #3 → collapse to the minibar.
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(_nowPlayingOpacity(tester), lessThan(0.1));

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
