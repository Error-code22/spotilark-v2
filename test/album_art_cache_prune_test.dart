/// Size budget and LRU eviction for the desktop cover art cache.
///
/// The cache must stay bounded without ever failing a scan, so pruning is
/// tested through the real files on disk rather than a fake.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/library/data/album_art_cache.dart';

/// Deterministic cover bytes, distinct per [seed].
Uint8List _payload(int length, int seed) {
  return Uint8List.fromList(
    List<int>.generate(length, (index) => (seed + index) % 256),
  );
}

File _cover(Directory dir, int albumId) {
  return File('${dir.path}${Platform.pathSeparator}$albumId.jpg');
}

int _folderBytes(Directory dir) {
  var total = 0;
  for (final entity in dir.listSync()) {
    if (entity is File) total += entity.lengthSync();
  }
  return total;
}

/// Writes an album cover and forces its mtime, so eviction order is fixed.
Future<void> _writeAt(
  AlbumArtCache cache,
  Directory dir,
  int albumId,
  int size,
  DateTime modified,
) async {
  await cache.write(albumId, _payload(size, albumId), mimeType: 'image/jpeg');
  final file = _cover(dir, albumId);
  expect(file.existsSync(), isTrue);
  file.setLastModifiedSync(modified);
}

void main() {
  group('AlbumArtCache.prune', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('album_art_prune_test');
    });

    tearDown(() {
      if (tmp.existsSync()) {
        tmp.deleteSync(recursive: true);
      }
    });

    test('evicts the oldest covers until the folder fits the budget', () async {
      final cache = AlbumArtCache(tmp, maxBytes: 1000);
      final base = DateTime(2026, 1, 1, 12);
      for (var albumId = 1; albumId <= 5; albumId++) {
        await _writeAt(
          cache,
          tmp,
          albumId,
          300,
          base.add(Duration(minutes: albumId)),
        );
      }
      expect(_folderBytes(tmp), 1500);

      await cache.prune();

      expect(_folderBytes(tmp), lessThanOrEqualTo(1000));
      expect(_cover(tmp, 1).existsSync(), isFalse);
      expect(_cover(tmp, 2).existsSync(), isFalse);
      expect(_cover(tmp, 3).existsSync(), isTrue);
      expect(_cover(tmp, 4).existsSync(), isTrue);
      expect(_cover(tmp, 5).existsSync(), isTrue);
      expect(await cache.read(1), isNull);
      expect(await cache.read(3), _payload(300, 3));
      expect(await cache.read(5), _payload(300, 5));
    });

    test('leaves the folder alone while it is under the budget', () async {
      final cache = AlbumArtCache(tmp, maxBytes: 1000);
      final base = DateTime(2026, 1, 1, 12);
      await _writeAt(cache, tmp, 1, 300, base);
      await _writeAt(cache, tmp, 2, 300, base.add(const Duration(minutes: 1)));

      await cache.prune();

      expect(_folderBytes(tmp), 600);
      expect(await cache.read(1), _payload(300, 1));
      expect(await cache.read(2), _payload(300, 2));
    });

    test('writes still succeed while the folder is over budget', () async {
      final cache = AlbumArtCache(tmp, maxBytes: 1000);
      for (var albumId = 1; albumId <= 4; albumId++) {
        await cache.write(albumId, _payload(300, albumId));
      }

      // No prune ran yet — writes are never refused because of the budget.
      expect(_folderBytes(tmp), 1200);
      expect(await cache.read(4), _payload(300, 4));
    });

    test('prunes once enough bytes have been written', () async {
      const megabyte = 1024 * 1024;
      final cache = AlbumArtCache(tmp, maxBytes: 2 * megabyte);

      for (var albumId = 1; albumId <= 9; albumId++) {
        await cache.write(albumId, _payload(megabyte, albumId));
      }

      // The ninth write crosses the 8 MiB threshold and prunes in place.
      expect(_folderBytes(tmp), lessThanOrEqualTo(2 * megabyte));
      expect(_cover(tmp, 1).existsSync(), isFalse);
      expect(await cache.read(1), isNull);
      expect(await cache.read(9), _payload(megabyte, 9));
    });
  });
}
