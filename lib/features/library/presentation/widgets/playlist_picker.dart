import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/library_providers.dart';
import 'playlist_dialogs.dart';

/// Shared "Add to playlist" sheet for local songs and YouTube results.
///
/// [add] must return `true` when a row was inserted, `false` when the item is
/// already in that playlist, and `null` when the write failed.
Future<void> showPlaylistPicker(
  BuildContext context, {
  required Future<bool?> Function(int playlistId) add,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => _PlaylistPickerSheet(
      hostContext: context,
      sheetContext: sheetContext,
      add: add,
    ),
  );
}

class _PlaylistPickerSheet extends ConsumerWidget {
  const _PlaylistPickerSheet({
    required this.hostContext,
    required this.sheetContext,
    required this.add,
  });

  final BuildContext hostContext;
  final BuildContext sheetContext;
  final Future<bool?> Function(int playlistId) add;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Add to playlist',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          Flexible(
            child: playlists.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
              error: (error, _) => Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load playlists: $error'),
              ),
              data: (list) => ListView.builder(
                shrinkWrap: true,
                itemCount: list.length,
                itemBuilder: (context, index) {
                  final playlist = list[index];
                  return ListTile(
                    leading: const Icon(Icons.queue_music),
                    title: Text(playlist.name),
                    subtitle: Text(
                      '${playlist.count} '
                      '${playlist.count == 1 ? 'song' : 'songs'}',
                    ),
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      await _addTo(hostContext, playlist.id, playlist.name);
                    },
                  );
                },
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('New playlist'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              showCreatePlaylistDialog(
                hostContext,
                onCreated: (id) async {
                  await _addTo(hostContext, id, 'playlist');
                },
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _addTo(
    BuildContext context,
    int playlistId,
    String name,
  ) async {
    final outcome = await add(playlistId);
    if (!context.mounted) return;
    final message = switch (outcome) {
      true => 'Added to $name',
      false => 'Already in $name',
      null => 'Could not add to $name',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, content: Text(message)),
      );
  }
}
