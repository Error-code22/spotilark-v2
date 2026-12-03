import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/platform/system_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/library_providers.dart';
import '../../data/smart_playlist.dart';
import '../widgets/library_states.dart';
import '../widgets/m3u_import_sheet.dart';
import '../widgets/playlist_cover.dart';
import '../widgets/playlist_dialogs.dart';

/// Playlists tab (Lark's `MainPlaylistFragment`, Screen-Spec §3.3): the two
/// smart lists (Liked songs / Recently played), then user playlists as rows of
/// cover + title + count. Tap → detail; long-press → cover/rename/delete.
class PlaylistsTab extends ConsumerWidget {
  const PlaylistsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);

    return playlists.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Failed to load playlists: $e')),
      data: (list) {
        final palette = Theme.of(context).extension<SpotilarkPalette>();
        final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
        final likedCount = ref.watch(favoriteTracksProvider).value?.length ?? 0;
        final recentCount = ref.watch(recentTracksProvider).value?.length ?? 0;
        final continueCount = ref.watch(continueListeningCountProvider);
        final smartCount = ref.watch(smartPlaylistControllerProvider).length;

        return ListView(
          padding: EdgeInsets.only(
            top: 8,
            bottom: MediaQuery.paddingOf(context).bottom + 16,
          ),
          children: [
            if (continueCount > 0)
              _SmartRow(
                icon: Icons.play_circle_outline,
                title: 'Continue listening',
                count: continueCount,
                noun: 'item',
                accent: accent,
                onTap: () => context.pushNamed('continue'),
              ),
            _SmartRow(
              icon: Icons.favorite,
              title: 'Liked songs',
              count: likedCount,
              accent: accent,
              onTap: () => context.pushNamed('favorites'),
            ),
            _SmartRow(
              icon: Icons.history,
              title: 'Recently played',
              count: recentCount,
              accent: accent,
              onTap: () => context.pushNamed('recent'),
            ),
            _SmartRow(
              icon: Icons.filter_list,
              title: 'Smart playlists',
              count: smartCount,
              noun: 'playlist',
              accent: accent,
              onTap: () => context.pushNamed('smartPlaylists'),
            ),
            const Divider(height: 12),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                child: LibraryMessage(
                  icon: Icons.queue_music,
                  title: 'No playlists yet',
                  message: 'Tap + up top, or start one right here.',
                  buttonLabel: 'New playlist',
                  onPressed: () => showCreatePlaylistDialog(context),
                ),
              )
            else ...[
              const SizedBox(height: 4),
              for (final playlist in list)
                _PlaylistRow(
                  playlist: playlist,
                  onTap: () => _open(context, playlist),
                  onLongPress: () => _showRowSheet(context, ref, playlist),
                ),
            ],
            // Desktop only: Android's scoped storage does not let the app read
            // arbitrary .m3u files next to the music, so offering the row there
            // would promise something the platform refuses.
            if (_m3uImportSupported) ...[
              const Divider(height: 24),
              ListTile(
                leading: Icon(Icons.playlist_add, color: accent),
                title: const Text('Import M3U playlist'),
                subtitle: const Text(
                  'From .m3u or .m3u8 files in your music folders',
                ),
                onTap: () => showM3uImportSheet(context),
              ),
            ],
          ],
        );
      },
    );
  }

  void _open(BuildContext context, PlaylistWithCount playlist) {
    context.pushNamed('playlist', pathParameters: {'id': '${playlist.id}'});
  }

  /// Lark's row long-press panel — cover / rename / delete (Screen-Spec §17).
  void _showRowSheet(
    BuildContext context,
    WidgetRef ref,
    PlaylistWithCount playlist,
  ) {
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
              leading: const Icon(Icons.image_outlined),
              title: Text(
                playlist.coverPath == null ? 'Choose cover' : 'Change cover',
              ),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final path = await ref
                    .read(fileChannelProvider)
                    .pickImageCopy();
                if (path != null) {
                  await ref
                      .read(playlistControllerProvider)
                      .setCover(playlist.id, path);
                }
              },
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

class _SmartRow extends StatelessWidget {
  const _SmartRow({
    required this.icon,
    required this.title,
    required this.count,
    required this.accent,
    required this.onTap,
    this.noun = 'song',
  });

  final IconData icon;
  final String title;
  final int count;
  final Color accent;
  final VoidCallback onTap;
  final String noun;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: accent),
      ),
      title: Text(title),
      subtitle: Text(
        '$count ${count == 1 ? noun : '${noun}s'}',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).extension<SpotilarkPalette>()?.contentWeak,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({
    required this.playlist,
    required this.onTap,
    required this.onLongPress,
  });

  final PlaylistWithCount playlist;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: PlaylistCover(coverPath: playlist.coverPath, size: 48),
      title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${playlist.count} ${playlist.count == 1 ? 'song' : 'songs'}',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).extension<SpotilarkPalette>()?.contentWeak,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// `.m3u` files are plain files; Android's scoped storage would need a document
/// picker we do not ship, so the row stays on desktop.
bool get _m3uImportSupported =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;
