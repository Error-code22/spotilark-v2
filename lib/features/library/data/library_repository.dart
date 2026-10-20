import 'package:drift/drift.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/db/library_sort.dart';
import 'media_store_channel.dart';

/// Result of a scan attempt, so the UI can react without try/catch.
enum ScanOutcome { success, permissionDenied, empty, error }

/// Orchestrates: permission → MediaStore scan → drift upsert.
///
/// Deliberately not a "service locator" — it is constructed by a Riverpod
/// provider (see `library_providers.dart`) and takes its dependencies by
/// constructor, so tests can inject fakes.
class LibraryRepository {
  LibraryRepository(this._db, this._channel);

  final AppDatabase _db;
  final MediaStoreChannel _channel;

  /// Requests permission if needed, scans, and writes results into the DB.
  /// The [onProgress] callback receives (done, total) as rows are written.
  ///
  /// M4: video joins the SAME pass and the SAME `applyScan` call — one
  /// soft-delete sweep over both kinds keeps `isVideo` rows consistent.
  /// Video permission is separate on Android 13+, so videos are only scanned
  /// when already granted (the Videos tab owns the grant UI); denying it just
  /// means the video rows soft-delete on the next rescan.
  Future<ScanOutcome> rescan({
    void Function(int done, int total)? onProgress,
  }) async {
    // 1. Permission gate.
    var granted = await _channel.hasAudioPermission();
    if (!granted) {
      granted = await _channel.requestAudioPermission();
    }
    if (!granted) return ScanOutcome.permissionDenied;

    // 2. Scan MediaStore (audio, then video when permitted).
    final List<ScannedTrack> rows;
    try {
      rows = await _channel.scanAudio();
    } catch (_) {
      return ScanOutcome.error;
    }

    List<ScannedVideo> videos = const [];
    if (await _channel.hasVideoPermission()) {
      try {
        videos = await _channel.scanVideo();
      } catch (_) {
        // A video failure must not lose the audio library.
        videos = const [];
      }
    }

    // 3. Map to drift companions. Keep this mapping in ONE place so the
    //    schema and the scanner can't drift apart silently.
    final companions = [
      ...rows.map(_toCompanion),
      ...videos.map(_videoToCompanion),
    ];

    // 4. Write. applyScan upserts + soft-deletes missing rows in one pass.
    await _db.applyScan(companions);
    onProgress?.call(companions.length, companions.length);

    return companions.isEmpty ? ScanOutcome.empty : ScanOutcome.success;
  }

  /// Live library stream for the UI to watch.
  Stream<List<Track>> watchTracks() => _db.watchTracks();

  Stream<List<Track>> watchSortedTracks(LibrarySort sort) =>
      _db.watchSortedTracks(sort);

  Future<int> countVisible() => _db.countVisible();

  // ── M4 passthroughs (the screens reach the DB only through this repo) ────

  Stream<List<Track>> watchVideos({required LibrarySort sort}) =>
      _db.watchVideos(sort: sort);

  Stream<List<ArtistGroup>> watchArtists({required LibrarySort sort}) =>
      _db.watchArtists(sort: sort);

  Stream<List<AlbumGroup>> watchAlbums({required LibrarySort sort}) =>
      _db.watchAlbums(sort: sort);

  Stream<List<FolderGroup>> watchFolders({required LibrarySort sort}) =>
      _db.watchFolders(sort: sort);

  Stream<List<Track>> watchGroupTracks(GroupQuery query) =>
      _db.watchGroupTracks(query);

  // ── M8b passthroughs (playlists) ────────────────────────────────────────

  Stream<List<PlaylistWithCount>> watchPlaylists({required LibrarySort sort}) =>
      _db.watchPlaylists(sort: sort);

  Stream<List<Track>> watchPlaylistTracks(int playlistId) =>
      _db.watchPlaylistTracks(playlistId);

  Future<int> createPlaylist(String name) => _db.createPlaylist(name);

  Future<void> renamePlaylist(int id, String name) =>
      _db.renamePlaylist(id, name);

  Future<void> deletePlaylist(int id) => _db.deletePlaylist(id);

  Future<void> addPlaylistTracks(int playlistId, List<int> trackIds) =>
      _db.addPlaylistTracks(playlistId, trackIds);

  Future<void> removePlaylistTrack(int playlistId, int trackId) =>
      _db.removePlaylistTrack(playlistId, trackId);

  // ── M8c passthroughs (user-removed "deleted" tracks) ────────────────────

  /// Multi-select delete = hide from the library, never a MediaStore write.
  Future<void> setTracksHidden(List<int> ids, {bool hidden = true}) =>
      _db.setTracksUserHidden(ids, hidden: hidden);

  /// Live count for Settings' restore row.
  Stream<int> watchHiddenCount() => _db.watchUserHiddenCount();

  Future<void> restoreHiddenTracks() => _db.restoreUserHiddenTracks();

  /// Play counting hook (wired into the audio handler in `main()`).
  Future<void> recordPlay(int trackId) => _db.recordPlay(trackId);

  /// Shows the Android 13+ video permission dialog (Videos tab grant button).
  Future<bool> requestVideoPermission() => _channel.requestVideoPermission();

  Future<bool> hasVideoPermission() => _channel.hasVideoPermission();

  TracksCompanion _toCompanion(ScannedTrack s) {
    return TracksCompanion(
      id: Value(s.id),
      title: Value(_fallbackTitle(s)),
      artist: Value(s.artist ?? ''),
      album: Value(s.album ?? ''),
      albumId: Value(s.albumId),
      albumArtist: Value(null),
      durationMs: Value(s.durationMs ?? 0),
      trackNumber: Value(s.trackNumber),
      year: Value(s.year),
      genre: Value(null),
      sizeBytes: Value(s.sizeBytes ?? 0),
      dateAddedSec: Value(s.dateAddedSec ?? 0),
      dateModifiedSec: Value(s.dateModifiedSec ?? 0),
      mimeType: Value(s.mimeType ?? 'audio/mpeg'),
      bitrate: Value(s.bitrate),
      isVideo: const Value(false),
      folderPath: Value(s.folderPath ?? ''),
      fileName: Value(s.fileName ?? ''),
      isHidden: Value(s.isHidden ?? false),
      isDeleted: const Value(false),
    );
  }

  /// MediaStore sometimes returns an empty TITLE for odd files — fall back to
  /// the filename so the row is never blank.
  String _fallbackTitle(ScannedTrack s) {
    final t = s.title?.trim();
    if (t != null && t.isNotEmpty) return t;
    final f = s.fileName?.trim();
    if (f != null && f.isNotEmpty) return f;
    return 'Unknown track';
  }

  /// Same fallback logic for video rows; artist/album stay empty.
  TracksCompanion _videoToCompanion(ScannedVideo v) {
    final title = v.title?.trim();
    final name = (title != null && title.isNotEmpty)
        ? title
        : (v.fileName?.trim().isNotEmpty ?? false)
        ? v.fileName!.trim()
        : 'Unknown video';

    return TracksCompanion(
      id: Value(v.id),
      title: Value(name),
      artist: const Value(''),
      album: const Value(''),
      albumId: const Value(null),
      albumArtist: const Value(null),
      durationMs: Value(v.durationMs ?? 0),
      trackNumber: const Value(null),
      year: const Value(null),
      genre: const Value(null),
      sizeBytes: Value(v.sizeBytes ?? 0),
      dateAddedSec: Value(v.dateAddedSec ?? 0),
      dateModifiedSec: Value(v.dateModifiedSec ?? 0),
      mimeType: Value(v.mimeType ?? 'video/mp4'),
      bitrate: const Value(null),
      isVideo: const Value(true),
      folderPath: Value(v.folderPath ?? ''),
      fileName: Value(v.fileName ?? ''),
      isHidden: Value(v.isHidden ?? false),
      isDeleted: const Value(false),
    );
  }
}
