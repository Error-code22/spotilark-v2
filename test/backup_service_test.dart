import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/features/settings/data/backup_service.dart';

/// Local backup: export -> restore into a fresh database keeps playlists,
/// user state and settings, while a merge restore never overwrites scan
/// metadata. Same-device only (track ids are MediaStore ids).
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  TracksCompanion track(
    int id,
    String title, {
    Duration duration = const Duration(seconds: 30),
  }) => TracksCompanion.insert(
    id: Value(id),
    title: title,
    artist: const Value('Artist'),
    album: const Value('Album'),
    durationMs: Value(duration.inMilliseconds),
    folderPath: const Value('/music'),
    fileName: Value('$title.mp3'),
  );

  test(
    'round-trip restores tracks, playlists, favorites, lyrics, resume and settings',
    () async {
      await db.applyScan([
        track(1, 'Alpha'),
        track(2, 'Bravo'),
        track(3, 'C'),
        track(4, 'Long', duration: const Duration(minutes: 90)),
      ]);
      await db.setTrackFavorite(1, favorite: true);
      await db.recordListened(1, 5500);
      await db.setTracksUserHidden([2], hidden: true);
      await db.saveResumePosition(4, const Duration(hours: 1).inMilliseconds);
      await db
          .into(db.trackLyrics)
          .insert(
            TrackLyricsCompanion.insert(
              trackId: const Value(1),
              content: '[00:01.00]backed-up line',
              source: const Value('user'),
            ),
          );

      final roadTrip = await db.createPlaylistWithEntries(
        name: 'Road trip',
        sourceUrl: 'https://www.youtube.com/playlist?list=PL123456789',
        entries: [
          PlaylistEntryDraft.local(3),
          PlaylistEntryDraft.online(
            videoId: 'dQw4w9WgXcQ',
            title: 'Online song',
            uploader: 'Rick Astley',
            durationMs: 213000,
            thumbnailUrl: 'https://img.test/thumb.jpg',
          ),
          PlaylistEntryDraft.local(1),
        ],
      );
      expect(roadTrip, greaterThan(0));
      await AppSettingsStore(db).set('settings.theme.mode', 'dark');
      await AppSettingsStore(db).set('sleep.timer', '600000');
      await AppSettingsStore(db).set('settings.notifications.asked', '1');

      final json = await BackupService(db).exportJson();
      final root = jsonDecode(json) as Map<String, dynamic>;
      expect(root['format'], BackupService.format);
      expect(root['version'], BackupService.version);

      final fresh = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(fresh.close);
      final summary = await BackupService(fresh).restoreJson(json);

      expect(summary.tracks, 4);
      expect(summary.playlists, 1);
      expect(
        summary.settings,
        1,
        reason: 'sleep timer + prompt marker are local',
      );

      final alpha = await (fresh.select(
        fresh.tracks,
      )..where((t) => t.id.equals(1))).getSingle();
      expect(alpha.isFavorite, isTrue);
      expect(alpha.listenedMs, 5500);
      expect(alpha.title, 'Alpha');

      final bravo = await (fresh.select(
        fresh.tracks,
      )..where((t) => t.id.equals(2))).getSingle();
      expect(bravo.isUserHidden, isTrue);

      final playlists = await fresh.select(fresh.playlists).get();
      expect(playlists.single.name, 'Road trip');
      expect(
        playlists.single.sourceUrl,
        'https://www.youtube.com/playlist?list=PL123456789',
      );
      final members =
          await (fresh.select(fresh.playlistEntries)..orderBy([
                (pe) => OrderingTerm(expression: pe.position),
              ]))
              .get();
      expect(members.map((m) => m.sourceKey), [
        'local:3',
        'youtube:dQw4w9WgXcQ',
        'local:1',
      ]);
      final online = members[1];
      expect(online.title, 'Online song');
      expect(online.uploader, 'Rick Astley');
      expect(online.durationMs, 213000);
      expect(online.thumbnailUrl, 'https://img.test/thumb.jpg');

      final restoredLyric = await (fresh.select(
        fresh.trackLyrics,
      )..where((l) => l.trackId.equals(1))).getSingle();
      expect(restoredLyric.content, '[00:01.00]backed-up line');
      expect(restoredLyric.source, 'user');

      expect(
        await fresh.readResumePosition(4),
        const Duration(hours: 1),
        reason: 'Continue listening checkpoints ride along with the backup',
      );

      final settings = AppSettingsStore(fresh);
      expect(await settings.get('settings.theme.mode'), 'dark');
      expect(await settings.get('sleep.timer'), isNull);
      expect(await settings.get('settings.notifications.asked'), isNull);
    },
  );

  test(
    'merge restore keeps local scan metadata and reuses playlists',
    () async {
      await db.applyScan([track(1, 'Backup title')]);
      final playlist = await db.createPlaylist('Mix');
      await db.addPlaylistTracks(playlist, [1]);
      await db.setTrackFavorite(1, favorite: true);
      final json = await BackupService(db).exportJson();

      final fresh = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(fresh.close);
      await fresh.applyScan([track(1, 'Current device title')]);
      await fresh.createPlaylist('Mix'); // same name: must not duplicate

      await BackupService(fresh).restoreJson(json);

      final row = await (fresh.select(
        fresh.tracks,
      )..where((t) => t.id.equals(1))).getSingle();
      expect(row.title, 'Current device title');
      expect(row.isFavorite, isTrue);
      expect((await fresh.select(fresh.playlists).get()).length, 1);
    },
  );

  test('restores a pre-v10 trackIds-only backup as local entries', () async {
    await db.applyScan([track(1, 'Alpha'), track(2, 'Bravo')]);

    final json = jsonEncode({
      'format': BackupService.format,
      'version': 1,
      'playlists': [
        {
          'name': 'Legacy',
          'createdAtMs': 0,
          'trackIds': [2, 1],
        },
      ],
    });

    final summary = await BackupService(db).restoreJson(json);
    expect(summary.playlists, 1);

    final entries =
        await (db.select(db.playlistEntries)..orderBy([
              (pe) => OrderingTerm(expression: pe.position),
            ]))
            .get();
    expect(entries.map((e) => e.sourceKey), ['local:2', 'local:1']);
    expect(entries.map((e) => e.trackId), [2, 1]);
  });

  test('rejects foreign files and future versions', () async {
    final service = BackupService(db);
    await expectLater(
      service.restoreJson('{"format":"something-else"}'),
      throwsA(isA<BackupFormatException>()),
    );

    final json = await service.exportJson();
    final root = jsonDecode(json) as Map<String, dynamic>;
    root['version'] = BackupService.version + 1;
    await expectLater(
      service.restoreJson(jsonEncode(root)),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.message,
          'message',
          contains('newer version'),
        ),
      ),
    );
  });
}
