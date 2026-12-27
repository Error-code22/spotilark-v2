import 'package:drift/drift.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/db/library_sort.dart';
import 'library_scanner.dart';
import 'media_store_channel.dart';

/// Result of a scan attempt, so the UI can react without try/catch.
enum ScanOutcome {
  success,

  /// The user refused the runtime permission (Android).
  permissionDenied,

  /// The scan ran but found nothing.
  empty,

  /// No folder is configured to scan (desktop with an empty root list).
  noRoots,

  /// Something went wrong while reading the library.
  error,
}

/// Orchestrates: permission → scanner → drift upsert.
///
/// Deliberately not a "service locator" — it is constructed by a Riverpod
/// provider (see `library_providers.dart`) and takes its dependencies by
/// constructor, so tests can inject fakes. The scanner is the only thing
/// that knows about the platform: MediaStore on Android, the filesystem on
/// desktop.
class LibraryRepository {
  LibraryRepository(
    this._db,
    this._scanner, {
    MediaStoreChannel? mediaStore,
    bool Function()? rootsAvailable,
  }) : _mediaStore = mediaStore,
       _rootsAvailable = rootsAvailable;

  final AppDatabase _db;
  final LibraryScanner _scanner;

  /// Android-only: MediaStore is the only place where tag edits are written
  /// back. Null on desktop, where the repository refuses tag edits with a
  /// clear error instead of pretending they worked.
  final MediaStoreChannel? _mediaStore;

  /// Whether the scanner has at least one folder to walk (desktop only).
  final bool Function()? _rootsAvailable;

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
    int minAudioDurationMs = 0,
  }) async {
    // 1. Permission gate.
    var granted = await _scanner.hasAudioPermission();
    if (!granted) {
      granted = await _scanner.requestAudioPermission();
    }
    if (!granted) return ScanOutcome.permissionDenied;

    // 2. Scan (audio, then video when permitted).
    final List<ScannedTrack> rows;
    try {
      rows = await _scanner.scanAudio();
    } catch (_) {
      return ScanOutcome.error;
    }

    List<ScannedVideo> videos = const [];
    if (await _scanner.hasVideoPermission()) {
      try {
        videos = await _scanner.scanVideo();
      } catch (_) {
        // A video failure must not lose the audio library.
        videos = const [];
      }
    }

    // 3. Map to drift companions. Keep this mapping in ONE place so the
    //    schema and the scanner can't drift apart silently.
    // Scan filter: short audio clips are left out of this write, so
    // applyScan soft-deletes them. Changing the filter back and rescanning
    // restores them (the files never left the device). Unknown durations are
    // kept — MediaStore occasionally omits them, and losing a real song is
    // worse than showing a short one.
    final keptAudio = minAudioDurationMs <= 0
        ? rows
        : rows
              .where(
                (r) =>
                    r.durationMs == null ||
                    r.durationMs == 0 ||
                    r.durationMs! >= minAudioDurationMs,
              )
              .toList(growable: false);

    final companions = [
      ...keptAudio.map(_toCompanion),
      ...videos.map(_videoToCompanion),
    ];

    // 4. Write. applyScan upserts + soft-deletes missing rows in one pass.
    await _db.applyScan(companions);
    onProgress?.call(companions.length, companions.length);

    if (companions.isEmpty && _hasNoRoots) return ScanOutcome.noRoots;
    return companions.isEmpty ? ScanOutcome.empty : ScanOutcome.success;
  }

  /// True when the platform scanner has nowhere to look.
  ///
  /// The desktop scanner knows its roots; MediaStore always has the whole
  /// device, so only a filesystem scan can come up empty-handed. The
  /// provider supplies the answer so the repository never has to know the
  /// platform.
  bool get _hasNoRoots => _rootsAvailable?.call() == false;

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

  /// Fetches all albums that have an albumId (for cover art backfill).
  Future<List<AlbumInfo>> fetchAlbumsWithArtId() => _db.fetchAlbumsWithArtId();

  Stream<List<FolderGroup>> watchFolders({required LibrarySort sort}) =>
      _db.watchFolders(sort: sort);

  Stream<List<VideoFolderGroup>> watchVideoFolders({
    required LibrarySort sort,
  }) => _db.watchVideoFolders(sort: sort);

  Stream<List<Track>> watchVideoFolderTracks(String path) =>
      _db.watchVideoFolderTracks(path);

  Stream<List<Track>> watchGroupTracks(GroupQuery query) =>
      _db.watchGroupTracks(query);

  // ── M8b passthroughs (playlists) ────────────────────────────────────────

  Stream<List<PlaylistWithCount>> watchPlaylists({required LibrarySort sort}) =>
      _db.watchPlaylists(sort: sort);

  Stream<List<PlaylistEntry>> watchPlaylistEntries(int playlistId) =>
      _db.watchPlaylistEntries(playlistId);

  Stream<List<Track>> watchPlaylistTracks(int playlistId) =>
      _db.watchPlaylistTracks(playlistId);

  Future<int> createPlaylist(String name, {String? sourceUrl}) =>
      _db.createPlaylist(name, sourceUrl: sourceUrl);

  Future<int> createPlaylistWithEntries({
    required String name,
    String? sourceUrl,
    required List<PlaylistEntryDraft> entries,
  }) => _db.createPlaylistWithEntries(
    name: name,
    sourceUrl: sourceUrl,
    entries: entries,
  );

  Future<void> renamePlaylist(int id, String name) =>
      _db.renamePlaylist(id, name);

  Future<void> deletePlaylist(int id) => _db.deletePlaylist(id);

  Future<int> addPlaylistEntries(
    int playlistId,
    List<PlaylistEntryDraft> entries,
  ) => _db.addPlaylistEntries(playlistId, entries);

  Future<int> addPlaylistTracks(int playlistId, List<int> trackIds) =>
      _db.addPlaylistTracks(playlistId, trackIds);

  Future<void> removePlaylistEntry(int playlistId, int entryId) =>
      _db.removePlaylistEntry(playlistId, entryId);

  Future<void> removePlaylistTrack(int playlistId, int trackId) =>
      _db.removePlaylistTrack(playlistId, trackId);

  /// Manual arrange: persist the drag order in one transaction.
  Future<void> reorderPlaylistEntries(
    int playlistId,
    List<int> orderedEntryIds,
  ) => _db.reorderPlaylistEntries(playlistId, orderedEntryIds);

  Future<void> reorderPlaylistTracks(int playlistId, List<int> orderedIds) =>
      _db.reorderPlaylistTracks(playlistId, orderedIds);

  Future<void> setPlaylistCover(int id, String? path) =>
      _db.setPlaylistCover(id, path);

  // ── v7 smart lists: favorites / recents / hidden files ──────────────────

  Stream<Track?> watchTrack(int id) => _db.watchTrack(id);

  /// One-shot lookup for resolving a video's folder/file path (thumbnails).
  Future<Track?> fetchTrack(int id) => _db.fetchTrack(id);

  Stream<List<Track>> watchFavoriteTracks() => _db.watchFavoriteTracks();

  Stream<List<Track>> watchRecentlyPlayed({int limit = 100}) =>
      _db.watchRecentlyPlayed(limit: limit);

  /// Long-form resume smart list (narrations + podcasts with a checkpoint).
  Stream<List<ContinueListeningEntry>> watchContinueListening() =>
      _db.watchContinueListening();

  Future<Duration?> readResumePosition(int trackId) =>
      _db.readResumePosition(trackId);

  Future<void> saveResumePosition(int trackId, int positionMs) =>
      _db.saveResumePosition(trackId, positionMs);

  Future<void> clearResumePosition(int trackId) =>
      _db.clearResumePosition(trackId);

  Future<void> setTrackFavorite(int id, {required bool favorite}) =>
      _db.setTrackFavorite(id, favorite: favorite);

  Future<void> setTracksFavorite(List<int> ids, {required bool favorite}) =>
      _db.setTracksFavorite(ids, favorite: favorite);

  Stream<List<Track>> watchHiddenTracks() => _db.watchHiddenTracks();

  Stream<int> watchHiddenFileCount() => _db.watchHiddenFileCount();

  Future<void> setHiddenSuppressed(int id, {required bool suppressed}) =>
      _db.setHiddenSuppressed(id, suppressed: suppressed);

  Stream<List<Track>> watchUserHiddenTracks() => _db.watchUserHiddenTracks();

  Future<void> restoreUserHiddenTrack(int id) => _db.restoreUserHiddenTrack(id);

  Future<ListeningStats> readListeningStats() => _db.readListeningStats();

  Future<void> recordListened(int trackId, int deltaMs) =>
      _db.recordListened(trackId, deltaMs);

  // ── M8c passthroughs (user-removed "deleted" tracks) ────────────────────

  /// Multi-select delete = hide from the library, never a MediaStore write.
  Future<void> setTracksHidden(List<int> ids, {bool hidden = true}) =>
      _db.setTracksUserHidden(ids, hidden: hidden);

  /// Live count for Settings' restore row.
  Stream<int> watchHiddenCount() => _db.watchUserHiddenCount();

  Future<void> restoreHiddenTracks() => _db.restoreUserHiddenTracks();

  /// Play counting hook (wired into the audio handler in `main()`).
  Future<void> recordPlay(int trackId) => _db.recordPlay(trackId);

  /// Writes MediaStore first, then the local mirror. A security rejection
  /// throws before the DB changes, so the UI never shows an edit the system
  /// refused.
  ///
  /// Android only: the desktop build has no MediaStore, so the edit is
  /// refused with a clear error instead of silently changing the mirror.
  Future<void> updateTrackTags(
    int id, {
    required String title,
    required String artist,
    required String album,
    required int? year,
    required int? trackNumber,
    required bool clearYear,
    required bool clearTrackNumber,
  }) async {
    final channel = _mediaStore;
    if (channel == null) {
      throw UnsupportedError(
        'Editing tags is only supported on Android — the files on this '
        'computer are left untouched.',
      );
    }
    final updated = await channel.updateAudioTags(
      id: id,
      title: title,
      artist: artist,
      album: album,
      year: year,
      trackNumber: trackNumber,
      clearYear: clearYear,
      clearTrackNumber: clearTrackNumber,
    );
    if (!updated) {
      throw StateError('MediaStore no longer contains this song.');
    }
    await _db.updateTrackTags(
      id,
      title: title,
      artist: artist,
      album: album,
      year: year,
      trackNumber: trackNumber,
    );
  }

  /// Shows the Android 13+ video permission dialog (Videos tab grant button).
  Future<bool> requestVideoPermission() => _scanner.requestVideoPermission();

  Future<bool> hasVideoPermission() => _scanner.hasVideoPermission();

  TracksCompanion _toCompanion(ScannedTrack s) {
    // MediaStore returns 0 for unknown durations; treat as unknown (null) so the
    // database can distinguish "unknown" from a real 0 (which never occurs).
    // The column is non-nullable with default 0 for now; a future migration will
    // make it nullable. For now we store 0 but the ScannedTrack correctly carries
    // null for unknown.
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
