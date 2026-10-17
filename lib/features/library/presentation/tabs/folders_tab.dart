import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/library_providers.dart';
import '../widgets/group_tiles.dart';
import '../widgets/library_states.dart';

/// Folder tab (Lark's `AudioFolderFragment`) — folders by path with song
/// counts; tap pushes the folder's files.
class FoldersTab extends ConsumerWidget {
  const FoldersTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(foldersProvider);
    final artSize = ref.watch(densityProvider.select((d) => d.artSize));

    return folders.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LibraryMessage(
        icon: Icons.error_outline,
        title: 'Folders error',
        message: '$e',
        buttonLabel: 'Try again',
        onPressed: () =>
            ref.read(libraryControllerProvider.notifier).rescan(),
      ),
      data: (list) {
        if (list.isEmpty) {
          return LibraryMessage(
            icon: Icons.folder_off,
            title: 'No folders found',
            message: 'The folder structure of your music appears here.',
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
              final folder = list[index];
              return FolderTile(
                folder: folder,
                artSize: artSize,
                onTap: () => context.push('/folder', extra: folder.path),
              );
            },
          ),
        );
      },
    );
  }
}
