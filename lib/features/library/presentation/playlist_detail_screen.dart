import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/audio/audio_handler.dart';
import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../playback/data/playback_providers.dart';
import '../data/library_providers.dart';
import 'tabs/songs_tab.dart';
import 'widgets/album_art.dart';
import 'widgets/playlist_dialogs.dart';
import 'widgets/song_tile.dart';

/// Playlist detail (Lark's `LocalPlaylistFragment`, Screen-Spec §17.1):
/// app bar = back + name + more menu (Rename / Add songs / Delete), then
/// the header card (cover + name + count + Play all + Shuffle — the
/// `*_header_playlist` variants) and the members as SongTiles.
///
/// Deferred to a later pass (M8 design doc): the sort icon (manual arrange
/// = reorder UI) and manage/multi-select (M8c).
class PlaylistDetailScreen extends ConsumerWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  final int playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);

    return playlists.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('Failed to load: $e')),
      ),
      data: (list) {
        PlaylistWithCount? found;
        for (final p in list) {
          if (p.id == playlistId) {
            found = p;
            break;
          }
        }
        // Deleted from the tab underneath us, or a hand-typed deep link.
        if (found == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Playlist not found')),
          );
        }
        final playlist = found;

        final tracksAsync = ref.watch(playlistTracksProvider(playlistId));
        final density = ref.watch(densityProvider);
        final palette = Theme.of(context).extension<SpotilarkPalette>();
        final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              PopupMenuButton<_PlaylistAction>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert),
                onSelected: (action) {
                  switch (action) {
                    case _PlaylistAction.rename:
                      showRenamePlaylistDialog(
                        context,
                        playlistId: playlistId,
                        currentName: playlist.name,
                      );
                    case _PlaylistAction.add:
                      _openAddSongs(context);
                    case _PlaylistAction.delete:
                      showDeletePlaylistDialog(
                        context,
                        playlistId: playlistId,
                        name: playlist.name,
                        // The row is gone — don't strand a "not found" screen
                        // on the stack.
                        onDeleted: () {
                          if (context.mounted) context.pop();
                        },
                      );
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _PlaylistAction.rename,
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Rename'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: _PlaylistAction.add,
                    child: ListTile(
                      leading: Icon(Icons.add),
                      title: Text('Add songs'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: _PlaylistAction.delete,
                    child: ListTile(
                      leading: Icon(Icons.delete_outline),
                      title: Text('Delete playlist'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: tracksAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Failed to load: $e')),
            data: (tracks) {
              final nowPlaying = ref.watch(mediaItemProvider).value;
              final playing = ref.watch(isPlayingProvider);

              return ListView(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 16,
                ),
                children: [
                  // Header card — the `*_header_playlist` shape: cover +
                  // title + count, then Play all / Shuffle.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.queue_music,
                            size: 36,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                playlist.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${playlist.count} '
                                '${playlist.count == 1 ? 'song' : 'songs'}',
                                style: Theme.of(
                                  context,
                                ).textTheme.bodyMedium?.copyWith(color: accent),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.black,
                            ),
                            onPressed: tracks.isEmpty
                                ? null
                                : () => playTracks(ref, tracks),
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('Play all'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: tracks.isEmpty
                                ? null
                                : () => playTracks(ref, tracks, shuffle: true),
                            icon: const Icon(Icons.shuffle),
                            label: const Text('Shuffle'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (tracks.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        children: [
                          Icon(Icons.queue_music, size: 48, color: accent),
                          const SizedBox(height: 16),
                          Text(
                            'No songs in this playlist yet.',
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.black,
                            ),
                            onPressed: () => _openAddSongs(context),
                            child: const Text('Add songs'),
                          ),
                        ],
                      ),
                    ),
                  for (var i = 0; i < tracks.length; i++)
                    SongTile.fromTrack(
                      tracks[i],
                      density: density,
                      isPlaying:
                          nowPlaying != null &&
                          nowPlaying.id ==
                              PlaybackHandler.sourceForTrackId(
                                tracks[i].id,
                              ).toString(),
                      playing: playing,
                      onTap: () => playTracks(ref, tracks, startIndex: i),
                      onLongPress: () =>
                          _showTrackSheet(context, ref, tracks[i]),
                    ),
                  // Lark reaches "Add songs" from the empty state and the
                  // toolbar menu; ours also gets a list-end row so it's one
                  // tap away with a full playlist.
                  if (tracks.isNotEmpty)
                    ListTile(
                      leading: Container(
                        width: density.artSize,
                        height: density.artSize,
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.add, color: accent),
                      ),
                      title: const Text('Add songs'),
                      onTap: () => _openAddSongs(context),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  void _openAddSongs(BuildContext context) {
    context.pushNamed('playlist-add', pathParameters: {'id': '$playlistId'});
  }

  /// Lark's `dialog_ope_panel` (cover + title + action rows) — v1 offers the
  /// one action that applies to a member row: remove.
  void _showTrackSheet(BuildContext context, WidgetRef ref, Track track) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: AlbumArt(albumId: track.albumId, size: 40),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: track.artist.isEmpty
                  ? null
                  : Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
            ListTile(
              leading: Icon(
                Icons.remove_circle_outline,
                color: Theme.of(sheetContext).colorScheme.error,
              ),
              title: const Text('Remove from playlist'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                ref
                    .read(playlistControllerProvider)
                    .removeTrack(playlistId, track.id);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

enum _PlaylistAction { rename, add, delete }

/// Add-songs screen (Lark's `fragment_add_songs`, Screen-Spec §17.1):
/// toolbar + every library song with a tick box + the bottom "Add" button.
/// Already-member tracks may be ticked again — the insert dedupes, so the
/// worst case is a no-op (Lark behaves the same).
class PlaylistAddSongsScreen extends ConsumerStatefulWidget {
  const PlaylistAddSongsScreen({super.key, required this.playlistId});

  final int playlistId;

  @override
  ConsumerState<PlaylistAddSongsScreen> createState() =>
      _PlaylistAddSongsScreenState();
}

class _PlaylistAddSongsScreenState
    extends ConsumerState<PlaylistAddSongsScreen> {
  final Set<int> _selected = {};
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final playlists = ref.watch(playlistsProvider);
    final tracks = ref.watch(sortedTracksProvider);
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

    // The playlist must still exist (deep link / deleted meanwhile).
    final exists =
        playlists.value?.any((p) => p.id == widget.playlistId) ?? false;
    if (playlists.hasValue && !exists) {
      return Scaffold(
        appBar: AppBar(title: const Text('Add songs')),
        body: const Center(child: Text('Playlist not found')),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Add songs')),
      body: tracks.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('No songs in the library yet.'));
          }

          return ListView.builder(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: list.length,
            itemBuilder: (context, index) {
              final track = list[index];
              final checked = _selected.contains(track.id);

              return SongTile.fromTrack(
                track,
                trailing: Checkbox(
                  value: checked,
                  activeColor: accent,
                  onChanged: (_) => _toggle(track.id),
                ),
                onTap: () => _toggle(track.id),
              );
            },
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        minimum: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          8 + MediaQuery.paddingOf(context).bottom,
        ),
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: Colors.black,
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: (_selected.isEmpty || _busy) ? null : _add,
          child: Text(_selected.isEmpty ? 'Add' : 'Add ${_selected.length}'),
        ),
      ),
    );
  }

  void _toggle(int trackId) {
    setState(() {
      if (!_selected.remove(trackId)) _selected.add(trackId);
    });
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);

    await ref
        .read(playlistControllerProvider)
        .addTracks(widget.playlistId, _selected.toList());

    if (!mounted) return;
    Navigator.of(context).pop();
  }
}
