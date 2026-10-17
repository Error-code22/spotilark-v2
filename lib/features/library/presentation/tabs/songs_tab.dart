import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/audio/audio_handler.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/db/library_sort.dart';
import '../../../playback/data/playback_providers.dart';
import '../../data/library_providers.dart';
import '../widgets/library_states.dart';
import '../widgets/song_tile.dart';

/// Music tab content (Lark's `SongsFragment`) — the M1 flat list, now with
/// real cover art, the shared density, and the sort order coming from
/// [tabSortProvider]. Body-only: the tab host owns the scaffold.
class SongsTab extends ConsumerWidget {
  const SongsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(libraryControllerProvider);
    final tracks = ref.watch(sortedTracksProvider);
    final density = ref.watch(densityProvider);

    // Scanning with nothing loaded yet — full-screen spinner.
    if (status == LibraryStatus.scanning && !tracks.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }

    // Permission refused — explain and offer a way out.
    if (status == LibraryStatus.permissionDenied) {
      return LibraryMessage(
        icon: Icons.folder_off,
        title: 'Access needed',
        message:
            'Spotilark needs permission to read the music on your device. '
            'Nothing is uploaded — the library stays on your phone.',
        buttonLabel: 'Grant access',
        onPressed: () =>
            ref.read(libraryControllerProvider.notifier).rescan(),
      );
    }

    // Scan errored.
    if (status == LibraryStatus.error) {
      return LibraryMessage(
        icon: Icons.error_outline,
        title: 'Scan failed',
        message: 'Something went wrong reading your library.',
        buttonLabel: 'Try again',
        onPressed: () =>
            ref.read(libraryControllerProvider.notifier).rescan(),
      );
    }

    return tracks.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LibraryMessage(
        icon: Icons.error_outline,
        title: 'Library error',
        message: '$e',
        buttonLabel: 'Try again',
        onPressed: () => ref.read(libraryControllerProvider.notifier).rescan(),
      ),
      data: (list) {
        if (list.isEmpty) {
          return LibraryMessage(
            icon: Icons.music_off,
            title: 'No music found',
            message: 'Add audio files to your device and they\'ll show up here.',
            buttonLabel: 'Rescan',
            onPressed: () =>
                ref.read(libraryControllerProvider.notifier).rescan(),
          );
        }

        // Tapping a song starts playback of the WHOLE list from that row —
        // so the queue is the library order, exactly like Lark.
        final nowPlaying = ref.watch(mediaItemProvider).value;

        return RefreshIndicator(
          onRefresh: () =>
              ref.read(libraryControllerProvider.notifier).rescan(),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            // The shell injects +minibarHeight into bottom padding while a
            // track is loaded (static, so no per-frame rebuilds) — honour it
            // so the last row never hides under the minibar.
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: list.length,
            itemBuilder: (context, index) {
              final track = list[index];
              final isCurrent = nowPlaying != null &&
                  nowPlaying.id ==
                      PlaybackHandler.sourceForTrackId(track.id).toString();

              return SongTile.fromTrack(
                track,
                density: density,
                isPlaying: isCurrent,
                onTap: () => playTracks(ref, list, startIndex: index),
              );
            },
          ),
        );
      },
    );
  }
}

/// Music-tab stream: all audio tracks, re-sorted when the tab's sort changes.
final sortedTracksProvider = StreamProvider<List<Track>>((ref) {
  final sort =
      ref.watch(tabSortProvider.select((s) => s[LibraryTab.music])) ??
          LibrarySort.aToZ;
  return ref.watch(libraryRepositoryProvider).watchSortedTracks(sort);
});
