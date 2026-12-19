import 'package:audio_service/audio_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/online_favorites.dart';
import 'package:spotilark/features/streaming/online_search.dart';

const _key = 'library.onlineFavorites';

const _one = OnlineTrack(
  videoId: 'dQw4w9WgXcQ',
  title: 'Song One',
  uploader: 'Artist One',
  duration: Duration(minutes: 3),
  thumbnailUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
);

const _two = OnlineTrack(
  videoId: 'abcdefghijk',
  title: 'Song Two',
  uploader: 'Artist Two',
);

ProviderContainer _container(AppDatabase db) {
  final container = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('OnlineFavoritesController', () {
    test('persists likes and restores them newest-first', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final first = _container(db);
      final notifier = first.read(onlineFavoritesProvider.notifier);
      await notifier.ready;
      expect(first.read(onlineFavoritesProvider), isEmpty);

      notifier.setFavorite(_one, favorite: true);
      expect(notifier.isFavorite(_one.videoId), isTrue);
      expect(first.read(onlineFavoritesProvider).single.title, 'Song One');
      expect(first.read(onlineFavoritesProvider).single.durationMs, 180000);

      notifier.setFavorite(_two, favorite: true);
      await notifier.persisted;
      expect(first.read(onlineFavoritesProvider), hasLength(2));
      expect(first.read(onlineFavoritesProvider).first.videoId, _two.videoId);

      final raw = await AppSettingsStore(db).get(_key);
      expect(raw, contains(_one.videoId));
      expect(raw, contains(_two.videoId));

      final second = _container(db);
      await second.read(onlineFavoritesProvider.notifier).ready;
      final restored = second.read(onlineFavoritesProvider);
      expect(restored, hasLength(2));
      expect(restored[0].videoId, _two.videoId);
      expect(restored[0].title, 'Song Two');
      expect(restored[1].videoId, _one.videoId);
      expect(restored[1].uploader, 'Artist One');
      expect(restored[1].durationMs, 180000);
      expect(restored[1].thumbnailUrl, _one.thumbnailUrl);
    });

    test('unliking removes the track and persists the removal', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final first = _container(db);
      final notifier = first.read(onlineFavoritesProvider.notifier);
      await notifier.ready;
      notifier.setFavorite(_one, favorite: true);
      await notifier.persisted;

      notifier.setFavorite(_one, favorite: false);
      expect(notifier.isFavorite(_one.videoId), isFalse);
      expect(first.read(onlineFavoritesProvider), isEmpty);
      await notifier.persisted;

      final second = _container(db);
      await second.read(onlineFavoritesProvider.notifier).ready;
      expect(second.read(onlineFavoritesProvider), isEmpty);
    });

    test('mutations made before hydration survive the restore merge', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await AppSettingsStore(db).set(
        _key,
        '[{"videoId":"${_one.videoId}","title":"Stored",'
            '"uploader":"Artist One","durationMs":180000,"favoritedAtMs":100}]',
      );

      final container = _container(db);
      final notifier = container.read(onlineFavoritesProvider.notifier);
      // Do not await ready first: this tap races the settings read.
      notifier.setFavorite(_two, favorite: true);
      await notifier.ready;
      final favorites = container.read(onlineFavoritesProvider);
      expect(favorites.map((f) => f.videoId), containsAll([_one.videoId, _two.videoId]));
      expect(favorites, hasLength(2));
      await notifier.persisted;
    });

    test('pending unlike wins over the stored list after hydration', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await AppSettingsStore(db).set(
        _key,
        '[{"videoId":"${_one.videoId}","title":"Stored",'
            '"uploader":"Artist One","durationMs":180000,"favoritedAtMs":100}]',
      );

      final container = _container(db);
      final notifier = container.read(onlineFavoritesProvider.notifier);
      notifier.setFavorite(_one, favorite: false);
      await notifier.ready;
      expect(container.read(onlineFavoritesProvider), isEmpty);
      await notifier.persisted;

      final second = _container(db);
      await second.read(onlineFavoritesProvider.notifier).ready;
      expect(second.read(onlineFavoritesProvider), isEmpty);
    });

    test('corrupt settings JSON falls back to an empty list', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await AppSettingsStore(db).set(_key, '{not json');
      final container = _container(db);
      await container.read(onlineFavoritesProvider.notifier).ready;
      expect(container.read(onlineFavoritesProvider), isEmpty);
    });

    test('re-liking an existing track moves it to the front', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final container = _container(db);
      final notifier = container.read(onlineFavoritesProvider.notifier);
      await notifier.ready;
      notifier.setFavorite(_one, favorite: true);
      notifier.setFavorite(_two, favorite: true);
      expect(container.read(onlineFavoritesProvider).first.videoId, _two.videoId);

      notifier.setFavorite(_one, favorite: true);
      final favorites = container.read(onlineFavoritesProvider);
      expect(favorites, hasLength(2));
      expect(favorites.first.videoId, _one.videoId);
      await notifier.persisted;
    });
  });

  group('onlineTrackFromMediaItem', () {
    test('uses clean Spotify metadata when the item carries it', () {
      final item = MediaItem(
        id: 'youtube:dQw4w9WgXcQ',
        title: 'Song One (Official Audio)',
        artist: 'Artist One - Topic',
        duration: const Duration(minutes: 3),
        artUri: Uri.parse('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'),
        extras: const <String, dynamic>{
          'source': 'youtube',
          'videoId': 'dQw4w9WgXcQ',
          'lyricsTitle': 'Song One',
          'lyricsArtist': 'Artist One',
          'artUrl': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
        },
      );
      final track = onlineTrackFromMediaItem(item);
      expect(track, isNotNull);
      expect(track!.videoId, 'dQw4w9WgXcQ');
      expect(track.title, 'Song One');
      expect(track.uploader, 'Artist One');
      expect(track.duration, const Duration(minutes: 3));
      expect(
        track.thumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
      );
    });

    test('falls back to the media item title, artist and artUri', () {
      final item = MediaItem(
        id: 'youtube:abcdefghijk',
        title: 'Search Hit',
        artist: 'Uploader',
        duration: const Duration(seconds: 90),
        artUri: Uri.parse('https://example.com/art.jpg'),
        extras: const <String, dynamic>{
          'source': 'youtube',
          'videoId': 'abcdefghijk',
        },
      );
      final track = onlineTrackFromMediaItem(item)!;
      expect(track.title, 'Search Hit');
      expect(track.uploader, 'Uploader');
      expect(track.thumbnailUrl, 'https://example.com/art.jpg');
      expect(track.duration, const Duration(seconds: 90));
    });

    test('recognizes downloaded YouTube tracks', () {
      final item = MediaItem(
        id: 'youtube:dQw4w9WgXcQ',
        title: 'Saved Song',
        artist: 'Saved Artist',
        extras: const <String, dynamic>{
          'source': 'download',
          'videoId': 'dQw4w9WgXcQ',
          'downloadPath': '/tmp/song.m4a',
        },
      );
      final track = onlineTrackFromMediaItem(item);
      expect(track, isNotNull);
      expect(track!.videoId, 'dQw4w9WgXcQ');
      expect(track.title, 'Saved Song');
    });

    test('returns null for local library tracks', () {
      final item = MediaItem(
        id: 'content://media/external/audio/media/7',
        title: 'Local Song',
        artist: 'Local Artist',
      );
      expect(onlineTrackFromMediaItem(item), isNull);
    });

    test('ignores local items that merely carry a videoId extra', () {
      final item = MediaItem(
        id: 'file:///music/song.mp3',
        title: 'Local Song',
        extras: const <String, dynamic>{'source': 'local', 'videoId': 'abc'},
      );
      expect(onlineTrackFromMediaItem(item), isNull);
    });
  });
}
