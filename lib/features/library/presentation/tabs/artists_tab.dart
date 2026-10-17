import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/library_providers.dart';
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
        onPressed: () =>
            ref.read(libraryControllerProvider.notifier).rescan(),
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

        return RefreshIndicator(
          onRefresh: () async =>
              ref.read(libraryControllerProvider.notifier).rescan(),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: list.length,
            itemBuilder: (context, index) {
              final artist = list[index];
              final name = artist.artist.isEmpty
                  ? 'Unknown artist'
                  : artist.artist;
              return GroupTile(
                title: name,
                subtitle: artistSubtitle(artist),
                albumId: artist.albumId,
                artSize: artSize,
                icon: Icons.person,
                onTap: () =>
                    context.push('/artist', extra: name),
              );
            },
          ),
        );
      },
    );
  }
}
