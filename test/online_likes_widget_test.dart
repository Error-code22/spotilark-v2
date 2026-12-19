import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/ui/app_toast.dart';
import 'package:spotilark/features/library/data/online_favorites.dart';
import 'package:spotilark/features/library/presentation/smart_tracks_screen.dart';
import 'package:spotilark/features/library/presentation/widgets/online_track_action_sheet.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_player.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

class _ActionSheetHost extends StatelessWidget {
  const _ActionSheetHost();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: ToastOverlay()),
          Center(
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showOnlineTrackActionSheet(
                  context,
                  videoId: 'dQw4w9WgXcQ',
                  title: 'Song One',
                  uploader: 'Artist One',
                  duration: const Duration(minutes: 3),
                  onPlay: () async {},
                ),
                child: const Text('Open actions'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void main() {
  testWidgets('online action sheet adds and removes a liked track', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    await container.read(onlineFavoritesProvider.notifier).ready;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: _ActionSheetHost()),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Open actions'));
    await tester.pumpAndSettle();
    expect(find.text('Add to Liked'), findsOneWidget);

    await tester.tap(find.text('Add to Liked'));
    await tester.pumpAndSettle();
    expect(find.text('Added to Liked songs'), findsOneWidget);
    var favorites = container.read(onlineFavoritesProvider);
    expect(favorites, hasLength(1));
    expect(favorites.single.videoId, 'dQw4w9WgXcQ');
    expect(favorites.single.title, 'Song One');
    expect(favorites.single.uploader, 'Artist One');
    expect(favorites.single.durationMs, 180000);
    await container.read(onlineFavoritesProvider.notifier).persisted;

    await tester.tap(find.text('Open actions'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from Liked'), findsOneWidget);

    await tester.tap(find.text('Remove from Liked'));
    await tester.pumpAndSettle();
    expect(find.text('Removed from Liked songs'), findsOneWidget);
    favorites = container.read(onlineFavoritesProvider);
    expect(favorites, isEmpty);
    await container.read(onlineFavoritesProvider.notifier).persisted;

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Liked songs screen merges local and online favorites', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.applyScan([
      TracksCompanion.insert(
        id: const Value(7),
        title: 'Local Song',
        artist: const Value('Local Artist'),
        durationMs: const Value(180000),
        isFavorite: const Value(true),
        favoritedAtMs: const Value(1000),
      ),
    ]);
    final online = const OnlineFavorite(
      videoId: 'dQw4w9WgXcQ',
      title: 'Song Two',
      uploader: 'Artist Two',
      durationMs: 200000,
      favoritedAtMs: 2000,
    );
    await AppSettingsStore(db).set(
      'library.onlineFavorites',
      jsonEncode([online.toJson()]),
    );

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        mediaItemProvider.overrideWith(
          (ref) => Stream<MediaItem?>.value(null),
        ),
        isPlayingProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    await container.read(onlineFavoritesProvider.notifier).ready;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: SmartTracksScreen(kind: SmartTrackList.favorites),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 songs'), findsOneWidget);
    expect(find.text('Song Two'), findsOneWidget);
    expect(find.text('Local Song'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Song Two')).dy,
      lessThan(tester.getTopLeft(find.text('Local Song')).dy),
      reason: 'newest like first across local and online rows',
    );
  });

  testWidgets('desktop pill heart likes an online track', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final item = MediaItem(
      id: 'youtube:dQw4w9WgXcQ',
      title: 'Online Song',
      artist: 'Online Artist',
      duration: const Duration(minutes: 3),
      extras: const <String, dynamic>{
        'source': 'youtube',
        'videoId': 'dQw4w9WgXcQ',
      },
    );
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        mediaItemProvider.overrideWith(
          (ref) => Stream<MediaItem?>.value(item),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream<PlaybackState>.value(PlaybackState(playing: true)),
        ),
        positionTickerProvider.overrideWith(
          (ref) => Stream<Duration>.value(const Duration(seconds: 30)),
        ),
        playbackDurationProvider.overrideWith(
          (ref) => Stream<Duration?>.value(const Duration(minutes: 3)),
        ),
        miniPlayerDesktopProvider.overrideWithValue(true),
        queueProvider.overrideWith(
          (ref) => Stream<List<MediaItem>>.value([item]),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(onlineFavoritesProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(onlineFavoritesProvider.notifier).ready;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
      ),
    );
    await tester.pumpAndSettle();

    final heart = find.byKey(const ValueKey('desktop-pill-favorite'));
    expect(heart, findsOneWidget);
    expect(find.byTooltip('Like'), findsOneWidget);

    await tester.tap(heart);
    await tester.pumpAndSettle();

    final favorites = container.read(onlineFavoritesProvider);
    expect(favorites, hasLength(1));
    expect(favorites.single.videoId, 'dQw4w9WgXcQ');
    expect(favorites.single.title, 'Online Song');
    expect(find.byTooltip('Unlike'), findsOneWidget);
    await container.read(onlineFavoritesProvider.notifier).persisted;

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
