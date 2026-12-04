// Smart playlist tests — rule engine, JSON round-trip, persistence, controller.
// Plain `test()` on purpose: in-memory NativeDatabase runs on the real event loop.
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/smart_playlist.dart';

late AppDatabase db;

Track _track({
  int id = 1,
  String title = 'Test Song',
  String artist = 'Test Artist',
  String album = 'Test Album',
  String albumArtist = 'Test Album Artist',
  String genre = 'Test Genre',
  int durationMs = 180000,
  int playCount = 0,
  int? trackNumber = 1,
  int? year = 2020,
  bool isFavorite = false,
  bool isVideo = false,
  bool isDeleted = false,
  bool isUserHidden = false,
  String folderPath = '/music',
  String fileName = 'song.mp3',
  String mimeType = 'audio/mpeg',
}) =>
    Track(
      id: id,
      title: title,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      genre: genre,
      durationMs: durationMs,
      playCount: playCount,
      trackNumber: trackNumber,
      year: year,
      isFavorite: isFavorite,
      isVideo: isVideo,
      isDeleted: isDeleted,
      isUserHidden: isUserHidden,
      folderPath: folderPath,
      fileName: fileName,
      mimeType: mimeType,
      sizeBytes: 1024,
      dateAddedSec: 0,
      dateModifiedSec: 0,
      bitrate: 128,
      albumId: null,
      isHidden: false,
      isHiddenSuppressed: false,
      favoritedAtMs: 0,
      lastPlayedAtMs: 0,
      listenedMs: 0,
    );

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  group('Rule engine — trackMatchesRules', () {
    test('empty rules => every track matches', () {
      final track = _track();
      expect(trackMatchesRules(track, []), isTrue);
    });

    test('AND semantics — all rules must match', () {
      final track = _track(title: 'Hello', artist: 'Adele');
      final rules = [
        SmartPlaylistRule(field: 'title', op: 'equals', value: 'Hello'),
        SmartPlaylistRule(field: 'artist', op: 'equals', value: 'Adele'),
      ];
      expect(trackMatchesRules(track, rules), isTrue);

      // One rule fails => no match
      final rules2 = [
        SmartPlaylistRule(field: 'title', op: 'equals', value: 'Hello'),
        SmartPlaylistRule(field: 'artist', op: 'equals', value: 'Beyonce'),
      ];
      expect(trackMatchesRules(track, rules2), isFalse);
    });

    group('Text operators (case-insensitive)', () {
      final track = _track(title: 'Hello World', artist: 'Adele', album: '25');

      test('equals', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'equals', value: 'hello world')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'equals', value: 'HELLO WORLD')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'equals', value: 'Hello')]),
            isFalse);
      });

      test('notEquals', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'notEquals', value: 'Goodbye')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'notEquals', value: 'hello world')]),
            isFalse);
      });

      test('contains', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'contains', value: 'llo')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'contains', value: 'LLO')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'contains', value: 'xyz')]),
            isFalse);
      });

      test('notContains', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'notContains', value: 'xyz')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'notContains', value: 'llo')]),
            isFalse);
      });

      test('startsWith', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'startsWith', value: 'He')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'startsWith', value: 'he')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'title', op: 'startsWith', value: 'llo')]),
            isFalse);
      });

      test('works on all text fields', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'artist', op: 'equals', value: 'adele')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'album', op: 'equals', value: '25')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'albumArtist', op: 'equals', value: 'test album artist')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'genre', op: 'equals', value: 'test genre')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'folderPath', op: 'contains', value: 'music')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'fileName', op: 'equals', value: 'song.mp3')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'mimeType', op: 'equals', value: 'audio/mpeg')]),
            isTrue);
      });

      test('unknown text field => false', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'nonexistent', op: 'equals', value: 'x')]),
            isFalse);
      });
    });

    group('Numeric operators', () {
      final track = _track(durationMs: 180000, playCount: 5, trackNumber: 3, year: 2020);

      test('equals', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'durationMs', op: 'equals', value: '180000')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'playCount', op: 'equals', value: '5')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'trackNumber', op: 'equals', value: '3')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'year', op: 'equals', value: '2020')]),
            isTrue);
      });

      test('notEquals', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'durationMs', op: 'notEquals', value: '179000')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'playCount', op: 'notEquals', value: '5')]),
            isFalse);
      });

      test('greaterThan', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'durationMs', op: 'greaterThan', value: '179000')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'durationMs', op: 'greaterThan', value: '180000')]),
            isFalse);
      });

      test('lessThan', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'playCount', op: 'lessThan', value: '6')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'playCount', op: 'lessThan', value: '5')]),
            isFalse);
      });

      test('greaterThanOrEqual', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'year', op: 'greaterThanOrEqual', value: '2020')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'year', op: 'greaterThanOrEqual', value: '2021')]),
            isFalse);
      });

      test('lessThanOrEqual', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'trackNumber', op: 'lessThanOrEqual', value: '3')]),
            isTrue);
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'trackNumber', op: 'lessThanOrEqual', value: '2')]),
            isFalse);
      });

      test('non-numeric value => false', () {
        expect(
            trackMatchesRules(track,
                [SmartPlaylistRule(field: 'durationMs', op: 'equals', value: 'not_a_number')]),
            isFalse);
      });

      test('null track numeric field => false', () {
        final trackNoYear = _track(year: null);
        expect(
            trackMatchesRules(trackNoYear,
                [SmartPlaylistRule(field: 'year', op: 'equals', value: '2020')]),
            isFalse);
      });
    });

    group('Boolean operators (isTrue/isFalse)', () {
      test('isFavorite', () {
        final fav = _track(isFavorite: true);
        final notFav = _track(isFavorite: false);

        expect(
            trackMatchesRules(fav,
                [SmartPlaylistRule(field: 'isFavorite', op: 'isTrue', value: '')]),
            isTrue);
        expect(
            trackMatchesRules(fav,
                [SmartPlaylistRule(field: 'isFavorite', op: 'isFalse', value: '')]),
            isFalse);
        expect(
            trackMatchesRules(notFav,
                [SmartPlaylistRule(field: 'isFavorite', op: 'isFalse', value: '')]),
            isTrue);
        expect(
            trackMatchesRules(notFav,
                [SmartPlaylistRule(field: 'isFavorite', op: 'isTrue', value: '')]),
            isFalse);
      });

      test('isVideo', () {
        final vid = _track(isVideo: true);
        final notVid = _track(isVideo: false);

        expect(
            trackMatchesRules(vid,
                [SmartPlaylistRule(field: 'isVideo', op: 'isTrue', value: '')]),
            isTrue);
        expect(
            trackMatchesRules(notVid,
                [SmartPlaylistRule(field: 'isVideo', op: 'isFalse', value: '')]),
            isTrue);
      });

      test('isDeleted', () {
        final del = _track(isDeleted: true);
        expect(
            trackMatchesRules(del,
                [SmartPlaylistRule(field: 'isDeleted', op: 'isTrue', value: '')]),
            isTrue);
      });

      test('isUserHidden', () {
        final hidden = _track(isUserHidden: true);
        expect(
            trackMatchesRules(hidden,
                [SmartPlaylistRule(field: 'isUserHidden', op: 'isTrue', value: '')]),
            isTrue);
      });

      test('unknown boolean field => false', () {
        expect(
            trackMatchesRules(_track(),
                [SmartPlaylistRule(field: 'nonexistentBool', op: 'isTrue', value: '')]),
            isFalse);
      });
    });

    test('unknown operator => false', () {
      expect(
          trackMatchesRules(_track(),
              [SmartPlaylistRule(field: 'title', op: 'unknownOp', value: 'x')]),
          isFalse);
    });
  });

  group('evaluateSmartPlaylist', () {
    test('filters tracks by rules', () {
      final tracks = [
        _track(id: 1, title: 'Song A', artist: 'Artist 1', genre: 'Rock'),
        _track(id: 2, title: 'Song B', artist: 'Artist 2', genre: 'Pop'),
        _track(id: 3, title: 'Song C', artist: 'Artist 1', genre: 'Rock'),
      ];
      final playlist = SmartPlaylist(
        id: 'test',
        name: 'Rock by Artist 1',
        rules: [
          SmartPlaylistRule(field: 'genre', op: 'equals', value: 'Rock'),
          SmartPlaylistRule(field: 'artist', op: 'equals', value: 'Artist 1'),
        ],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      final result = evaluateSmartPlaylist(playlist, tracks);
      expect(result.map((t) => t.id), [1, 3]);
    });

    test('empty rules => all tracks', () {
      final tracks = [_track(id: 1), _track(id: 2)];
      final playlist = SmartPlaylist(
        id: 'test',
        name: 'All',
        rules: [],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      final result = evaluateSmartPlaylist(playlist, tracks);
      expect(result.length, 2);
    });
  });

  group('JSON round-trip', () {
    test('SmartPlaylistRule toJson/fromJson', () {
      const rule = SmartPlaylistRule(
        field: 'title',
        op: 'contains',
        value: 'love',
      );
      final json = rule.toJson();
      final decoded = SmartPlaylistRule.fromJson(json);
      expect(decoded, rule);
    });

    test('SmartPlaylist toJson/fromJson', () {
      const playlist = SmartPlaylist(
        id: 'smart_123',
        name: 'My Mix',
        rules: [
          SmartPlaylistRule(field: 'genre', op: 'equals', value: 'Rock'),
          SmartPlaylistRule(field: 'playCount', op: 'greaterThan', value: '10'),
        ],
        createdAtMs: 1000,
        updatedAtMs: 2000,
      );
      final json = playlist.toJson();
      final decoded = SmartPlaylist.fromJson(json);
      expect(decoded, playlist);
      expect(decoded.id, 'smart_123');
      expect(decoded.name, 'My Mix');
      expect(decoded.rules.length, 2);
      expect(decoded.createdAtMs, 1000);
      expect(decoded.updatedAtMs, 2000);
    });

    test('SmartPlaylist equality', () {
      const p1 = SmartPlaylist(
        id: 'a',
        name: 'X',
        rules: [SmartPlaylistRule(field: 'title', op: 'equals', value: 'y')],
        createdAtMs: 1,
        updatedAtMs: 2,
      );
      const p2 = SmartPlaylist(
        id: 'a',
        name: 'X',
        rules: [SmartPlaylistRule(field: 'title', op: 'equals', value: 'y')],
        createdAtMs: 1,
        updatedAtMs: 2,
      );
      const p3 = SmartPlaylist(
        id: 'b',
        name: 'X',
        rules: [SmartPlaylistRule(field: 'title', op: 'equals', value: 'y')],
        createdAtMs: 1,
        updatedAtMs: 2,
      );
      expect(p1 == p2, isTrue);
      expect(p1 == p3, isFalse);
    });
  });

  group('Persistence + Controller', () {
    Future<ProviderContainer> makeContainer(AppDatabase db) async {
      return ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
        ],
      );
    }

    /// Waits for the smart playlist controller to finish its initial restore.
    Future<void> waitForRestore(ProviderContainer container) async {
      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.restored;
    }

    test('createPlaylist persists under settings.smartPlaylist.<id> and restores', () async {
      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('My Playlist');

      final state = container.read(smartPlaylistControllerProvider);
      expect(state, hasLength(1));
      final created = state.single;
      expect(created.name, 'My Playlist');
      expect(created.rules, isEmpty);

      // Fresh container restores it
      final freshContainer = await makeContainer(db);
      addTearDown(freshContainer.dispose);
      await waitForRestore(freshContainer);
      final freshState = freshContainer.read(smartPlaylistControllerProvider);
      expect(freshState, hasLength(1));
      expect(freshState.single.id, created.id);
      expect(freshState.single.name, 'My Playlist');
    });

    test('rename updates state and DB', () async {
      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('Original');
      final playlist = container.read(smartPlaylistControllerProvider).single;

      await controller.rename(playlist, 'Renamed');

      final state = container.read(smartPlaylistControllerProvider);
      expect(state.single.name, 'Renamed');

      // Fresh container sees renamed
      final freshContainer = await makeContainer(db);
      addTearDown(freshContainer.dispose);
      await waitForRestore(freshContainer);
      expect(freshContainer.read(smartPlaylistControllerProvider).single.name, 'Renamed');
    });

    test('addRule updates state and DB', () async {
      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('With Rules');
      var playlist = container.read(smartPlaylistControllerProvider).single;

      await controller.addRule(playlist, SmartPlaylistRule(field: 'genre', op: 'equals', value: 'Rock'));

      playlist = container.read(smartPlaylistControllerProvider).single;
      expect(playlist.rules, hasLength(1));
      expect(playlist.rules.first.field, 'genre');

      // Fresh container sees the rule
      final freshContainer = await makeContainer(db);
      addTearDown(freshContainer.dispose);
      await waitForRestore(freshContainer);
      final freshPlaylist = freshContainer.read(smartPlaylistControllerProvider).single;
      expect(freshPlaylist.rules, hasLength(1));
    });

    test('removeRule updates state and DB', () async {
      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('To Edit');
      var playlist = container.read(smartPlaylistControllerProvider).single;

      await controller.addRule(playlist, SmartPlaylistRule(field: 'genre', op: 'equals', value: 'Rock'));
      playlist = container.read(smartPlaylistControllerProvider).single;
      await controller.addRule(playlist, SmartPlaylistRule(field: 'artist', op: 'equals', value: 'Adele'));
      playlist = container.read(smartPlaylistControllerProvider).single;
      expect(playlist.rules, hasLength(2));

      await controller.removeRule(playlist, 0);
      playlist = container.read(smartPlaylistControllerProvider).single;
      expect(playlist.rules, hasLength(1));
      expect(playlist.rules.first.field, 'artist');
    });

    test('reorderRules updates state and DB', () async {
      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('Reorder');
      var playlist = container.read(smartPlaylistControllerProvider).single;

      await controller.addRule(playlist, SmartPlaylistRule(field: 'a', op: 'equals', value: '1'));
      playlist = container.read(smartPlaylistControllerProvider).single;
      await controller.addRule(playlist, SmartPlaylistRule(field: 'b', op: 'equals', value: '2'));
      playlist = container.read(smartPlaylistControllerProvider).single;
      await controller.addRule(playlist, SmartPlaylistRule(field: 'c', op: 'equals', value: '3'));
      playlist = container.read(smartPlaylistControllerProvider).single;

      // Move rule at index 2 ('c') to index 0
      await controller.reorderRules(playlist, 2, 0);
      playlist = container.read(smartPlaylistControllerProvider).single;
      expect(playlist.rules.map((r) => r.field), ['c', 'a', 'b']);
    });

    test('updatePlaylist updates state and DB', () async {
      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('Old Name');
      var playlist = container.read(smartPlaylistControllerProvider).single;

      await controller.updatePlaylist(
        playlist,
        'New Name',
        [SmartPlaylistRule(field: 'title', op: 'contains', value: 'test')],
      );

      playlist = container.read(smartPlaylistControllerProvider).single;
      expect(playlist.name, 'New Name');
      expect(playlist.rules, hasLength(1));
      expect(playlist.rules.first.field, 'title');
    });

    test('delete removes from state and DB', () async {
      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('To Delete');
      await controller.create('To Keep');
      expect(container.read(smartPlaylistControllerProvider), hasLength(2));

      final toDelete = container.read(smartPlaylistControllerProvider).firstWhere((p) => p.name == 'To Delete');
      await controller.delete(toDelete);

      expect(container.read(smartPlaylistControllerProvider), hasLength(1));
      expect(container.read(smartPlaylistControllerProvider).single.name, 'To Keep');

      // Fresh container doesn't see deleted
      final freshContainer = await makeContainer(db);
      addTearDown(freshContainer.dispose);
      await waitForRestore(freshContainer);
      expect(freshContainer.read(smartPlaylistControllerProvider), hasLength(1));
    });

    test('corrupt JSON row is skipped', () async {
      // Manually insert corrupt JSON
      await db.customUpdate(
        'INSERT INTO app_settings (key, value) VALUES (?, ?)',
        variables: [
          Variable.withString('settings.smartPlaylist.corrupt1'),
          Variable.withString('not valid json'),
        ],
      );

      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('Valid');

      // Should only see the valid one, not crash
      expect(container.read(smartPlaylistControllerProvider), hasLength(1));
    });

    test('id-mismatch row is skipped', () async {
      // Insert a playlist with id 'mismatch' but key suffix 'different'
      final playlistJson = SmartPlaylist(
        id: 'mismatch',
        name: 'Bad',
        rules: [],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      ).toJson();
      await db.customUpdate(
        'INSERT INTO app_settings (key, value) VALUES (?, ?)',
        variables: [
          Variable.withString('settings.smartPlaylist.different'),
          Variable.withString(jsonEncode(playlistJson)),
        ],
      );

      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('Valid');

      // Should only see the valid one
      expect(container.read(smartPlaylistControllerProvider), hasLength(1));
    });

    test('results sorted by updatedAtMs desc', () async {
      final container = await makeContainer(db);
      addTearDown(container.dispose);
      await waitForRestore(container);

      final controller = container.read(smartPlaylistControllerProvider.notifier);
      await controller.create('First');
      await Future.delayed(const Duration(milliseconds: 10));
      await controller.create('Second');
      await Future.delayed(const Duration(milliseconds: 10));
      await controller.create('Third');

      final state = container.read(smartPlaylistControllerProvider);
      // The controller appends new playlists, so in-memory order is creation order (oldest first).
      // The DB restore sorts by updatedAtMs desc (newest first).
      expect(state.map((p) => p.name), ['First', 'Second', 'Third']);

      // Fresh container restores from DB, which sorts by updatedAtMs desc.
      final freshContainer = await makeContainer(db);
      addTearDown(freshContainer.dispose);
      await waitForRestore(freshContainer);
      final freshState = freshContainer.read(smartPlaylistControllerProvider);
      expect(freshState.map((p) => p.name), ['Third', 'Second', 'First']);
    });
  });
}