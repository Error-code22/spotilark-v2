import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/db/library_sort.dart';
import '../../data/library_providers.dart';
import '../widgets/alphabet_list.dart';
import '../widgets/group_tiles.dart';
import '../widgets/library_states.dart';

/// Artists tab (Lark's `MainAudioArtistFragment`) — circular art + name +
/// count rows; tap pushes the artist's songs.
class ArtistsTab extends ConsumerWidget {
  const ArtistsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(artistsProvider);
    final artSize = ref.watch(densityProvider.select((d) => d.artSize));

    return artists.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LibraryMessage(
        icon: Icons.error_outline,
        title: 'Artists error',
        message: '$e',
        buttonLabel: 'Try again',
        onPressed: () => ref.read(libraryControllerProvider.notifier).rescan(),
      ),
      data: (list) {
        if (list.isEmpty) {
          return LibraryMessage(
            icon: Icons.person_off,
            title: 'No artists found',
            message: 'Your music will be grouped by artist here.',
            buttonLabel: 'Rescan',
            onPressed: () =>
                ref.read(libraryControllerProvider.notifier).rescan(),
          );
        }

        final sort =
            ref.watch(tabSortProvider.select((s) => s[LibraryTab.artists])) ??
            LibrarySort.aToZ;

        Widget row(BuildContext context, ArtistGroup artist) {
          final name = artist.artist.isEmpty ? 'Unknown artist' : artist.artist;
          return GroupTile(
            title: name,
            subtitle: artistSubtitle(artist),
            albumId: artist.albumId,
            artSize: artSize,
            icon: Icons.person,
            onTap: () => context.push('/artist', extra: name),
          );
        }

        final padding = EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 16,
        );

        return RefreshIndicator(
          onRefresh: () async =>
              ref.read(libraryControllerProvider.notifier).rescan(),
          child: sort == LibrarySort.aToZ
              ? AlphabetList<ArtistGroup>(
                  items: list,
                  labelOf: (artist) =>
                      artist.artist.isEmpty ? 'Unknown artist' : artist.artist,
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
      },
    );
  }
}
