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
  bool desktop = false,
}) => [
  mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(item)),
  playbackStateProvider.overrideWith(
    (ref) => Stream<PlaybackState>.value(PlaybackState(playing: playing)),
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
  miniPlayerDesktopProvider.overrideWithValue(desktop),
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
            child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
          ),
        );
        await tester.pumpAndSettle();

        // The cover art in the mobile layout is an AlbumArt widget.
        // Find the AlbumArt and verify it received the albumId from extras.
        final albumArt = tester.widget<AlbumArt>(find.byType(AlbumArt));
        expect(
          albumArt.albumId,
          7,
          reason: 'AlbumArt should receive albumId from mediaItem.extras',
        );
        expect(
          albumArt.borderRadius,
          isNotNull,
          reason:
              'AlbumArt should have explicit borderRadius (not follow coverShapeProvider)',
        );
        expect(
          albumArt.brandedPlaceholder,
          isTrue,
          reason:
              'Pill artwork should match the list rows\' branded placeholder',
        );
      },
    );

    testWidgets(
      'progress line appears when duration > 0 and shows correct progress',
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
            child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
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
        expect(
          fractionallySizedBox.widthFactor,
          closeTo(0.25, 0.01),
          reason: 'Progress should be 25% (25s / 100s)',
        );
      },
    );

    testWidgets('progress line hidden when duration is null', (tester) async {
      final item = MediaItem(
        id: 'test-1',
        title: 'Test Song',
        artist: 'Test Artist',
        duration: null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(item: item, duration: null),
          child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
        ),
      );
      await tester.pumpAndSettle();

      // The progress line should be hidden (SizedBox.shrink) — no key.
      expect(
        find.byKey(const ValueKey('mini-progress')),
        findsNothing,
        reason: 'No progress line should render when duration is null',
      );
    });

    testWidgets('progress line hidden when duration is zero', (tester) async {
      final item = MediaItem(
        id: 'test-1',
        title: 'Test Song',
        artist: 'Test Artist',
        duration: Duration.zero,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: _stubs(item: item, duration: Duration.zero),
          child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('mini-progress')),
        findsNothing,
        reason: 'No progress line should render when duration is zero',
      );
    });

    testWidgets('progress line visible while paused when duration > 0', (
      tester,
    ) async {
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
          child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
        ),
      );
      await tester.pumpAndSettle();

      // Progress line should still be visible when paused
      expect(
        find.byKey(const ValueKey('mini-progress')),
        findsOneWidget,
        reason: 'Progress line should be visible while paused',
      );
    });

    testWidgets('desktop pill spans width and never overflows when narrow', (
      tester,
    ) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      final item = MediaItem(
        id: 'test-1',
        title: 'A Rather Long Track Title That Could Overflow',
        artist: 'Test Artist',
        duration: const Duration(minutes: 3),
      );

      for (final width in const [1280.0, 800.0, 560.0, 390.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpWidget(
          ProviderScope(
            overrides: _stubs(
              item: item,
              position: const Duration(seconds: 30),
              duration: const Duration(minutes: 3),
              desktop: true,
            ),
            child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'width $width');

        final pill = tester.getRect(find.byKey(const ValueKey('mini-pill')));
        expect(pill.left, closeTo(16, 0.5), reason: 'width $width');
        expect(pill.right, closeTo(width - 16, 0.5), reason: 'width $width');
        expect(find.byKey(const ValueKey('desktop-pill-play')), findsOneWidget);
        final heart = tester.getRect(
          find.byKey(const ValueKey('desktop-pill-favorite')),
        );
        expect(pill.contains(heart.topLeft), isTrue, reason: 'width $width');
        expect(
          pill.contains(heart.bottomRight),
          isTrue,
          reason: 'width $width',
        );
        expect(
          find.byKey(const ValueKey('desktop-pill-add-playlist')),
          findsOneWidget,
          reason: 'width $width has the add-to-playlist button',
        );

        if (width >= 800) {
          final wave = tester.getRect(
            find.byKey(const ValueKey('desktop-pill-waveform')),
          );
          final wavePaint = tester.getRect(
            find.descendant(
              of: find.byKey(const ValueKey('desktop-pill-waveform')),
              matching: find.byType(CustomPaint),
            ),
          );
          expect(wavePaint.height, closeTo(22, 0.5), reason: 'width $width');
          expect(
            wavePaint.width,
            lessThanOrEqualTo(340.5),
            reason: 'width $width',
          );
          expect(
            wave.center.dx,
            closeTo(pill.center.dx, 1),
            reason: 'width $width centres the waveform row',
          );
          expect(
            wavePaint.center.dx,
            closeTo(pill.center.dx, 1),
            reason: 'width $width centres the waveform itself',
          );
          final posRect = tester.getRect(find.text('0:30'));
          final durRect = tester.getRect(find.text('3:00'));
          expect(
            posRect.right,
            lessThanOrEqualTo(wavePaint.left - 5.5),
            reason: 'width $width puts position at the wave start',
          );
          expect(
            durRect.left,
            greaterThanOrEqualTo(wavePaint.right + 5.5),
            reason: 'width $width puts duration at the wave end',
          );
          expect(
            posRect.center.dy,
            closeTo(wavePaint.center.dy, 1),
            reason: 'width $width aligns position with the wave',
          );
          expect(
            durRect.center.dy,
            closeTo(wavePaint.center.dy, 1),
            reason: 'width $width aligns duration with the wave',
          );
          expect(
            heart.right,
            lessThanOrEqualTo(wavePaint.left + 0.5),
            reason: 'width $width puts the heart left of the wave',
          );
          expect(
            wavePaint.left - heart.right,
            greaterThan(24),
            reason: 'width $width keeps the heart clear of the wave',
          );
          final transportRects = [
            for (final key in const [
              'desktop-pill-back10',
              'desktop-pill-prev',
              'desktop-pill-play',
              'desktop-pill-next',
              'desktop-pill-forward10',
            ])
              tester.getRect(find.byKey(ValueKey(key))),
          ];
          for (final control in transportRects) {
            expect(
              control.bottom,
              lessThanOrEqualTo(wavePaint.top + 0.5),
              reason: 'width $width puts the transport above the wave',
            );
            expect(
              control.left,
              greaterThanOrEqualTo(wavePaint.left - 0.5),
              reason: 'width $width keeps transport over the wave',
            );
            expect(
              control.right,
              lessThanOrEqualTo(wavePaint.right + 0.5),
              reason: 'width $width keeps transport over the wave',
            );
          }
          expect(
            transportRects[2].center.dx,
            closeTo(wavePaint.center.dx, 1),
            reason: 'width $width centres play/pause above the wave',
          );
          expect(
            (transportRects.first.left + transportRects.last.right) / 2,
            closeTo(wavePaint.center.dx, 1),
            reason: 'width $width centres the transport row above the wave',
          );
          final toggle = tester.getRect(
            find.byKey(const ValueKey('desktop-now-playing-toggle')),
          );
          expect(
            toggle.left,
            greaterThanOrEqualTo(wavePaint.right - 0.5),
            reason: 'width $width puts the panel toggle right of the wave',
          );
          final add = tester.getRect(
            find.byKey(const ValueKey('desktop-pill-add-playlist')),
          );
          expect(
            add.left,
            greaterThanOrEqualTo(wavePaint.right - 0.5),
            reason: 'width $width puts the add button right of the wave',
          );
          expect(
            add.right,
            lessThanOrEqualTo(toggle.left + 0.5),
            reason: 'width $width keeps add beside the panel toggle',
          );
          expect(pill.contains(toggle.topLeft), isTrue, reason: 'width $width');
          expect(
            pill.contains(toggle.bottomRight),
            isTrue,
            reason: 'width $width',
          );
          final art = tester.widget<AlbumArt>(
            find.descendant(
              of: find.byKey(const ValueKey('mini-pill')),
              matching: find.byType(AlbumArt),
            ),
          );
          expect(art.size, 60, reason: 'width $width shows the larger cover');
          expect(find.text('0:30'), findsOneWidget);
          expect(find.text('3:00'), findsOneWidget);
        } else {
          expect(
            find.byKey(const ValueKey('desktop-pill-waveform')),
            findsNothing,
            reason: 'width $width hides waveform to avoid overflow',
          );
        }
      }
    });
  });
}
