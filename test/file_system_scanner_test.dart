import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/features/library/data/album_art_cache.dart';
import 'package:spotilark/features/library/data/audio_metadata.dart';
import 'package:spotilark/features/library/data/file_system_scanner.dart';
import 'package:spotilark/features/library/data/library_ids.dart';
import 'package:spotilark/features/library/data/library_scanner.dart';

Future<Directory> _makeTree() async {
  final root = await Directory.systemTemp.createTemp('spotilark_scan_test');

  // Nested folder with an mp3.
  final music = Directory(p.join(root.path, 'Music', 'Queen'));
  await music.create(recursive: true);
  await File(p.join(music.path, '01 - Jazz.mp3')).writeAsBytes(Uint8List(8));

  // Hidden dot-folder (should be skipped entirely).
  await Directory(p.join(root.path, '.hidden')).create(recursive: true);
  await File(
    p.join(root.path, '.hidden', 'secret.mp3'),
  ).writeAsBytes(Uint8List(4));

  // Non-media file (ignored).
  await File(p.join(root.path, 'readme.txt')).writeAsBytes(utf8.encode('hi'));

  // Corrupt/garbage media file (skipped, scan must not fail).
  await File(
    p.join(music.path, 'broken.mp3'),
  ).writeAsBytes(Uint8List.fromList([0, 0, 0, 0]));

  // Same file name in two different folders → different ids.
  final rock = Directory(p.join(root.path, 'Music', 'Rock'));
  await rock.create(recursive: true);
  await File(p.join(rock.path, '01 - Jazz.mp3')).writeAsBytes(Uint8List(6));

  // .nomedia folder → media inside is marked hidden but still scanned.
  final nomedia = Directory(p.join(root.path, 'Nomedia'));
  await nomedia.create(recursive: true);
  await File(p.join(nomedia.path, '.nomedia')).writeAsBytes(Uint8List(0));
  await File(
    p.join(nomedia.path, 'hidden_song.mp3'),
  ).writeAsBytes(Uint8List(5));

  return root;
}

AudioMetadata _fixedMeta(String title, {String? artwork}) =>
    AudioMetadata(
      title: title,
      artist: 'Artist',
      album: 'Album',
      albumArtist: 'Artist',
      year: 2020,
      trackNumber: 1,
      durationMs: 180000,
      bitrate: 128000,
      mimeType: 'audio/mpeg',
      artwork: artwork != null ? Uint8List.fromList(artwork.codeUnits) : null,
      artworkMimeType: 'image/jpeg',
    );

void main() {
  group('FileSystemLibraryScanner', () {
    late Directory root;
    late String mp3Path;
    late String rockPath;

    setUp(() async {
      root = await _makeTree();
      mp3Path = p.join(root.path, 'Music', 'Queen', '01 - Jazz.mp3');
      rockPath = p.join(root.path, 'Music', 'Rock', '01 - Jazz.mp3');
    });

    tearDown(() async {
      try {
        await root.delete(recursive: true);
      } catch (_) {}
    });

    test('scans a nested mp3 with correct fields', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
      );
      final rows = await scanner.scanAudio();
      final row = rows.firstWhere(
        (r) =>
            r.fileName == '01 - Jazz.mp3' && r.folderPath == p.dirname(mp3Path),
      );
      expect(row.id, pathTrackId(mp3Path));
      expect(row.title, 'Jazz');
      expect(row.folderPath, p.dirname(mp3Path));
      expect(row.fileName, '01 - Jazz.mp3');
      expect(row.sizeBytes, 8);
      expect(row.dateAddedSec, row.dateModifiedSec);
      expect(row.dateAddedSec, isNotNull);
    });

    test('skips hidden dot-folders', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
      );
      final rows = await scanner.scanAudio();
      expect(rows.any((r) => r.fileName == 'secret.mp3'), isFalse);
    });

    test('marks .nomedia folder media as hidden but still scans it', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
      );
      final rows = await scanner.scanAudio();
      final hidden = rows.firstWhere((r) => r.fileName == 'hidden_song.mp3');
      expect(hidden.isHidden, isTrue);
    });

    test('ignores non-media files', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
      );
      final rows = await scanner.scanAudio();
      expect(rows.any((r) => r.fileName == 'readme.txt'), isFalse);
    });

    test('ignores a missing root without throwing', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: p.join(root.path, 'DoesNotExist'))],
      );
      final rows = await scanner.scanAudio();
      expect(rows, isEmpty);
    });

    test('skips a corrupt media file without failing the scan', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
      );
      final rows = await scanner.scanAudio();
      // The valid mp3 should still appear even though broken.mp3 is garbage.
      expect(
        rows.any(
          (r) =>
              r.fileName == '01 - Jazz.mp3' &&
              r.folderPath == p.dirname(mp3Path),
        ),
        isTrue,
      );
    });

    test('same file name in different folders gets different ids', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
      );
      final rows = await scanner.scanAudio();
      final queen = rows.firstWhere(
        (r) =>
            r.fileName == '01 - Jazz.mp3' && r.folderPath == p.dirname(mp3Path),
      );
      final rock = rows.firstWhere(
        (r) =>
            r.fileName == '01 - Jazz.mp3' &&
            r.folderPath == p.dirname(rockPath),
      );
      expect(queen.id, isNot(rock.id));
      expect(queen.id, pathTrackId(mp3Path));
      expect(rock.id, pathTrackId(rockPath));
    });

    test('injected metadataReader returns fixed metadata', () async {
      final meta = _fixedMeta('Injected Title');
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
        metadataReader: (_) async => meta,
      );
      final rows = await scanner.scanAudio();
      final row = rows.firstWhere((r) => r.folderPath == p.dirname(mp3Path));
      expect(row.title, 'Injected Title');
      expect(row.artist, 'Artist');
      expect(row.album, 'Album');
      expect(row.durationMs, 180000);
      expect(row.bitrate, 128000);
      expect(row.mimeType, 'audio/mpeg');
      expect(row.year, 2020);
      expect(row.trackNumber, 1);
    });

    test('fallback title is the file name without extension', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
        metadataReader: (_) async => const AudioMetadata(),
      );
      final rows = await scanner.scanAudio();
      final row = rows.firstWhere((r) => r.folderPath == p.dirname(mp3Path));
      expect(row.title, '01 - Jazz');
      expect(row.title, isNotEmpty);
    });

    test('album art is written to the cache once per album', () async {
      final cacheDir = await Directory.systemTemp.createTemp(
        'spotilark_art_test',
      );
      final cache = AlbumArtCache(cacheDir);
      final meta = _fixedMeta('Titled', artwork: 'cover-bytes');
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
        artCache: cache,
        metadataReader: (_) async => meta,
      );
      await scanner.scanAudio();

      // Both Queen and Rock tracks share album "Album" by "Artist" → same albumId.
      final albumId = albumKeyId('Artist', 'Album');
      final cached = await cache.read(albumId);
      expect(cached, isNotNull);
      expect(cached!.length, 11); // 'cover-bytes'.codeUnits length

      await cacheDir.delete(recursive: true);
    });

    test('rows are sorted by absolute path', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
      );
      final rows = await scanner.scanAudio();
      final keys = rows
          .map((r) => '${r.folderPath}${p.separator}${r.fileName}')
          .toList();
      final sorted = List<String>.from(keys)..sort();
      expect(keys, sorted);
    });

    test('permission methods answer true', () async {
      final scanner = FileSystemLibraryScanner(
        roots: [ScanRoot(path: root.path)],
      );
      expect(await scanner.hasAudioPermission(), isTrue);
      expect(await scanner.requestAudioPermission(), isTrue);
      expect(await scanner.hasVideoPermission(), isTrue);
      expect(await scanner.requestVideoPermission(), isTrue);
    });
  });
}
