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

  test('MediaStoreAlbumArtSource forwards to the channel', () async {
    final source = MediaStoreAlbumArtSource(_FakeMediaStoreChannel());
    expect(await source.albumArt(1), Uint8List.fromList([10, 20, 30]));
    expect(await source.albumArt(42), isNull);
    expect(await source.videoThumb(2), Uint8List.fromList([40, 50]));
    expect(await source.videoThumb(99), isNull);
  });

  test('MediaStoreAlbumArtSource treats a broken channel as a miss', () async {
    final source = MediaStoreAlbumArtSource(_BrokenMediaStoreChannel());
    expect(await source.albumArt(1), isNull);
    expect(await source.videoThumb(1), isNull);
  });
}
