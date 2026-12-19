import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/platform/system_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/lark_tokens.dart';
import '../../data/library_providers.dart';
import '../../data/online_favorites.dart';
import '../../data/smart_playlist.dart';
import '../widgets/library_card.dart';
import '../widgets/library_states.dart';
import '../widgets/m3u_import_sheet.dart';
import '../widgets/playlist_cover.dart';
import '../widgets/playlist_dialogs.dart';

/// Playlists tab (Lark's `MainPlaylistFragment`, Screen-Spec §3.3): the four
/// smart filters as chips at the top, then user playlists as a responsive card
/// grid. Tap → detail; long-press → cover/rename/delete.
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
        final likedCount =
            (ref.watch(favoriteTracksProvider).value?.length ?? 0) +
            ref.watch(onlineFavoritesProvider).length;
        final recentCount = ref.watch(recentTracksProvider).value?.length ?? 0;
        final continueCount = ref.watch(continueListeningCountProvider);
        final smartCount = ref.watch(smartPlaylistControllerProvider).length;

        return CustomScrollView(
          slivers: [
            // Top smart-filter chips row.
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  LarkTokens.pagePadding,
                  8,
                  LarkTokens.pagePadding,
                  12,
                ),
                child: _SmartChips(
                  continueCount: continueCount,
                  likedCount: likedCount,
                  recentCount: recentCount,
                  smartCount: smartCount,
                ),
              ),
            ),
            // User playlists grid (or empty state).
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LarkTokens.pagePadding,
                ),
                child: _PlaylistsGrid(
                  playlists: list,
                  onOpen: _open,
                  onLongPress: _showRowSheet,
                ),
              ),
            ),
            // Divider before empty-state message / desktop import row.
            const SliverToBoxAdapter(child: Divider(height: 12)),
            // Empty state or nothing (grid already rendered above).
            if (list.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                  child: LibraryMessage(
                    icon: Icons.queue_music,
                    title: 'No playlists yet',
                    message: 'Tap + up top, or start one right here.',
                    buttonLabel: 'New playlist',
                    onPressed: () => showCreatePlaylistDialog(context),
                  ),
                ),
              ),
            // Desktop only: Import M3U playlist.
            if (_m3uImportSupported)
              SliverToBoxAdapter(
                child: Column(
                  children: [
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
                ),
              ),
            // Bottom padding for mini-player / nav bar.
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 16,
              ),
              sliver: const SliverToBoxAdapter(child: SizedBox.shrink()),
            ),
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

/// Horizontally scrollable row of smart-filter chips.
class _SmartChips extends StatelessWidget {
  const _SmartChips({
    required this.continueCount,
    required this.likedCount,
    required this.recentCount,
    required this.smartCount,
  });

  final int continueCount;
  final int likedCount;
  final int recentCount;
  final int smartCount;

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[];

    if (continueCount > 0) {
      chips.add(
        LibraryChip(
          icon: Icons.play_circle_outline,
          label: 'Continue listening',
          count: continueCount.toString(),
          onTap: () => context.pushNamed('continue'),
        ),
      );
    }

    chips.addAll([
      LibraryChip(
        icon: Icons.favorite,
        label: 'Liked songs',
        count: likedCount.toString(),
        onTap: () => context.pushNamed('favorites'),
      ),
      LibraryChip(
        icon: Icons.history,
        label: 'Recently played',
        count: recentCount.toString(),
        onTap: () => context.pushNamed('recent'),
      ),
      LibraryChip(
        icon: Icons.filter_list,
        label: 'Smart playlists',
        count: smartCount.toString(),
        onTap: () => context.pushNamed('smartPlaylists'),
      ),
    ]);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (int i = 0; i < chips.length; i++) ...[
            chips[i],
            if (i != chips.length - 1) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// Responsive card grid for user playlists.
class _PlaylistsGrid extends ConsumerWidget {
  const _PlaylistsGrid({
    required this.playlists,
    required this.onOpen,
    required this.onLongPress,
  });

  final List<PlaylistWithCount> playlists;
  final void Function(BuildContext, PlaylistWithCount) onOpen;
  final void Function(BuildContext, WidgetRef, PlaylistWithCount) onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (playlists.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final usable = constraints.maxWidth;
        final columns = (usable / 180).floor().clamp(2, 4);
        final gap = 12.0;
        final tileWidth = (usable - gap * (columns - 1)) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: 16,
          children: [
            for (final playlist in playlists)
              _PlaylistCard(
                playlist: playlist,
                tileWidth: tileWidth,
                onTap: () => onOpen(context, playlist),
                onLongPress: () => onLongPress(context, ref, playlist),
              ),
          ],
        );
      },
    );
  }
}

/// Internal card widget that captures the long-press callback with ref.
class _PlaylistCard extends ConsumerWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.tileWidth,
    required this.onTap,
    required this.onLongPress,
  });

  final PlaylistWithCount playlist;
  final double tileWidth;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subtitle =
        '${playlist.count} ${playlist.count == 1 ? 'song' : 'songs'}';

    return SizedBox(
      width: tileWidth,
      child: LibraryCard(
        cover: PlaylistCover(
          coverPath: playlist.coverPath,
          size: tileWidth,
          // The card clips its own 18dp corners; a square cover bleeds to the
          // top edge like the video cards.
          borderRadius: 0,
          fallbackThumbnailUrl: playlist.firstThumbnailUrl,
          fallbackAlbumId: playlist.firstAlbumId,
        ),
        title: playlist.name,
        subtitle: subtitle,
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

/// `.m3u` files are plain files; Android's scoped storage would need a document
/// picker we do not ship, so the row stays on desktop.
bool get _m3uImportSupported =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;
