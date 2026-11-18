/// The seam between "where the music lives" and the library.
///
/// Android reads MediaStore through a platform channel; desktop walks the
/// filesystem in pure Dart. The repository, the drift mapping and the UI
/// only ever see this interface, so the platform never leaks past the
/// scanner.
library;

import 'library_scan_models.dart';

/// One folder a scanner walks.
class ScanRoot {
  const ScanRoot({required this.path, this.label});

  /// Absolute path of the folder (no trailing separator).
  final String path;

  /// Optional human-readable name shown in Settings (e.g. "Music").
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is ScanRoot && other.path == path && other.label == label;

  @override
  int get hashCode => Object.hash(path, label);

  @override
  String toString() => 'ScanRoot($path)';
}

/// Reads the local media library.
///
/// The permission methods exist because Android has a runtime permission
/// gate; a filesystem scanner simply answers "yes".
abstract interface class LibraryScanner {
  /// Whether the app may read audio files right now.
  Future<bool> hasAudioPermission();

  /// Asks the user for the audio permission. Returns the new state.
  Future<bool> requestAudioPermission();

  /// Audio rows. An empty list means "no music found", never an error.
  Future<List<ScannedTrack>> scanAudio();

  /// Whether video files may be listed.
  Future<bool> hasVideoPermission();

  /// Asks the user for the video permission. Returns the new state.
  Future<bool> requestVideoPermission();

  /// Video rows.
  Future<List<ScannedVideo>> scanVideo();
}
