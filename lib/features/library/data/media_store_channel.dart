/// Android's MediaStore access: the platform channel and the [LibraryScanner]
/// built on top of it.
///
/// All Android-specific work lives in Kotlin (PLAN.md §2.7: platform code
/// only where unavoidable — a MediaStore scan cannot be done in Dart).
library;

import 'package:flutter/services.dart';

import 'library_scan_models.dart';
import 'library_scanner.dart';

export 'library_scan_models.dart';

/// Thin typed wrapper over the `spotilark/media_store` MethodChannel.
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

  // ── M4: video + art ──────────────────────────────────────────────────────

  Future<bool> hasVideoPermission() async {
    return await _channel.invokeMethod<bool>('hasVideoPermission') ?? false;
  }

  Future<bool> requestVideoPermission() async {
    return await _channel.invokeMethod<bool>('requestVideoPermission') ?? false;
  }

  /// MediaStore video scan — same off-main-thread path as [scanAudio].
  Future<List<ScannedVideo>> scanVideo() async {
    final raw = await _channel.invokeMethod<List<Object?>>('scanVideo');
    if (raw == null) return const [];
    return raw
        .whereType<Map<Object?, Object?>>()
        .map(ScannedVideo.fromPlatform)
        .toList();
  }

  /// JPEG/PNG bytes of an album cover, or null when the album has no art
  /// (a normal case — Kotlin returns null, never an error, for misses).
  Future<Uint8List?> getAlbumArt(int albumId) async {
    return await _channel.invokeMethod<Uint8List>('albumArt', albumId);
  }

  /// Thumbnail bytes for a video id, or null on miss.
  Future<Uint8List?> getVideoThumb(int videoId) async {
    return await _channel.invokeMethod<Uint8List>('videoThumb', videoId);
  }

  /// Writes the user-editable columns of one MediaStore audio row.
  ///
  /// Android may reject edits to files the app does not own (Android 10+
  /// scoped storage); that arrives as a [PlatformException] with code
  /// `SECURITY` and the editor surfaces it. Returns false when MediaStore
  /// reports that nothing matched the id.
  Future<bool> updateAudioTags({
    required int id,
    String? title,
    String? artist,
    String? album,
    int? year,
    int? trackNumber,
    bool clearYear = false,
    bool clearTrackNumber = false,
  }) async {
    final args = <String, Object?>{'id': id};
    if (title != null) args['title'] = title;
    if (artist != null) args['artist'] = artist;
    if (album != null) args['album'] = album;
    if (clearYear) {
      args['year'] = null;
    } else if (year != null) {
      args['year'] = year;
    }
    if (clearTrackNumber) {
      args['trackNumber'] = null;
    } else if (trackNumber != null) {
      args['trackNumber'] = trackNumber;
    }
    return await _channel.invokeMethod<bool>('updateAudioTags', args) ?? false;
  }

  /// Sets the full song as the system ringtone.
  ///
  /// Returns `ok`, `permission` (Android's Modify system settings screen was
  /// opened), or `not_found`. Trimming is not performed: cutting compressed
  /// audio needs a decoder/encoder, which v1 does not ship.
  Future<String> setRingtone(int id) async {
    return await _channel.invokeMethod<String>('setRingtone', id) ??
        'not_found';
  }
}

/// The Android implementation of [LibraryScanner]: MediaStore through the
/// platform channel.
class MediaStoreLibraryScanner implements LibraryScanner {
  MediaStoreLibraryScanner(this._channel);

  final MediaStoreChannel _channel;

  @override
  Future<bool> hasAudioPermission() => _channel.hasAudioPermission();

  @override
  Future<bool> requestAudioPermission() => _channel.requestAudioPermission();

  @override
  Future<List<ScannedTrack>> scanAudio() => _channel.scanAudio();

  @override
  Future<bool> hasVideoPermission() => _channel.hasVideoPermission();

  @override
  Future<bool> requestVideoPermission() => _channel.requestVideoPermission();

  @override
  Future<List<ScannedVideo>> scanVideo() => _channel.scanVideo();
}
