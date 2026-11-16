/// Pure rendition selection. No network, no platform calls — this is the
/// part that unit tests can pin down completely.
library;

import 'stream_models.dart';

/// How far above an audio ceiling a stream may sit before it is considered a
/// data-saver violation. YouTube's nominal 128 kbps mux often reports 129–130
/// kbps; dropping to 48 kbps to honour the last 2 kbps would be silly.
const double audioCapTolerance = 0.10;

/// Picks the audio rendition closest to [quality] without ignoring the
/// data-saver ceiling by more than [audioCapTolerance].
///
/// Ordering is highest bitrate first, with AAC preferred over Opus on a tie
/// (slightly safer across Android media codecs). If every rendition is above
/// the ceiling, the lowest one is returned instead of failing — a data-saver
/// setting should degrade, not break playback.
MediaStream? selectAudioStream(
  Iterable<MediaStream> streams,
  AudioQuality quality,
) {
  final candidates = streams
      .where((stream) => stream.isAudioOnly && stream.url.isNotEmpty)
      .toList();
  if (candidates.isEmpty) return null;

  candidates.sort((a, b) {
    final byBitrate = b.bitrateKbps.compareTo(a.bitrateKbps);
    if (byBitrate != 0) return byBitrate;

    final byCodec = _audioCodecRank(a).compareTo(_audioCodecRank(b));
    if (byCodec != 0) return byCodec;

    return a.formatId.compareTo(b.formatId);
  });

  MediaStream? highestUnder;
  for (final stream in candidates) {
    if (stream.bitrateKbps <= quality.kbps) {
      highestUnder = stream;
      break;
    }
  }

  MediaStream? lowestAbove;
  for (final stream in candidates.reversed) {
    if (stream.bitrateKbps > quality.kbps) {
      lowestAbove = stream;
      break;
    }
  }

  if (highestUnder == null) return lowestAbove;
  if (lowestAbove == null) return highestUnder;

  final toleranceKbps = quality.kbps * audioCapTolerance;
  final aboveIsClose = lowestAbove.bitrateKbps <= quality.kbps + toleranceKbps;
  final aboveIsCloser =
      (lowestAbove.bitrateKbps - quality.kbps) <
      (quality.kbps - highestUnder.bitrateKbps);

  return aboveIsClose && aboveIsCloser ? lowestAbove : highestUnder;
}

/// Whether [stream] exceeds the requested ceiling by more than the tolerance.
bool audioExceedsCap(MediaStream stream, AudioQuality quality) {
  return stream.bitrateKbps > quality.kbps + quality.kbps * audioCapTolerance;
}

/// Picks the tallest rendition at or below [quality].
///
/// At the same height, a muxed stream wins over video-only because it needs
/// no second URL. For [VideoQuality.best], the tallest stream wins outright.
///
/// When a specific quality (not [VideoQuality.best]) is requested, muxed
/// streams are preferred over taller video-only ones — a lower-resolution
/// muxed stream plays with audio, while a taller video-only stream plays
/// silently. This prevents YouTube DASH video-only renditions from being
/// selected when a muxed alternative exists.
MediaStream? selectVideoStream(
  Iterable<MediaStream> streams,
  VideoQuality quality,
) {
  final candidates = streams
      .where((stream) => stream.hasVideo && stream.url.isNotEmpty)
      .toList();
  if (candidates.isEmpty) return null;

  // Separate muxed (video+audio in one URL) from video-only (DASH).
  final muxed = candidates.where((s) => s.isMuxed).toList();
  final videoOnly = candidates.where((s) => !s.isMuxed).toList();

  // For a specific quality ceiling, prefer a muxed stream at or below it.
  // A lower-resolution muxed stream plays with audio; a taller video-only
  // stream plays silently.
  if (quality.height > 0) {
    final muxedUnder = muxed
        .where((s) => s.height > 0 && s.height <= quality.height)
        .toList()
      ..sort((a, b) => b.height.compareTo(a.height));
    if (muxedUnder.isNotEmpty) return muxedUnder.first;

    // No muxed stream at this quality — fall back to the best muxed at any
    // height (lower resolution but has audio).
    final muxedAny = muxed..sort((a, b) => b.height.compareTo(a.height));
    if (muxedAny.isNotEmpty) return muxedAny.first;
  }

  // Otherwise (best quality, or no muxed streams at all), pick tallest,
  // preferring muxed at the same height.
  candidates.sort((a, b) {
    final byHeight = b.height.compareTo(a.height);
    if (byHeight != 0) return byHeight;

    final byMuxed = (b.isMuxed ? 1 : 0).compareTo(a.isMuxed ? 1 : 0);
    if (byMuxed != 0) return byMuxed;

    final byBitrate = b.bitrateKbps.compareTo(a.bitrateKbps);
    if (byBitrate != 0) return byBitrate;

    return a.formatId.compareTo(b.formatId);
  });

  if (quality.height == 0) return candidates.first;

  final withKnownHeight = candidates
      .where((stream) => stream.height > 0)
      .toList();
  if (withKnownHeight.isEmpty) return candidates.first;

  for (final stream in withKnownHeight) {
    if (stream.height <= quality.height) return stream;
  }

  return withKnownHeight.last;
}

/// 0 = AAC/MP4, 1 = Opus/WebM, 2 = anything else.
int _audioCodecRank(MediaStream stream) {
  final mime = (stream.mimeType ?? '').toLowerCase();
  final codec = (stream.codec ?? '').toLowerCase();

  if (mime.contains('mp4') || codec.contains('mp4a') || codec.contains('aac')) {
    return 0;
  }
  if (mime.contains('webm') ||
      codec.contains('opus') ||
      codec.contains('vorbis')) {
    return 1;
  }
  return 2;
}
