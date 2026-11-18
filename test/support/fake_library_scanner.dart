/// A [LibraryScanner] the tests can hand to the provider.
///
/// The scanner is the seam between "where the music lives" and the library
/// (MediaStore on Android, the filesystem on desktop). Widget tests used to
/// mock the `spotilark/media_store` platform channel — that only works on
/// Android, and on desktop the app would really walk the developer's music
/// folder. Overriding `libraryScannerProvider` keeps the tests platform
/// independent AND hermetic.
library;

import 'package:spotilark/features/library/data/library_scan_models.dart';
import 'package:spotilark/features/library/data/library_scanner.dart';

/// A scanner that returns exactly what the test hands it.
class FakeLibraryScanner implements LibraryScanner {
  FakeLibraryScanner({
    this.audio = const [],
    this.video = const [],
    this.audioPermission = true,
    this.videoPermission = true,
  });

  /// The audio rows a scan reports.
  final List<ScannedTrack> audio;

  /// The video rows a scan reports.
  final List<ScannedVideo> video;

  /// Whether the audio permission is granted.
  final bool audioPermission;

  /// Whether the video permission is granted.
  final bool videoPermission;

  @override
  Future<bool> hasAudioPermission() async => audioPermission;

  @override
  Future<bool> requestAudioPermission() async => audioPermission;

  @override
  Future<List<ScannedTrack>> scanAudio() async => audio;

  @override
  Future<bool> hasVideoPermission() async => videoPermission;

  @override
  Future<bool> requestVideoPermission() async => videoPermission;

  @override
  Future<List<ScannedVideo>> scanVideo() async => video;
}

/// Builds a scanner from the raw maps the MediaStore channel used to return.
///
/// The maps keep the shape the Kotlin side sends, so a test can move from the
/// old channel mock to the seam without rewriting its fixtures.
FakeLibraryScanner scannerFromMaps({
  List<Map<String, Object?>> audio = const [],
  List<Map<String, Object?>> video = const [],
  bool audioPermission = true,
  bool videoPermission = true,
}) {
  return FakeLibraryScanner(
    audio: [for (final row in audio) ScannedTrack.fromPlatform(row)],
    video: [for (final row in video) ScannedVideo.fromPlatform(row)],
    audioPermission: audioPermission,
    videoPermission: videoPermission,
  );
}
