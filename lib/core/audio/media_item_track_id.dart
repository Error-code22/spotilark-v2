/// Resolves the library track id behind a playback [MediaItem].
///
/// [MediaItem.id] is the source URI just_audio opens, not a library key:
/// Android's MediaStore content URI ends in the numeric row id, but a desktop
/// `file://` URI ends in the file NAME and cannot be parsed. The queue builder
/// therefore puts the row id in `extras['trackId']`; parsing the URI stays as
/// a fallback for items built without extras (remote/legacy items).
library;

import 'package:audio_service/audio_service.dart';

/// The library track id behind [item], or null when it is not a library row.
int? trackIdFromMediaItem(MediaItem item) {
  final extras = item.extras;
  final raw = extras?['trackId'];
  if (raw is int) return raw;
  if (raw is String) {
    final parsed = int.tryParse(raw);
    if (parsed != null) return parsed;
  }
  return trackIdFromPlaybackId(item.id);
}

/// The trailing integer of a `content://media/.../<id>` playback id (or a
/// bare numeric id), or null when the id is not a MediaStore row.
int? trackIdFromPlaybackId(String itemId) {
  final uri = Uri.tryParse(itemId);
  if (uri == null || uri.pathSegments.isEmpty) return null;
  return int.tryParse(uri.pathSegments.last);
}
