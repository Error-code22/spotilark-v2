/// Where just_audio finds the audio of a local library row.
///
/// Android plays the MediaStore content URI; desktop plays the file itself
/// through a `file://` URI. The resolver is the ONE place that knows which
/// platform the app runs on — the queue builder and the "is this the song
/// that is playing?" check both go through it, so they can never disagree.
library;

import 'package:path/path.dart' as p;

/// Builds the URI just_audio opens for a local library row.
abstract interface class TrackSourceResolver {
  /// The playable URI for one library row.
  ///
  /// [id] is the database id of the row, [folderPath] the directory the file
  /// lives in and [fileName] its base name. The file URI cannot be parsed
  /// back into an id (it ends in the file NAME), so the id travels in the
  /// `MediaItem` extras instead.
  Uri resolve({
    required int id,
    required String folderPath,
    required String fileName,
  });
}

/// Android: the MediaStore content URI (unchanged behaviour).
class MediaStoreTrackSourceResolver implements TrackSourceResolver {
  const MediaStoreTrackSourceResolver();

  @override
  Uri resolve({
    required int id,
    required String folderPath,
    required String fileName,
  }) {
    // The folder and file name are ignored on Android — MediaStore knows
    // where the file is.
    return Uri.parse('content://media/external/audio/media/$id');
  }
}

/// Desktop: a `file://` URI built from the folder + file name.
class DesktopFileTrackSourceResolver implements TrackSourceResolver {
  const DesktopFileTrackSourceResolver();

  @override
  Uri resolve({
    required int id,
    required String folderPath,
    required String fileName,
  }) {
    final target = switch ((folderPath, fileName)) {
      ('', '') => '',
      ('', final name) => name,
      (final dir, '') => dir,
      (final dir, final name) => p.join(dir, name),
    };
    // `Uri.file` does the percent-encoding and the Windows drive-letter
    // handling, so the result is `file:///C:/Music/song.mp3` on Windows and
    // `file:///home/u/Music/song.mp3` on Linux.
    return Uri.file(target);
  }
}
