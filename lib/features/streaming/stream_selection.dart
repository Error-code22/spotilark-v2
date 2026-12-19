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

/// Picks the best rendition at or below [quality].
///
/// For a concrete quality ceiling, the tallest available rendition wins, and
/// at that height the highest-bitrate stream wins (video-only DASH is fine:
/// the player attaches the separate audio stream). If nothing fits under the
/// ceiling, the smallest over-cap rendition is used instead of failing.
///
/// For [VideoQuality.best], the tallest stream wins outright, preferring a
/// muxed stream at the same height because it needs no second URL.
MediaStream? selectVideoStream(
  Iterable<MediaStream> streams,
  VideoQuality quality,
) {
  final candidates = streams
      .where((stream) => stream.hasVideo && stream.url.isNotEmpty)
      .toList();
  if (candidates.isEmpty) return null;

  if (quality.height == 0) {
    candidates.sort(_compareBest);
    return candidates.first;
  }

  final withKnownHeight = candidates
      .where((stream) => stream.height > 0)
      .toList();
  if (withKnownHeight.isEmpty) {
    candidates.sort(_compareBest);
    return candidates.first;
  }

  final under = withKnownHeight
      .where((stream) => stream.height <= quality.height)
      .toList();
  if (under.isNotEmpty) {
    under.sort(_compareByHeightThenBitrate);
    return under.first;
  }

  // Nothing at or below the requested ceiling: degrade to the smallest
  // resolution above it, still picking the best bitrate at that height.
  withKnownHeight.sort((a, b) {
    final byHeight = a.height.compareTo(b.height);
    if (byHeight != 0) return byHeight;
    return _compareSameHeight(a, b);
  });
  return withKnownHeight.first;
}

/// Best overall (for [VideoQuality.best] or streams with no height metadata):
/// tallest, then muxed, then highest bitrate, then stable format id.
int _compareBest(MediaStream a, MediaStream b) {
  final byHeight = b.height.compareTo(a.height);
  if (byHeight != 0) return byHeight;

  final byMuxed = (b.isMuxed ? 1 : 0).compareTo(a.isMuxed ? 1 : 0);
  if (byMuxed != 0) return byMuxed;

  return _compareSameHeight(a, b);
}

/// Within a concrete quality ceiling, resolution is fixed so quality comes
/// down to bitrate; muxed only breaks an exact bitrate tie.
int _compareByHeightThenBitrate(MediaStream a, MediaStream b) {
  final byHeight = b.height.compareTo(a.height);
  if (byHeight != 0) return byHeight;
  return _compareSameHeight(a, b);
}

int _compareSameHeight(MediaStream a, MediaStream b) {
  final byBitrate = b.bitrateKbps.compareTo(a.bitrateKbps);
  if (byBitrate != 0) return byBitrate;

  final byMuxed = (b.isMuxed ? 1 : 0).compareTo(a.isMuxed ? 1 : 0);
  if (byMuxed != 0) return byMuxed;

  return a.formatId.compareTo(b.formatId);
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
