/// Finding the same song more than once.
///
/// Two files count as the same recording when their normalized title and
/// artist match and their durations are within [_durationTolerance]. That is
/// deliberately conservative: a live version, a radio edit or a remix must
/// never be offered for removal as a "duplicate".
///
/// Nothing here touches the disk. A duplicate group is a view over library
/// rows; the screen decides what to do with them.
library;

import '../../../core/db/app_database.dart' show Track;

/// Two encodes of one recording rarely agree to the millisecond.
const _durationToleranceMs = 3000;

/// Lossless formats win even when a lossy copy reports a higher bitrate
/// number, because that number is not comparable across codecs.
const _losslessExtensions = {'flac', 'wav', 'aiff', 'aif', 'ape', 'alac'};

/// One set of files that appear to be the same recording.
class DuplicateGroup {
  const DuplicateGroup({
    required this.signature,
    required this.title,
    required this.artist,
    required this.tracks,
  });

  /// Stable across rebuilds so the UI can remember a chosen file.
  final String signature;
  final String title;
  final String artist;

  /// Best candidate first. [tracks] is never shorter than two.
  final List<Track> tracks;

  /// The file the finder would keep if the user does not choose.
  Track get suggested => tracks.first;

  /// Bytes that would stop being listed if every copy but the kept one went
  /// away. These are real file sizes, not an estimate.
  int get wastedBytes =>
      tracks.skip(1).fold(0, (sum, track) => sum + track.sizeBytes);

  int get extraCopies => tracks.length - 1;
}

/// Groups [tracks] into duplicate sets, biggest waste first.
///
/// Videos, deleted rows, user-hidden rows and zero-length files are ignored:
/// they are not candidates for cleanup and including them would make the
/// counts lie.
List<DuplicateGroup> findDuplicates(Iterable<Track> tracks) {
  final buckets = <String, List<Track>>{};

  for (final track in tracks) {
    if (track.isVideo || track.isDeleted || track.isUserHidden) continue;
    if (track.durationMs <= 0) continue;
    buckets.putIfAbsent(_identity(track), () => []).add(track);
  }

  final groups = <DuplicateGroup>[];
  for (final bucket in buckets.values) {
    if (bucket.length < 2) continue;

    // Sort by duration, then walk the bucket once and cut it wherever the gap
    // to the cluster's first track exceeds the tolerance. A 4:03 song and its
    // 4:04 encode stay together; a 3:40 radio edit does not.
    bucket.sort((a, b) => a.durationMs.compareTo(b.durationMs));
    var start = 0;
    while (start < bucket.length) {
      final anchor = bucket[start].durationMs;
      var end = start + 1;
      while (end < bucket.length &&
          bucket[end].durationMs - anchor <= _durationToleranceMs) {
        end++;
      }

      if (end - start > 1) {
        final ordered = bucket.sublist(start, end)..sort(_byQuality);
        groups.add(
          DuplicateGroup(
            signature:
                '${_identity(ordered.first)}|${ordered.first.durationMs}',
            title: ordered.first.title,
            artist: ordered.first.artist,
            tracks: List.unmodifiable(ordered),
          ),
        );
      }
      start = end;
    }
  }

  groups.sort((a, b) {
    final waste = b.wastedBytes.compareTo(a.wastedBytes);
    if (waste != 0) return waste;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return List.unmodifiable(groups);
}

/// Case and whitespace only.
///
/// Stripping punctuation or bracketed text would merge `Song` with `Song
/// (Live)` and make the finder dangerous. Copies of one file share their tags,
/// so this is enough.
String _identity(Track track) =>
    '${_normalize(track.title)}|${_normalize(track.artist)}';

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// True when this looks like a lossless container.
bool isLossless(Track track) {
  final mime = track.mimeType.toLowerCase();
  if (mime.contains('flac') ||
      mime.contains('wav') ||
      mime.contains('aiff') ||
      mime.contains('alac') ||
      mime.contains('ape')) {
    return true;
  }
  final name = track.fileName.toLowerCase();
  final dot = name.lastIndexOf('.');
  if (dot < 0) return false;
  return _losslessExtensions.contains(name.substring(dot + 1));
}

/// Higher is better: lossless, then bitrate, then file size, then id.
int _byQuality(Track a, Track b) {
  final lossless = isLossless(a);
  if (lossless != isLossless(b)) return lossless ? -1 : 1;

  final bitrate = (b.bitrate ?? 0).compareTo(a.bitrate ?? 0);
  if (bitrate != 0) return bitrate;

  final size = b.sizeBytes.compareTo(a.sizeBytes);
  if (size != 0) return size;

  return a.id.compareTo(b.id);
}
