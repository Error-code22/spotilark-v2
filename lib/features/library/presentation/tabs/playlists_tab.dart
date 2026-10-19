import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/library_providers.dart';
import '../widgets/library_states.dart';
import '../widgets/playlist_dialogs.dart';

/// Playlists tab (Lark's `MainPlaylistFragment`, Screen-Spec §3.3): rows of
/// cover + title + count (`item_save_playlist`), tap → detail (§17.1),
/// long-press → rename/delete sheet, `+` in the head view opens the create
/// dialog (§17.2).
///
/// Lark also lists "Recent played" and "Favorites (Liked)" here — those
/// need the favorites schema and land with a later pass (M8 design doc).
class PlaylistsTab extends ConsumerWidget {
  const PlaylistsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);

    return playlists.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Failed to load playlists: $e')),
      data: (list) {
        if (list.isEmpty) {
          return LibraryMessage(
            icon: Icons.queue_music,
            title: 'No playlists yet',
            message: 'Tap + up top, or start one right here.',
            buttonLabel: 'New playlist',
            onPressed: () => showCreatePlaylistDialog(context),
          );
        }

        final palette = Theme.of(context).extension<SpotilarkPalette>();
        final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

        return ListView.builder(
          padding: EdgeInsets.only(
            top: 8,
            bottom: MediaQuery.paddingOf(context).bottom + 16,
          ),
          itemCount: list.length,
          itemBuilder: (context, index) {
            final playlist = list[index];

            return ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 2,
              ),
              // Lark's `iv_cover` for playlists is the first member's art;
              // v1 shows a stable placeholder tile (dynamic covers deferred).
              leading: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.queue_music, color: accent),
              ),
              title: Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${playlist.count} '
                '${playlist.count == 1 ? 'song' : 'songs'}',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: palette?.contentWeak),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(context, playlist),
              onLongPress: () => _showRowSheet(context, playlist),
            );
          },
        );
      },
    );
  }

  void _open(BuildContext context, PlaylistWithCount playlist) {
    context.pushNamed('playlist', pathParameters: {'id': '${playlist.id}'});
  }

  /// Lark's row long-press panel — rename / delete (Screen-Spec §17).
  void _showRowSheet(BuildContext context, PlaylistWithCount playlist) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                showRenamePlaylistDialog(
                  context,
                  playlistId: playlist.id,
                  currentName: playlist.name,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete playlist'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                showDeletePlaylistDialog(
                  context,
                  playlistId: playlist.id,
                  name: playlist.name,
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
