import 'package:drift/drift.dart';

import '../../../../core/db/app_database.dart';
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
  Future<ScanOutcome> rescan({void Function(int done, int total)? onProgress}) async {
    // 1. Permission gate.
    var granted = await _channel.hasAudioPermission();
    if (!granted) {
      granted = await _channel.requestAudioPermission();
    }
    if (!granted) return ScanOutcome.permissionDenied;

    // 2. Scan MediaStore.
    final List<ScannedTrack> rows;
    try {
      rows = await _channel.scanAudio();
    } catch (_) {
      return ScanOutcome.error;
    }

    // 3. Map to drift companions. Keep this mapping in ONE place so the
    //    schema and the scanner can't drift apart silently.
    final companions = rows.map(_toCompanion).toList();

    // 4. Write. applyScan upserts + soft-deletes missing rows in one pass.
    await _db.applyScan(companions);
    onProgress?.call(companions.length, companions.length);

    return companions.isEmpty ? ScanOutcome.empty : ScanOutcome.success;
  }

  /// Live library stream for the UI to watch.
  Stream<List<Track>> watchTracks() => _db.watchTracks();

  Future<int> countVisible() => _db.countVisible();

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
}
