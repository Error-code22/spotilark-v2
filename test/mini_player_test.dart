// MiniPlayer widget tests — covers artwork resolution for local media items
// and the mobile progress line visibility/progress.
// Stubs the playback providers (no real AudioService/just_audio in widget tests).
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/library/presentation/widgets/album_art.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_player.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

List<Override> _stubs({
  MediaItem? item,
  Duration? position,
  Duration? duration,
  bool playing = false,
}) =>
    [
      mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(item)),
      playbackStateProvider.overrideWith(
        (ref) => Stream<PlaybackState>.value(
          PlaybackState(playing: playing),
        ),
      ),
      positionTickerProvider.overrideWith(
        (ref) => Stream<Duration>.value(position ?? Duration.zero),
      ),
      playbackDurationProvider.overrideWith(
        (ref) => Stream<Duration?>.value(duration),
      ),
      // The player's heart reads the DB row behind the current item — stub it.
      // Using currentTrackProvider from playback_providers would require the DB,
      // so we let it use the default (it won't be queried in these tests).
      currentTrackProvider.overrideWith((ref) => Stream.value(null)),
      // The desktop host would otherwise pick the desktop pill layout.
      miniPlayerDesktopProvider.overrideWithValue(false),
      // Queue is non-empty on purpose so the ListTile branch renders.
      queueProvider.overrideWith(
        (ref) => Stream<List<MediaItem>>.value(const [
          MediaItem(id: 'q1', title: 'Queue One'),
        ]),
      ),
    ];

void main() {
  group('MiniPlayer', () {
    testWidgets(
        'local MediaItem with extras.albumId renders AlbumArt (not just CoverArt)',
        (tester) async {
      // A local track that carries albumId in extras (like real mediaItemForTrack does).
      final item = MediaItem(
        id: 'content://media/external/audio/media/123',
        title: 'Local Song',
        artist: 'Local Artist',
        duration: const Duration(minutes: 3),
        extras: {'albumId': 7},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(item: item),
          child: const MaterialApp(
            home: Scaffold(body: MiniPlayer()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The cover art in the mobile layout is an AlbumArt widget.
      // Find the AlbumArt and verify it received the albumId from extras.
      final albumArt = tester.widget<AlbumArt>(find.byType(AlbumArt));
      expect(albumArt.albumId, 7,
          reason: 'AlbumArt should receive albumId from mediaItem.extras');
      expect(albumArt.borderRadius, isNotNull,
          reason: 'AlbumArt should have explicit borderRadius (not follow coverShapeProvider)');
      expect(albumArt.brandedPlaceholder, isTrue,
          reason: 'Pill artwork should match the list rows\' branded placeholder');
    });

    testWidgets('progress line appears when duration > 0 and shows correct progress',
        (tester) async {
      final item = MediaItem(
        id: 'test-1',
        title: 'Test Song',
        artist: 'Test Artist',
        duration: const Duration(seconds: 100),
      );

      // Start at position 25s (25% progress)
      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(
            item: item,
            position: const Duration(seconds: 25),
            duration: const Duration(seconds: 100),
          ),
          child: const MaterialApp(
            home: Scaffold(body: MiniPlayer()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The mobile progress line carries a stable key.
      expect(find.byKey(const ValueKey('mini-progress')), findsOneWidget);

      // Verify the played portion has widthFactor ~0.25
      final fractionallySizedBox = tester.widget<FractionallySizedBox>(
        find.descendant(
          of: find.byKey(const ValueKey('mini-progress')),
          matching: find.byType(FractionallySizedBox),
        ),
      );
      expect(fractionallySizedBox.widthFactor, closeTo(0.25, 0.01),
          reason: 'Progress should be 25% (25s / 100s)');
    });

    testWidgets('progress line hidden when duration is null',
        (tester) async {
      final item = MediaItem(
        id: 'test-1',
        title: 'Test Song',
        artist: 'Test Artist',
        duration: null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(item: item, duration: null),
          child: const MaterialApp(
            home: Scaffold(body: MiniPlayer()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The progress line should be hidden (SizedBox.shrink) — no key.
      expect(find.byKey(const ValueKey('mini-progress')), findsNothing,
          reason: 'No progress line should render when duration is null');
    });

    testWidgets('progress line hidden when duration is zero',
        (tester) async {
      final item = MediaItem(
        id: 'test-1',
        title: 'Test Song',
        artist: 'Test Artist',
        duration: Duration.zero,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(item: item, duration: Duration.zero),
          child: const MaterialApp(
            home: Scaffold(body: MiniPlayer()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('mini-progress')), findsNothing,
          reason: 'No progress line should render when duration is zero');
    });

    testWidgets('progress line visible while paused when duration > 0',
        (tester) async {
      final item = MediaItem(
        id: 'test-1',
        title: 'Test Song',
        artist: 'Test Artist',
        duration: const Duration(seconds: 100),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(
            item: item,
            position: const Duration(seconds: 50),
            duration: const Duration(seconds: 100),
            playing: false, // paused
          ),
          child: const MaterialApp(
            home: Scaffold(body: MiniPlayer()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Progress line should still be visible when paused
      expect(find.byKey(const ValueKey('mini-progress')), findsOneWidget,
          reason: 'Progress line should be visible while paused');
    });
  });
}