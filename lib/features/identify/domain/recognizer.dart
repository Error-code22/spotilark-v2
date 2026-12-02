/// Provider-agnostic recognition seam for the Identify feature (M11).
///
/// A [Recognizer] turns captured audio bytes into a [RecognitionResult].
/// Real implementations (e.g. shazamio on the host) live behind this
/// interface; tests use [FakeRecognizer] from `data/fake_recognizer.dart`.
/// This file knows nothing about shazamio, Python, or HTTP.
library;

import 'dart:typed_data';

/// A recognition request: raw audio bytes plus the format they were captured in.
class RecognitionRequest {
  RecognitionRequest({
    required List<int> audio,
    this.format = 'pcm16',
    required this.sampleRate,
    required this.durationMs,
  }) : audio = audio is Uint8List ? audio : Uint8List.fromList(audio);

  /// Raw audio bytes. Accepts [List<int>] or [Uint8List]; stored as [Uint8List].
  final Uint8List audio;

  /// Capture format, e.g. 'pcm16'.
  final String format;

  /// Sample rate in Hz (e.g. 16000).
  final int sampleRate;

  /// Capture length in milliseconds.
  final int durationMs;

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecognitionRequest &&
          runtimeType == other.runtimeType &&
          _sameBytes(audio, other.audio) &&
          format == other.format &&
          sampleRate == other.sampleRate &&
          durationMs == other.durationMs;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(audio), format, sampleRate, durationMs);

  @override
  String toString() =>
      'RecognitionRequest(format: $format, sampleRate: $sampleRate, '
      'durationMs: $durationMs, bytes: ${audio.length})';
}

/// Outcome of [Recognizer.recognize].
sealed class RecognitionResult {
  const RecognitionResult();
}

/// A successful match.
class RecognitionSuccess extends RecognitionResult {
  const RecognitionSuccess({
    required this.key,
    required this.title,
    required this.artist,
    required this.album,
    this.artworkUrl,
    required this.score,
    this.matchedTrackId,
    this.youtubeVideoId,
  });

  /// Shazam track key used to correlate results and cache lookups.
  final String key;
  final String title;
  final String artist;
  final String album;
  final String? artworkUrl;
  final double score;
  final int? matchedTrackId;

  /// The YouTube video Shazam shows for this track, when it has one.
  ///
  /// This is a normal YouTube video id, so the PC's yt-dlp can play it
  /// directly instead of searching and hoping for a match.
  final String? youtubeVideoId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecognitionSuccess &&
          runtimeType == other.runtimeType &&
          key == other.key &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          artworkUrl == other.artworkUrl &&
          score == other.score &&
          matchedTrackId == other.matchedTrackId &&
          youtubeVideoId == other.youtubeVideoId;

  @override
  int get hashCode => Object.hash(
    key,
    title,
    artist,
    album,
    artworkUrl,
    score,
    matchedTrackId,
    youtubeVideoId,
  );
}

/// A failure with a protocol-mirroring code.
class RecognitionFailure extends RecognitionResult {
  /// Failure codes mirroring [ConnectRecognizeFailed] codes.
  static const noMatch = 'noMatch';
  static const lowScore = 'lowScore';
  static const notAllowed = 'notAllowed';
  static const unavailable = 'unavailable';
  static const busy = 'busy';
  static const tooLarge = 'tooLarge';
  static const timeout = 'timeout';
  static const upstream = 'upstream';

  const RecognitionFailure({required this.code, required this.message});

  final String code;
  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecognitionFailure &&
          runtimeType == other.runtimeType &&
          code == other.code &&
          message == other.message;

  @override
  int get hashCode => Object.hash(code, message);
}

/// Converts captured audio into a [RecognitionResult].
///
/// Implementations are provider-specific and injected where used; this
/// package never shells out or makes network calls itself.
abstract class Recognizer {
  /// Recognize [request] and return the outcome. Never returns null.
  Future<RecognitionResult> recognize(RecognitionRequest request);
}
