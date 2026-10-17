import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/library_providers.dart';
import '../widgets/group_tiles.dart';
import '../widgets/library_states.dart';

/// Albums tab (Lark's `MainAudioAlbumFragment`) — same row shape as Artists;
/// tap pushes the album's songs in track order.
class AlbumsTab extends ConsumerWidget {
  const AlbumsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(albumsProvider);
    final artSize = ref.watch(densityProvider.select((d) => d.artSize));

    return albums.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LibraryMessage(
        icon: Icons.error_outline,
        title: 'Albums error',
        message: '$e',
        buttonLabel: 'Try again',
        onPressed: () =>
            ref.read(libraryControllerProvider.notifier).rescan(),
      ),
      data: (list) {
        if (list.isEmpty) {
          return LibraryMessage(
            icon: Icons.album,
            title: 'No albums found',
            message: 'Album tags from your music will group up here.',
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
              final album = list[index];
              final name =
                  album.album.isEmpty ? 'Unknown album' : album.album;
              return GroupTile(
                title: name,
                subtitle: albumSubtitle(album),
                albumId: album.albumId,
                artSize: artSize,
                onTap: () => context.push('/album', extra: name),
              );
            },
          ),
        );
      },
    );
  }
}
