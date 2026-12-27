/// Where cover art comes from: MediaStore on Android, the app-data cache on
/// desktop.
///
/// Both sources treat "no cover" as a normal miss — they never throw, because
/// a missing cover must not take a screen down.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/library/data/album_art_cache.dart';
import 'package:spotilark/features/library/data/album_art_source.dart';
import 'package:spotilark/features/library/data/media_store_channel.dart';

/// A minimal fake MediaStoreChannel for testing the forwarder.
class _FakeMediaStoreChannel extends MediaStoreChannel {
  @override
  Future<Uint8List?> getAlbumArt(int albumId) async {
    if (albumId == 1) return Uint8List.fromList([10, 20, 30]);
    return null;
  }

  @override
  Future<Uint8List?> getVideoThumb(int videoId) async {
    if (videoId == 2) return Uint8List.fromList([40, 50]);
    return null;
  }
}

/// A channel that always fails, like a dead platform channel.
class _BrokenMediaStoreChannel extends MediaStoreChannel {
  @override
  Future<Uint8List?> getAlbumArt(int albumId) async =>
      throw StateError('platform channel is gone');

  @override
  Future<Uint8List?> getVideoThumb(int videoId) async =>
      throw StateError('platform channel is gone');
}

void main() {
  test('CachedAlbumArtSource reads what the cache wrote', () async {
    final tmp = Directory.systemTemp.createTempSync('album_art_cache_test');
    addTearDown(() => tmp.delete(recursive: true));

    final cache = AlbumArtCache(tmp);
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    await cache.write(123, bytes, mimeType: 'image/jpeg');

    final source = CachedAlbumArtSource(cache);
    expect(await source.albumArt(123), bytes);
  });

  test('CachedAlbumArtSource returns null for an unknown album', () async {
    final tmp = Directory.systemTemp.createTempSync('album_art_cache_test');
    addTearDown(() => tmp.delete(recursive: true));

    final source = CachedAlbumArtSource(AlbumArtCache(tmp));
    expect(await source.albumArt(999), isNull);
  });

  test('CachedAlbumArtSource has no desktop video thumbnails', () async {
    final tmp = Directory.systemTemp.createTempSync('album_art_cache_test');
    addTearDown(() => tmp.delete(recursive: true));

    final source = CachedAlbumArtSource(AlbumArtCache(tmp));
    expect(await source.videoThumb(5), isNull);
  });

  test('CachedAlbumArtSource extracts a desktop video thumbnail once', () async {
    final tmp = Directory.systemTemp.createTempSync('video_thumb_test');
    addTearDown(() => tmp.delete(recursive: true));
    final artCache = AlbumArtCache(Directory('${tmp.path}/art'));
    final videoCache = AlbumArtCache(Directory('${tmp.path}/video_thumbs'));
    final bytes = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3, 4]);
    var extracted = 0;

    final source = CachedAlbumArtSource(
      artCache,
      videoCache: videoCache,
      videoPath: (id) async => id == 7 ? 'C:/videos/clip.mp4' : null,
      videoThumbExtractor: (path) async {
        extracted++;
        return path == 'C:/videos/clip.mp4' ? bytes : null;
      },
    );

    expect(await source.videoThumb(7), bytes);
    expect(extracted, 1);
    expect(await videoCache.read(7), bytes);

    // A fresh source (next app launch) serves the persisted bytes without
    // touching the shell extractor or the track row again.
    var secondExtract = 0;
    final nextLaunch = CachedAlbumArtSource(
      artCache,
      videoCache: videoCache,
      videoPath: (id) async => throw StateError('cache should answer first'),
      videoThumbExtractor: (path) async {
        secondExtract++;
        return null;
      },
    );
    expect(await nextLaunch.videoThumb(7), bytes);
    expect(secondExtract, 0);
  });

  test('CachedAlbumArtSource treats video extraction misses as null', () async {
    final tmp = Directory.systemTemp.createTempSync('video_thumb_miss_test');
    addTearDown(() => tmp.delete(recursive: true));
    final artCache = AlbumArtCache(Directory('${tmp.path}/art'));
    final videoCache = AlbumArtCache(Directory('${tmp.path}/video_thumbs'));

    final missingRow = CachedAlbumArtSource(
      artCache,
      videoCache: videoCache,
      videoPath: (id) async => null,
      videoThumbExtractor: (path) async => throw StateError('not called'),
    );
    expect(await missingRow.videoThumb(9), isNull);

    final failedExtract = CachedAlbumArtSource(
      artCache,
      videoCache: videoCache,
      videoPath: (id) async => 'C:/videos/broken.mkv',
      videoThumbExtractor: (path) async => throw StateError('no codec'),
    );
    expect(await failedExtract.videoThumb(9), isNull);
    expect(await videoCache.read(9), isNull);
  });

  test('MediaStoreAlbumArtSource forwards to the channel', () async {
    final source = MediaStoreAlbumArtSource(_FakeMediaStoreChannel());
    expect(await source.albumArt(1), Uint8List.fromList([10, 20, 30]));
    expect(await source.albumArt(42), isNull);
    expect(await source.videoThumb(2), Uint8List.fromList([40, 50]));
    expect(await source.videoThumb(99), isNull);
  });

  test('FallbackAlbumArtSource uses the first non-empty source', () async {
    final primaryBytes = Uint8List.fromList([1, 2, 3]);
    final fallbackBytes = Uint8List.fromList([4, 5, 6]);
    final calls = <String>[];
    final source = FallbackAlbumArtSource([
      _StubAlbumArtSource(
        'primary',
        calls: calls,
        album: {1: primaryBytes, 2: Uint8List(0), 3: null},
        video: {
          1: Uint8List.fromList([7, 8]),
        },
      ),
      _StubAlbumArtSource(
        'cache',
        calls: calls,
        album: {1: fallbackBytes, 2: fallbackBytes, 3: fallbackBytes},
        video: {
          1: Uint8List.fromList([9, 9]),
        },
      ),
    ]);

    expect(await source.albumArt(1), primaryBytes);
    expect(calls, ['primary']);

    calls.clear();
    expect(await source.albumArt(2), fallbackBytes);
    expect(calls, ['primary', 'cache']);

    calls.clear();
    expect(await source.albumArt(3), fallbackBytes);
    expect(calls, ['primary', 'cache']);

    calls.clear();
    expect(await source.videoThumb(1), Uint8List.fromList([7, 8]));
    expect(calls, ['primary']);
  });

  test('FallbackAlbumArtSource skips a throwing source', () async {
    final fallbackBytes = Uint8List.fromList([4, 5, 6]);
    final source = FallbackAlbumArtSource([
      _StubAlbumArtSource('broken', throws: true),
      _StubAlbumArtSource(
        'cache',
        album: {1: fallbackBytes},
        video: {
          2: Uint8List.fromList([8]),
        },
      ),
    ]);

    expect(await source.albumArt(1), fallbackBytes);
    expect(await source.videoThumb(2), Uint8List.fromList([8]));
  });

  test(
    'FallbackAlbumArtSource returns null when every source misses',
    () async {
      final calls = <String>[];
      final source = FallbackAlbumArtSource([
        _StubAlbumArtSource('primary', calls: calls, album: {1: null}),
        _StubAlbumArtSource(
          'cache',
          calls: calls,
          album: {1: Uint8List(0)},
          video: {1: null},
        ),
      ]);

      expect(await source.albumArt(1), isNull);
      expect(calls, ['primary', 'cache']);
      calls.clear();

      expect(await source.videoThumb(1), isNull);
      expect(calls, ['primary', 'cache']);
    },
  );

  test('MediaStoreAlbumArtSource treats a broken channel as a miss', () async {
    final source = MediaStoreAlbumArtSource(_BrokenMediaStoreChannel());
    expect(await source.albumArt(1), isNull);
    expect(await source.videoThumb(1), isNull);
  });
}

/// In-memory [AlbumArtSource] that records which source was asked.
class _StubAlbumArtSource implements AlbumArtSource {
  _StubAlbumArtSource(
    this.name, {
    this.album = const {},
    this.video = const {},
    this.calls,
    this.throws = false,
  });

  final String name;
  final Map<int, Uint8List?> album;
  final Map<int, Uint8List?> video;
  final List<String>? calls;
  final bool throws;

  @override
  Future<Uint8List?> albumArt(int albumId) async {
    calls?.add(name);
    if (throws) throw StateError('source failed');
    return album[albumId];
  }

  @override
  Future<Uint8List?> videoThumb(int videoId) async {
    calls?.add(name);
    if (throws) throw StateError('source failed');
    return video[videoId];
  }
}
