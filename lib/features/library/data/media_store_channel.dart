import 'package:flutter/services.dart';

/// One row as reported by the Android MediaStore scanner
/// (`android/app/.../MainActivity.kt`). Nullable everywhere except [id],
/// because MediaStore metadata is frequently incomplete for odd files.
class ScannedTrack {
  const ScannedTrack({
    required this.id,
    this.title,
    this.artist,
    this.album,
    this.albumId,
    this.durationMs,
    this.trackNumber,
    this.year,
    this.sizeBytes,
    this.dateAddedSec,
    this.dateModifiedSec,
    this.mimeType,
    this.bitrate,
    this.folderPath,
    this.fileName,
    this.isHidden,
  });

  final int id;
  final String? title;
  final String? artist;
  final String? album;
  final int? albumId;
  final int? durationMs;
  final int? trackNumber;
  final int? year;
  final int? sizeBytes;
  final int? dateAddedSec;
  final int? dateModifiedSec;
  final String? mimeType;
  final int? bitrate;
  final String? folderPath;
  final String? fileName;
  final bool? isHidden;

  /// Platform channels deliver `Map<Object?, Object?>` — cast every field
  /// explicitly rather than trusting the shape.
  factory ScannedTrack.fromPlatform(Map<Object?, Object?> m) {
    return ScannedTrack(
      id: m['id'] as int,
      title: m['title'] as String?,
      artist: m['artist'] as String?,
      album: m['album'] as String?,
      albumId: m['albumId'] as int?,
      durationMs: m['durationMs'] as int?,
      trackNumber: m['trackNumber'] as int?,
      year: m['year'] as int?,
      sizeBytes: m['sizeBytes'] as int?,
      dateAddedSec: m['dateAddedSec'] as int?,
      dateModifiedSec: m['dateModifiedSec'] as int?,
      mimeType: m['mimeType'] as String?,
      bitrate: m['bitrate'] as int?,
      folderPath: m['folderPath'] as String?,
      fileName: m['fileName'] as String?,
      isHidden: m['isHidden'] as bool?,
    );
  }
}

/// Thin typed wrapper over the `spotilark/media_store` MethodChannel.
///
/// All Android-specific work lives in Kotlin (PLAN.md §2.7: platform code
/// only where unavoidable — a MediaStore scan cannot be done in Dart).
class MediaStoreChannel {
  static const MethodChannel _channel = MethodChannel('spotilark/media_store');

  Future<bool> hasAudioPermission() async {
    return await _channel.invokeMethod<bool>('hasAudioPermission') ?? false;
  }

  /// Returns true if granted. Shows the system permission dialog.
  Future<bool> requestAudioPermission() async {
    return await _channel.invokeMethod<bool>('requestAudioPermission') ?? false;
  }

  /// Full MediaStore audio scan. Runs off the platform main thread in Kotlin.
  Future<List<ScannedTrack>> scanAudio() async {
    final raw = await _channel.invokeMethod<List<Object?>>('scanAudio');
    if (raw == null) return const [];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map(ScannedTrack.fromPlatform)
        .toList();
  }
}
