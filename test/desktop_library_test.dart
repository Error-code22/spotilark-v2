/// The desktop library: the pieces that turn "a folder on disk" into a
/// playable library row.
///
/// Covered here:
///  - stable path-derived ids (a file keeps its id across rescans),
///  - the scan-root list (default folder, add, remove, reset),
///  - the platform seams (scanner + cover art source per platform),
///  - the honest "no folders" outcome instead of "Scan failed",
///  - the `file://` playback source the desktop player opens.
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/audio/track_source.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/album_art_source.dart';
import 'package:spotilark/features/library/data/file_system_scanner.dart';
import 'package:spotilark/features/library/data/library_ids.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/data/library_repository.dart';
import 'package:spotilark/features/library/data/library_scan_models.dart';
import 'package:spotilark/features/library/data/library_scanner.dart';
import 'package:spotilark/features/library/data/media_store_channel.dart';
import 'package:spotilark/features/library/data/scan_roots.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

/// A scanner that returns whatever the test hands it.
class _FakeScanner implements LibraryScanner {
  _FakeScanner({this.rows = const [], this.permission = true});

  final List<ScannedTrack> rows;
  final bool permission;

  @override
  Future<bool> hasAudioPermission() async => permission;

  @override
  Future<bool> requestAudioPermission() async => permission;

  @override
  Future<List<ScannedTrack>> scanAudio() async => rows;

  @override
  Future<bool> hasVideoPermission() async => false;

  @override
  Future<bool> requestVideoPermission() async => false;

  @override
  Future<List<ScannedVideo>> scanVideo() async => const [];
}

void main() {
  group('path-derived ids', () {
    test('the same path always gives the same id', () {
      const path = r'C:\Users\me\Music\Artist\Song.mp3';
      expect(pathTrackId(path), pathTrackId(path));
    });

    test('two different paths give different ids', () {
      final a = pathTrackId(r'C:\Music\One\Song.mp3');
      final b = pathTrackId(r'C:\Music\Two\Song.mp3');
      expect(a, isNot(b));
    });

    test('ids stay inside the 53-bit safe integer range', () {
      for (final path in [r'C:\Music\a.mp3', '/home/me/Music/a.mp3', '']) {
        final id = pathTrackId(path);
        expect(id, greaterThanOrEqualTo(0));
        expect(id, lessThanOrEqualTo(0x1FFFFFFFFFFFFF));
      }
    });

    test('the same album by the same artist is one album', () {
      expect(albumKeyId('Artist', 'Album'), albumKeyId('Artist', 'Album'));
    });

    test('the same album name by different artists is two albums', () {
      expect(albumKeyId('A', 'Album'), isNot(albumKeyId('B', 'Album')));
    });
  });

  group('scan roots', () {
    test('Android has no scan roots — MediaStore owns the library', () {
      if (Platform.isAndroid) {
        expect(defaultScanRoots(), isEmpty);
      } else {
        expect(defaultScanRoots(), isNotEmpty);
      }
    });

    test('normalizeFolderPath rejects a folder that does not exist', () {
      expect(
        normalizeFolderPath(p.join(Directory.systemTemp.path, 'nope-$now')),
        isNull,
      );
    });

    test('normalizeFolderPath accepts an existing folder', () async {
      final dir = await Directory.systemTemp.createTemp('spotilark_roots');
      addTearDown(() => dir.delete(recursive: true));
      expect(normalizeFolderPath(dir.path), p.normalize(dir.path));
    });

    test('normalizeFolderPath expands ~ and strips quotes', () async {
      final home =
          Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          '';
      expect(home, isNotEmpty, reason: 'a home directory must exist');
      expect(normalizeFolderPath('"~"'), p.normalize(home));
    });

    test('samePath compares Windows paths case-insensitively', () {
      if (!Platform.isWindows) return;
      expect(samePath(r'C:\Music', r'c:\music'), isTrue);
      expect(samePath(r'C:\Music', r'C:\Other'), isFalse);
    });
  });

  group('ScanRootsController', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('adds, removes and restores the defaults', () async {
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final dir = await Directory.systemTemp.createTemp('spotilark_roots_ctl');
      addTearDown(() => dir.delete(recursive: true));

      final controller = container.read(scanRootsProvider.notifier);
      final added = await controller.add(dir.path);
      expect(added, isTrue);
      expect(
        container.read(scanRootsProvider).map((r) => r.path),
        contains(p.normalize(dir.path)),
      );

      // The same folder twice is refused.
      expect(await controller.add(dir.path), isFalse);

      await controller.remove(dir.path);
      expect(
        container.read(scanRootsProvider).map((r) => r.path),
        isNot(contains(p.normalize(dir.path))),
      );

      await controller.resetToDefaults();
      expect(container.read(scanRootsProvider), isNotEmpty);
    });

    test('the chosen folders survive a restart', () async {
      final dir = await Directory.systemTemp.createTemp('spotilark_roots_keep');
      addTearDown(() => dir.delete(recursive: true));

      final first = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(first.dispose);
      await first.read(scanRootsProvider.notifier).add(dir.path);

      // A fresh container over the same database is what a restart looks like.
      final second = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(second.dispose);

      final restored = await _waitForRoots(
        second,
        (roots) => roots.map((r) => r.path).contains(p.normalize(dir.path)),
      );
      expect(restored.map((r) => r.path), contains(p.normalize(dir.path)));
    });
  });

  group('scan outcomes', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('no roots is its own outcome, not an error', () async {
      final repo = LibraryRepository(
        db,
        _FakeScanner(),
        rootsAvailable: () => false,
      );
      expect(await repo.rescan(), ScanOutcome.noRoots);
    });

    test('roots but no music is "empty"', () async {
      final repo = LibraryRepository(
        db,
        _FakeScanner(),
        rootsAvailable: () => true,
      );
      expect(await repo.rescan(), ScanOutcome.empty);
    });

    test('music found is a success', () async {
      final repo = LibraryRepository(
        db,
        _FakeScanner(
          rows: const [
            ScannedTrack(
              id: 7,
              title: 'Song',
              folderPath: r'C:\Music',
              fileName: 'Song.mp3',
            ),
          ],
        ),
        rootsAvailable: () => true,
      );
      expect(await repo.rescan(), ScanOutcome.success);
      expect((await db.watchTracks().first).single.id, 7);
    });

    test(
      'a refused permission is a permission problem, not an error',
      () async {
        final repo = LibraryRepository(
          db,
          _FakeScanner(permission: false),
          rootsAvailable: () => true,
        );
        expect(await repo.rescan(), ScanOutcome.permissionDenied);
      },
    );
  });

  group('platform seams', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('the scanner matches the platform', () {
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      final scanner = container.read(libraryScannerProvider);
      if (Platform.isAndroid) {
        expect(scanner, isA<MediaStoreLibraryScanner>());
      } else {
        expect(scanner, isA<FileSystemLibraryScanner>());
      }
    });

    test('cover art comes from MediaStore on Android, the cache elsewhere', () {
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      final source = container.read(albumArtSourceProvider);
      if (Platform.isAndroid) {
        expect(source, isA<MediaStoreAlbumArtSource>());
      } else {
        expect(source, isA<CachedAlbumArtSource>());
      }
    });

    test('the desktop resolver builds a file:// URI', () {
      const resolver = DesktopFileTrackSourceResolver();
      final uri = resolver.resolve(
        id: 42,
        folderPath: r'C:\Music',
        fileName: 'Song.mp3',
      );
      expect(uri.scheme, 'file');
      expect(uri.toFilePath(), p.join(r'C:\Music', 'Song.mp3'));
    });

    test('the Android resolver keeps the MediaStore content URI', () {
      const resolver = MediaStoreTrackSourceResolver();
      expect(
        resolver
            .resolve(id: 42, folderPath: '/x', fileName: 'y.mp3')
            .toString(),
        'content://media/external/audio/media/42',
      );
    });
  });

  group('playback source', () {
    test('the MediaItem id IS the playback source, and it carries the id', () {
      const resolver = DesktopFileTrackSourceResolver();
      final track = Track(
        id: 123,
        title: 'Song',
        artist: '',
        album: '',
        albumId: null,
        durationMs: 1000,
        trackNumber: null,
        year: null,
        sizeBytes: 0,
        dateAddedSec: 0,
        dateModifiedSec: 0,
        mimeType: 'audio/mpeg',
        bitrate: null,
        isVideo: false,
        folderPath: r'C:\Music',
        fileName: 'Song.mp3',
        isHidden: false,
        isUserHidden: false,
        playCount: 0,
        isFavorite: false,
        favoritedAtMs: 0,
        lastPlayedAtMs: 0,
        listenedMs: 0,
        isHiddenSuppressed: false,
        isDeleted: false,
      );

      final item = mediaItemForTrack(track, resolver: resolver);
      expect(
        item.id,
        resolver
            .resolve(
              id: track.id,
              folderPath: track.folderPath,
              fileName: track.fileName,
            )
            .toString(),
      );
      expect(item.extras?['trackId'], 123);
    });
  });
}

/// Waits until the restored scan roots satisfy [predicate].
///
/// The restore from the database is asynchronous, so the test polls instead
/// of guessing how long the read takes.
Future<List<ScanRoot>> _waitForRoots(
  ProviderContainer container,
  bool Function(List<ScanRoot>) predicate,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    final roots = container.read(scanRootsProvider);
    if (predicate(roots)) return roots;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return container.read(scanRootsProvider);
}

/// A monotonic-ish stamp for unique temp names.
final int now = DateTime.now().microsecondsSinceEpoch;
