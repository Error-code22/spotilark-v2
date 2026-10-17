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

import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/player/presentation/player_shell.dart';
import 'package:spotilark/features/player/presentation/widgets/full_controls.dart';
import 'package:spotilark/features/player/presentation/widgets/lyrics_page.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_controls.dart';
import 'package:spotilark/features/player/presentation/widgets/queue_panel.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

List<Override> _stubs({MediaItem? item}) => [
      mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(item)),
      playbackStateProvider
          .overrideWith((ref) => Stream<PlaybackState>.value(PlaybackState())),
      // Non-empty on purpose: an empty queue skips the ListTile branch, and
      // that hiding is exactly how the missing-Material bug survived M3's
      // tests and only appeared on device (session 11).
      queueProvider.overrideWith((ref) => Stream<List<MediaItem>>.value(const [
            MediaItem(id: 'q1', title: 'Queue One'),
            MediaItem(id: 'q2', title: 'Queue Two'),
          ])),
      // Single emission (not the real 250 ms periodic stream): pumpAndSettle
      // must be able to settle.
      positionTickerProvider
          .overrideWith((ref) => Stream<Duration>.value(Duration.zero)),
      // M5: no DB / path_provider in this harness — an empty document is
      // enough to exercise the page's shell wiring (open/close/back).
      lyricsForTrackProvider.overrideWith((ref, itemId) async => null),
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
  expect(opacities, isNotEmpty, reason: 'FullControls must sit under an Opacity');
  return opacities.first.opacity;
}

void main() {
  testWidgets('no track: content shows, minibar and player are absent',
      (tester) async {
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

  testWidgets('with track: minibar expands to the full player and back',
      (tester) async {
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
    expect(_fullControlsOpacity(tester), lessThan(0.1));

    final size = tester.getSize(find.byType(PlayerShell));

    // Tap the empty left area of the minibar → expand (top_click_mask).
    await tester.tapAt(Offset(20, size.height - 32));
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), greaterThan(0.9));

    // Queue button (only hit-testable while expanded) opens the panel.
    // Assert geometry, not SlideTransition by type: the Navigator's page
    // transitions also contain SlideTransitions.
    expect(tester.getTopLeft(find.byType(QueuePanel)).dy,
        greaterThanOrEqualTo(size.height), reason: 'panel starts off-screen');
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

    // Drag-down handle collapses back to the minibar (and closes the queue).
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), lessThan(0.1));

    expect(tester.takeException(), isNull);
  });

  testWidgets('lyrics pill opens the page; back closes lyrics then the player',
      (tester) async {
    final item = MediaItem(id: 'content://media/external/audio/media/1',
        title: 'Test Song');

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

  testWidgets('system back closes the queue first, then collapses the player',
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
    expect(_fullControlsOpacity(tester), greaterThan(0.9),
        reason: 'first back must only close the queue page');

    // Back press #2 → player collapses to the minibar.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_fullControlsOpacity(tester), lessThan(0.1));

    expect(tester.takeException(), isNull);
  });
}
