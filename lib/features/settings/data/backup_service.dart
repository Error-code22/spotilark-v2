import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../../../core/db/app_database.dart';

/// Versioned, human-readable local backup. Everything stays on the device:
/// the JSON is written through Android's Storage Access Framework.
///
/// What is included:
///  - the full track table (so playlists keep their names/artists if the
///    library has not been rescanned yet),
///  - playlists with their unified local/YouTube entries, order, imported
///    source URL and cached online metadata,
///  - favorites / recents / hidden / listening counters,
///  - app-managed lyrics from the local `lyrics` table,
///  - long-form resume checkpoints (Continue listening),
///  - every app setting except the active sleep timer and the one-time
///    notification prompt marker.
///
/// Track ids are MediaStore ids. A backup is therefore a same-device restore
/// (after an uninstall, or before a risky update), not a cross-device sync.
/// Online entries store no signed URLs — playback re-resolves them.
class BackupService {
  BackupService(this._db);

  final AppDatabase _db;

  static const format = 'spotilark-backup';
  static const version = 1;

  Future<String> exportJson() async {
    final trackRows = await _db.select(_db.tracks).get();
    final playlistRows = await _db.select(_db.playlists).get();
    final entryRows =
        await (_db.select(_db.playlistEntries)..orderBy([
              (pe) => OrderingTerm(expression: pe.playlistId),
              (pe) => OrderingTerm(expression: pe.position),
              (pe) => OrderingTerm(expression: pe.id),
            ]))
            .get();
    final settingRows = await _db.select(_db.appSettings).get();
    final lyricRows = await _db.select(_db.trackLyrics).get();
    final resumeRows = await _db.select(_db.resumePositions).get();

    final entries = <int, List<PlaylistEntryRow>>{};
    for (final row in entryRows) {
      entries.putIfAbsent(row.playlistId, () => []).add(row);
    }

    final payload = <String, Object?>{
      'format': format,
      'version': version,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'tracks': trackRows.map(_trackToJson).toList(growable: false),
      'playlists': [
        for (final playlist in playlistRows)
          {
            'name': playlist.name,
            'createdAtMs': playlist.createdAtMs,
            'coverPath': playlist.coverPath,
            'sourceUrl': playlist.sourceUrl,
            'trackIds': [
              for (final entry
                  in entries[playlist.id] ?? const <PlaylistEntryRow>[])
                if (entry.trackId != null) entry.trackId!,
            ],
            'entries': [
              for (final entry
                  in entries[playlist.id] ?? const <PlaylistEntryRow>[])
                _entryToJson(entry),
            ],
          },
      ],
      'lyrics': [
        for (final lyric in lyricRows)
          {
            'trackId': lyric.trackId,
            'content': lyric.content,
            'source': lyric.source,
            'updatedAtMs': lyric.updatedAtMs,
          },
      ],
      'resumePositions': [
        for (final resume in resumeRows)
          {
            'trackId': resume.trackId,
            'positionMs': resume.positionMs,
            'updatedAtMs': resume.updatedAtMs,
          },
      ],
      'settings': {for (final row in settingRows) row.key: row.value},
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Restores a backup produced by [exportJson]. Existing tracks are merged
  /// (only user-state columns change, never title/path/scan metadata); missing
  /// tracks are inserted so the restored playlists are not empty. A playlist
  /// with the same name is reused rather than duplicated.
  Future<RestoreSummary> restoreJson(String text) async {
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const BackupFormatException('The selected file is not a backup.');
    }
    final root = Map<String, Object?>.fromEntries(
      decoded.entries.map((e) => MapEntry(e.key.toString(), e.value)),
    );
    if (root['format'] != format) {
      throw const BackupFormatException('This is not a Spotilark backup file.');
    }
    final fileVersion = root['version'];
    if (fileVersion is! int || fileVersion > version) {
      throw const BackupFormatException(
        'This backup was made by a newer version of Spotilark.',
      );
    }

    final tracks = _listOfMaps(root['tracks'], 'tracks');
    final playlists = _listOfMaps(root['playlists'], 'playlists');
    final lyrics = _listOfMaps(root['lyrics'], 'lyrics');
    final resumePositions = _listOfMaps(
      root['resumePositions'],
      'resumePositions',
    );
    final settings = root['settings'] is Map
        ? Map<String, Object?>.fromEntries(
            (root['settings'] as Map).entries.map(
              (e) => MapEntry(e.key.toString(), e.value),
            ),
          )
        : const <String, Object?>{};

    var restoredTracks = 0;
    var restoredPlaylists = 0;
    var restoredSettings = 0;

    await _db.transaction(() async {
      final existing = await _db.select(_db.tracks).get();
      final existingIds = existing.map((t) => t.id).toSet();
      final restoreIds = {...existingIds};

      for (final row in tracks) {
        final id = _int(row['id']);
        final title = _string(row['title']);
        if (id == null || title == null || title.isEmpty) continue;
        restoreIds.add(id);
        if (existingIds.contains(id)) {
          await (_db.update(_db.tracks)..where((t) => t.id.equals(id))).write(
            TracksCompanion(
              isFavorite: Value(_bool(row['isFavorite'])),
              favoritedAtMs: Value(_int(row['favoritedAtMs']) ?? 0),
              lastPlayedAtMs: Value(_int(row['lastPlayedAtMs']) ?? 0),
              listenedMs: Value(_int(row['listenedMs']) ?? 0),
              isUserHidden: Value(_bool(row['isUserHidden'])),
              isHiddenSuppressed: Value(_bool(row['isHiddenSuppressed'])),
              playCount: Value(_int(row['playCount']) ?? 0),
            ),
          );
        } else {
          await _db
              .into(_db.tracks)
              .insertOnConflictUpdate(
                TracksCompanion.insert(
                  id: Value(id),
                  title: title,
                  artist: Value(_string(row['artist']) ?? ''),
                  album: Value(_string(row['album']) ?? ''),
                  albumId: Value(_int(row['albumId'])),
                  albumArtist: Value(_string(row['albumArtist'])),
                  durationMs: Value(_int(row['durationMs']) ?? 0),
                  trackNumber: Value(_int(row['trackNumber'])),
                  year: Value(_int(row['year'])),
                  genre: Value(_string(row['genre'])),
                  sizeBytes: Value(_int(row['sizeBytes']) ?? 0),
                  dateAddedSec: Value(_int(row['dateAddedSec']) ?? 0),
                  dateModifiedSec: Value(_int(row['dateModifiedSec']) ?? 0),
                  mimeType: Value(_string(row['mimeType']) ?? 'audio/mpeg'),
                  bitrate: Value(_int(row['bitrate'])),
                  isVideo: Value(_bool(row['isVideo'])),
                  folderPath: Value(_string(row['folderPath']) ?? ''),
                  fileName: Value(_string(row['fileName']) ?? ''),
                  isHidden: Value(_bool(row['isHidden'])),
                  isUserHidden: Value(_bool(row['isUserHidden'])),
                  playCount: Value(_int(row['playCount']) ?? 0),
                  isFavorite: Value(_bool(row['isFavorite'])),
                  favoritedAtMs: Value(_int(row['favoritedAtMs']) ?? 0),
                  lastPlayedAtMs: Value(_int(row['lastPlayedAtMs']) ?? 0),
                  listenedMs: Value(_int(row['listenedMs']) ?? 0),
                  isHiddenSuppressed: Value(_bool(row['isHiddenSuppressed'])),
                ),
              );
        }
        restoredTracks++;
      }

      for (final row in lyrics) {
        final trackId = _int(row['trackId']);
        final content = _string(row['content']);
        if (trackId == null ||
            content == null ||
            content.trim().isEmpty ||
            !restoreIds.contains(trackId)) {
          continue;
        }
        await _db
            .into(_db.trackLyrics)
            .insertOnConflictUpdate(
              TrackLyricsCompanion.insert(
                trackId: Value(trackId),
                content: content,
                source: Value(_string(row['source']) ?? 'restore'),
                updatedAtMs: Value(_int(row['updatedAtMs']) ?? 0),
              ),
            );
      }

      for (final row in resumePositions) {
        final trackId = _int(row['trackId']);
        final positionMs = _int(row['positionMs']);
        if (trackId == null ||
            positionMs == null ||
            positionMs <= 0 ||
            !restoreIds.contains(trackId)) {
          continue;
        }
        await _db
            .into(_db.resumePositions)
            .insertOnConflictUpdate(
              ResumePositionsCompanion.insert(
                trackId: Value(trackId),
                positionMs: positionMs,
                updatedAtMs: Value(_int(row['updatedAtMs']) ?? 0),
              ),
            );
      }

      for (final row in playlists) {
        final name = _string(row['name']);
        if (name == null || name.isEmpty) continue;

        final matches = await (_db.select(
          _db.playlists,
        )..where((p) => p.name.equals(name))).get();
        int playlistId;
        if (matches.isNotEmpty) {
          playlistId = matches.first.id;
        } else {
          playlistId = await _db
              .into(_db.playlists)
              .insert(
                PlaylistsCompanion.insert(
                  name: name,
                  createdAtMs: Value(
                    _int(row['createdAtMs']) ??
                        DateTime.now().millisecondsSinceEpoch,
                  ),
                  coverPath: Value(_existingPath(_string(row['coverPath']))),
                  sourceUrl: Value(_string(row['sourceUrl'])),
                ),
              );
          restoredPlaylists++;
        }

        final drafts = _playlistEntriesFromJson(row);
        if (drafts.isEmpty) continue;
        await _db.addPlaylistEntries(playlistId, drafts);
      }

      for (final entry in settings.entries) {
        if (entry.key == 'sleep.timer' ||
            entry.key == 'settings.notifications.asked') {
          continue;
        }
        var value = entry.value;
        // The wallpaper is an app-private copied file. After an uninstall the
        // path is stale, so restore it only if that copy still exists.
        if (entry.key == 'settings.theme.wallpaper') {
          value = _existingPath(value is String ? value : null);
          if (value == null) continue;
        }
        if (value is! String) continue;
        await _db
            .into(_db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion.insert(key: entry.key, value: value),
            );
        restoredSettings++;
      }
    });

    return RestoreSummary(
      tracks: restoredTracks,
      playlists: restoredPlaylists,
      settings: restoredSettings,
    );
  }

  static Map<String, Object?> _trackToJson(Track track) => {
    'id': track.id,
    'title': track.title,
    'artist': track.artist,
    'album': track.album,
    'albumId': track.albumId,
    'albumArtist': track.albumArtist,
    'durationMs': track.durationMs,
    'trackNumber': track.trackNumber,
    'year': track.year,
    'genre': track.genre,
    'sizeBytes': track.sizeBytes,
    'dateAddedSec': track.dateAddedSec,
    'dateModifiedSec': track.dateModifiedSec,
    'mimeType': track.mimeType,
    'bitrate': track.bitrate,
    'isVideo': track.isVideo,
    'folderPath': track.folderPath,
    'fileName': track.fileName,
    'isHidden': track.isHidden,
    'isUserHidden': track.isUserHidden,
    'playCount': track.playCount,
    'isFavorite': track.isFavorite,
    'favoritedAtMs': track.favoritedAtMs,
    'lastPlayedAtMs': track.lastPlayedAtMs,
    'listenedMs': track.listenedMs,
    'isHiddenSuppressed': track.isHiddenSuppressed,
  };

  static Map<String, Object?> _entryToJson(PlaylistEntryRow entry) => {
    'position': entry.position,
    'sourceKey': entry.sourceKey,
    'trackId': entry.trackId,
    'videoId': entry.videoId,
    'title': entry.title,
    'uploader': entry.uploader,
    'durationMs': entry.durationMs,
    'thumbnailUrl': entry.thumbnailUrl,
  };

  /// Reads the v10 `entries` list, falling back to a pre-v10 backup's plain
  /// `trackIds`. Positions are implicit in list order because restore appends
  /// like the original "Add songs" flow.
  static List<PlaylistEntryDraft> _playlistEntriesFromJson(
    Map<String, Object?> row,
  ) {
    final raw = row['entries'];
    if (raw is List && raw.isNotEmpty) {
      final drafts = <PlaylistEntryDraft>[];
      final seen = <String>{};
      for (final item in raw) {
        if (item is! Map) continue;
        final entry = Map<String, Object?>.fromEntries(
          item.entries.map((e) => MapEntry(e.key.toString(), e.value)),
        );

        final trackId = _int(entry['trackId']);
        if (trackId != null) {
          if (seen.add('local:$trackId')) {
            drafts.add(PlaylistEntryDraft.local(trackId));
          }
          continue;
        }

        final videoId = _string(entry['videoId']);
        if (videoId == null || videoId.isEmpty) continue;
        if (!seen.add('youtube:$videoId')) continue;
        drafts.add(
          PlaylistEntryDraft.online(
            videoId: videoId,
            title: _string(entry['title']) ?? '',
            uploader: _string(entry['uploader']) ?? '',
            durationMs: _int(entry['durationMs']) ?? 0,
            thumbnailUrl: _string(entry['thumbnailUrl']),
          ),
        );
      }
      if (drafts.isNotEmpty) return drafts;
    }

    final legacy = row['trackIds'];
    if (legacy is! List) return const [];
    return [
      for (final value in legacy)
        if (value is num) PlaylistEntryDraft.local(value.toInt()),
    ];
  }

  static List<Map<String, Object?>> _listOfMaps(Object? value, String field) {
    if (value == null) return const [];
    if (value is! List) {
      throw BackupFormatException('Backup field "$field" is malformed.');
    }
    return [
      for (final item in value)
        if (item is Map)
          Map<String, Object?>.fromEntries(
            item.entries.map((e) => MapEntry(e.key.toString(), e.value)),
          ),
    ];
  }

  static int? _int(Object? value) => value is num ? value.toInt() : null;

  static bool _bool(Object? value) => value == true;

  static String? _string(Object? value) => value is String ? value : null;

  static String? _existingPath(String? path) {
    if (path == null || path.isEmpty) return null;
    try {
      return File(path).existsSync() ? path : null;
    } catch (_) {
      return null;
    }
  }
}

class RestoreSummary {
  const RestoreSummary({
    required this.tracks,
    required this.playlists,
    required this.settings,
  });

  final int tracks;
  final int playlists;
  final int settings;
}

class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}
