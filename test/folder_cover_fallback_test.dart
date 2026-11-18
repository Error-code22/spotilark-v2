import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/features/library/data/album_art_cache.dart';
import 'package:spotilark/features/library/data/audio_metadata.dart';
import 'package:spotilark/features/library/data/file_system_scanner.dart';
import 'package:spotilark/features/library/data/library_scanner.dart';

void main() {
  group('folder cover fallback', () {
    late Directory root;
    late Directory cacheDir;
    late AlbumArtCache cache;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('spotilark_folder_cover');
      cacheDir = await Directory.systemTemp.createTemp('spotilark_art_cache');
      cache = AlbumArtCache(cacheDir);

      // The bytes are never parsed: the scanner's metadata reader is
      // injected, so a fake file is enough to exercise the art pass.
      await File(
        p.join(root.path, 'song.mp3'),
      ).writeAsBytes(Uint8List.fromList([0x49, 0x44, 0x33, 0x04]));
    });

    tearDown(() async {
      for (final dir in [root, cacheDir]) {
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      }
    });

    /// Scans [root] with a tag reader that reports no embedded artwork, and
    /// returns whatever the cache holds for the scanned album.
    Future<List<int>> scanAndReadCache() async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
        artCache: cache,
        metadataReader: (_) async => const AudioMetadata(title: 'X'),
      );
      final rows = await scanner.scanAudio();
      expect(rows, hasLength(1));
      final cached = await cache.read(rows.single.albumId!);
      return cached ?? const <int>[];
    }

    Future<int> cacheFileCount() async {
      if (!await cacheDir.exists()) return 0;
      final entries = await cacheDir.list().toList();
      return entries.whereType<File>().length;
    }

    test('writes cover.jpg when the audio file has no embedded art', () async {
      final sidecar = Uint8List.fromList('sidecar-jpeg-bytes'.codeUnits);
      await File(p.join(root.path, 'cover.jpg')).writeAsBytes(sidecar);

      final cached = await scanAndReadCache();

      expect(cached, sidecar);
      expect(await cacheFileCount(), 1);
    });

    test('leaves the cache empty without embedded art or a sidecar', () async {
      final cached = await scanAndReadCache();

      expect(cached, isEmpty);
      expect(await cacheFileCount(), 0);
    });

    test('matches Cover.JPG case-insensitively', () async {
      final sidecar = Uint8List.fromList('upper-case-cover'.codeUnits);
      await File(p.join(root.path, 'Cover.JPG')).writeAsBytes(sidecar);

      final cached = await scanAndReadCache();

      expect(cached, sidecar);
    });

    test('prefers cover.jpg over the other candidate names', () async {
      final cover = Uint8List.fromList('cover'.codeUnits);
      final folder = Uint8List.fromList('folder'.codeUnits);
      await File(p.join(root.path, 'folder.jpg')).writeAsBytes(folder);
      await File(p.join(root.path, 'cover.jpg')).writeAsBytes(cover);

      final cached = await scanAndReadCache();

      expect(cached, cover);
    });

    test('ignores a sidecar larger than 8 MiB', () async {
      final oversized = Uint8List(8 * 1024 * 1024 + 1);
      await File(p.join(root.path, 'cover.jpg')).writeAsBytes(oversized);

      final cached = await scanAndReadCache();

      expect(cached, isEmpty);
      expect(await cacheFileCount(), 0);
    });
  });
}
