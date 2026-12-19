import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/db/library_sort.dart';
import '../../../../core/platform/desktop_layout.dart';
import '../../../../core/utils/format.dart';
import '../../../playback/data/play_context.dart';
import '../../../playback/data/playback_providers.dart';
import '../../data/library_providers.dart';
import '../../data/selection_providers.dart';
import '../widgets/alphabet_list.dart';
import '../widgets/library_states.dart';
import '../widgets/selection_bar.dart';
import '../widgets/song_tile.dart';
import '../widgets/track_action_sheet.dart';
import '../widgets/track_list_header.dart';

/// Music tab content (Lark's `SongsFragment`) â€” the M1 flat list, now with
/// real cover art, the shared density, and the sort order coming from
/// [tabSortProvider]. Body-only: the tab host owns the scaffold.
class SongsTab extends ConsumerWidget {
  const SongsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(libraryControllerProvider);
    final tracks = ref.watch(sortedTracksProvider);
    final density = ref.watch(densityProvider);

    // Scanning with nothing loaded yet â€” full-screen spinner.
    if (status == LibraryStatus.scanning && !tracks.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }

    // Permission refused â€” explain and offer a way out.
    if (status == LibraryStatus.permissionDenied) {
      return LibraryMessage(
        icon: Icons.folder_off,
        title: 'Access needed',
        message:
            'Spotilark needs permission to read the music on your device. '
            'Nothing is uploaded â€” the library stays on your phone.',
        buttonLabel: 'Grant access',
        onPressed: () => ref.read(libraryControllerProvider.notifier).rescan(),
      );
    }

    // Desktop with no folder configured â€” say what to do instead of
    // pretending the scan broke.
    if (status == LibraryStatus.noFolders) {
      return LibraryMessage(
        icon: Icons.folder_open,
        title: 'No music folders',
        message:
            'Tell Spotilark which folder holds your music and it will scan '
            'it. Your files are never moved or copied.',
        buttonLabel: 'Choose folder',
        onPressed: () => context.push('/settings'),
      );
    }

    // Scan errored.
    if (status == LibraryStatus.error) {
      return LibraryMessage(
        icon: Icons.error_outline,
        title: 'Scan failed',
        message: 'Something went wrong reading your library.',
        buttonLabel: 'Try again',
        onPressed: () => ref.read(libraryControllerProvider.notifier).rescan(),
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
            message:
                'Add audio files to your device and they\'ll show up here.',
            buttonLabel: 'Rescan',
            onPressed: () =>
                ref.read(libraryControllerProvider.notifier).rescan(),
          );
        }

        // Tapping a song starts playback of the WHOLE list from that row â€”
        // so the queue is the library order, exactly like Lark.
        final nowPlaying = ref.watch(mediaItemProvider).value;
        // Only an actively-playing current row animates its wave (paused
        // transport freezes the bars).
        final playing = ref.watch(isPlayingProvider);

        // M8c multi-select (Â§17.3): an empty selection means normal playback
        // rows; a non-empty one swaps taps/long-presses for ticks and adds
        // the operation bar under the list.
        final selection = ref.watch(selectionProvider);
        final selecting = selection.isNotEmpty;

        // The Aâ€“Z rail belongs to the alphabetised view only â€” grouping a
        // "Most played" / "Artist" sort by title letter would lie about the
        // order, so those keep the plain list.
        final sort =
            ref.watch(tabSortProvider.select((s) => s[LibraryTab.music])) ??
            LibrarySort.aToZ;

        // `playTracks` needs the row's index in the FULL list, but the Aâ€“Z
        // view renders per-section â€” look it up instead of trusting the
        // section's local index.
        final indexById = {for (var i = 0; i < list.length; i++) list[i].id: i};

        Widget row(BuildContext context, Track track) {
          final index = indexById[track.id] ?? 0;
          final isCurrent =
              nowPlaying != null && nowPlaying.id == trackSourceId(ref, track);
          final isSelected = selection.contains(track.id);

          void toggle() =>
              ref.read(selectionProvider.notifier).toggle(track.id);

          return SongTile.fromTrack(
            track,
            density: density,
            isPlaying: isCurrent,
            playing: playing,
            onTap: selecting
                ? toggle
                : () => playTracks(
                    ref,
                    list,
                    startIndex: index,
                    context: const PlayContext(kind: 'songs', title: 'Songs'),
                  ),
            onLongPress: selecting
                ? toggle
                : () => ref.read(selectionProvider.notifier).start(track.id),
            trailing: selecting
                ? Checkbox(
                    value: isSelected,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (_) => toggle(),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatDurationMs(track.durationMs),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.more_vert, size: 20),
                        onPressed: () =>
                            showTrackActionSheet(context, ref, track),
                      ),
                    ],
                  ),
          );
        }

        final padding = EdgeInsets.only(
          // The shell injects +minibarHeight into bottom padding while a
          // track is loaded (static, so no per-frame rebuilds) â€” honour it
          // so the last row never hides under the minibar.
          bottom: MediaQuery.paddingOf(context).bottom + 16,
        );

        final listView = RefreshIndicator(
          onRefresh: () =>
              ref.read(libraryControllerProvider.notifier).rescan(),
          child: sort == LibrarySort.aToZ
              ? AlphabetList<Track>(
                  items: list,
                  labelOf: (track) => track.title,
                  padding: padding,
                  rowBuilder: row,
                )
              : ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: padding,
                  itemCount: list.length,
                  itemBuilder: (context, index) => row(context, list[index]),
                ),
        );

        if (!selecting) {
          // Desktop replaces the phone tab strip with the sidebar, so the
          // freed row carries Spotify-style column labels instead.
          if (!isDesktopLayout(context)) return listView;
          return Column(
            children: [
              TrackListHeader(density: density),
              Expanded(child: listView),
            ],
          );
        }

        return Column(
          children: [
            Expanded(child: listView),
            // Lift the selection bar above the floating mini-player pill.
            // The list still runs full-height behind the pill; the injected
            // bottom padding is the exact shell strip height.
            Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom,
              ),
              child: SelectionBar(tracks: list),
            ),
          ],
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
