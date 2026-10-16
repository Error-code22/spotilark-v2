import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/audio/audio_handler.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/db/database_provider.dart';

/// The single [PlaybackHandler] instance. Overridden in `main()` with the
/// real one after `AudioService.init`.
final audioHandlerProvider = Provider<PlaybackHandler>((ref) {
  throw UnimplementedError('Overridden in main() with the real handler.');
});

/// Playback state (playing/paused/processing) as a Riverpod stream, sourced
/// from the audio_service session. Screens watch this — never a 4Hz
/// notifyListeners (PLAN.md §2.4).
final playbackStateProvider = StreamProvider<PlaybackState>((ref) {
  return ref.watch(audioHandlerProvider).playbackState;
});

/// The currently-playing [MediaItem], from the session. Nullable — null when
/// nothing is loaded.
final mediaItemProvider = StreamProvider<MediaItem?>((ref) {
  return ref.watch(audioHandlerProvider).mediaItem;
});

/// Convenience: is anything currently playing?
final isPlayingProvider = Provider<bool>((ref) {
  final state = ref.watch(playbackStateProvider);
  return state.value?.playing ?? false;
});

/// The queue the session is working through.
final queueProvider = Provider<List<MediaItem>>((ref) {
  return ref.watch(audioHandlerProvider).queue.value;
});

/// Converts visible library tracks into [MediaItem]s and starts playback
/// from [startIndex]. This is the one entry point the UI calls on tap.
Future<void> playTracks(WidgetRef ref, List<Track> tracks,
    {int startIndex = 0}) async {
  if (tracks.isEmpty) return;

  final db = ref.read(databaseProvider);
  final items = tracks.map((t) => _toMediaItem(t, db)).toList();

  await ref.read(audioHandlerProvider).setQueueAndPlay(items,
      startIndex: startIndex);
}

/// Builds a [MediaItem] from a track row.
///
/// The [MediaItem.id] is the MediaStore content URI — that's what just_audio
/// actually plays, and it doubles as the stable key back to our track id.
MediaItem _toMediaItem(Track track, AppDatabase _) {
  return MediaItem(
    id: PlaybackHandler.sourceForTrackId(track.id).toString(),
    title: track.title,
    artist: track.artist.isEmpty ? null : track.artist,
    album: track.album.isEmpty ? null : track.album,
    duration: track.durationMs > 0
        ? Duration(milliseconds: track.durationMs)
        : null,
  );
}
