import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/audio/audio_handler.dart';
import '../../../core/db/app_database.dart';
import '../../../core/platform/system_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../playback/data/playback_providers.dart';
import '../data/library_providers.dart';
import 'tabs/songs_tab.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/playlist_dialogs.dart';
import 'widgets/song_tile.dart';
import 'widgets/track_action_sheet.dart';

/// Playlist detail (Lark's `LocalPlaylistFragment`, Screen-Spec §17.1):
/// app bar = back + name + arrange/more menu, then the header card (cover +
/// name + count + Play all + Shuffle) and the members as SongTiles.
///
/// v7 adds manual arrange (drag handle mode) and a user-chosen cover.
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  final int playlistId;

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  bool _arranging = false;

  /// Optimistic order while the DB write lands; null = mirror the stream.
  List<Track>? _arranged;

  @override
  Widget build(BuildContext context) {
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
          if (p.id == widget.playlistId) {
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

        final tracksAsync = ref.watch(
          playlistTracksProvider(widget.playlistId),
        );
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
              IconButton(
                tooltip: _arranging ? 'Done arranging' : 'Arrange songs',
                icon: Icon(_arranging ? Icons.check : Icons.swap_vert),
                onPressed: () => setState(() => _arranging = !_arranging),
              ),
              PopupMenuButton<_PlaylistAction>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert),
                onSelected: (action) {
                  switch (action) {
                    case _PlaylistAction.cover:
                      _chooseCover(playlist);
                    case _PlaylistAction.rename:
                      showRenamePlaylistDialog(
                        context,
                        playlistId: widget.playlistId,
                        currentName: playlist.name,
                      );
                    case _PlaylistAction.add:
                      _openAddSongs();
                    case _PlaylistAction.delete:
                      showDeletePlaylistDialog(
                        context,
                        playlistId: widget.playlistId,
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
                    value: _PlaylistAction.cover,
                    child: ListTile(
                      leading: Icon(Icons.image_outlined),
                      title: Text('Change cover'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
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
              final display = _displayOrder(tracks);
              final nowPlaying = ref.watch(mediaItemProvider).value;
              final playing = ref.watch(isPlayingProvider);

              final header = _PlaylistHeader(
                playlist: playlist,
                accent: accent,
                onPlay: display.isEmpty ? null : () => playTracks(ref, display),
                onShuffle: display.isEmpty
                    ? null
                    : () => playTracks(ref, display, shuffle: true),
              );

              if (display.isEmpty) {
                return ListView(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom + 16,
                  ),
                  children: [
                    header,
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
                            onPressed: _openAddSongs,
                            child: const Text('Add songs'),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }

              if (_arranging) {
                return ReorderableListView.builder(
                  header: header,
                  buildDefaultDragHandles: false,
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom + 16,
                  ),
                  itemCount: display.length,
                  onReorderItem: (oldIndex, newIndex) =>
                      _onReorder(display, oldIndex, newIndex),
                  itemBuilder: (context, index) {
                    final track = display[index];
                    final isCurrent =
                        nowPlaying != null &&
                        nowPlaying.id ==
                            PlaybackHandler.sourceForTrackId(
                              track.id,
                            ).toString();
                    return SongTile.fromTrack(
                      track,
                      key: ValueKey('arrange-${track.id}'),
                      density: density,
                      isPlaying: isCurrent,
                      playing: playing,
                      onTap: () => playTracks(ref, display, startIndex: index),
                      trailing: ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                    );
                  },
                );
              }

              return ListView(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 16,
                ),
                children: [
                  header,
                  for (var i = 0; i < display.length; i++)
                    SongTile.fromTrack(
                      display[i],
                      density: density,
                      isPlaying:
                          nowPlaying != null &&
                          nowPlaying.id ==
                              PlaybackHandler.sourceForTrackId(
                                display[i].id,
                              ).toString(),
                      playing: playing,
                      onTap: () => playTracks(ref, display, startIndex: i),
                      onLongPress: () => showTrackActionSheet(
                        context,
                        ref,
                        display[i],
                        playlistId: widget.playlistId,
                        showRemoveFromPlaylist: true,
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.more_vert),
                        onPressed: () => showTrackActionSheet(
                          context,
                          ref,
                          display[i],
                          playlistId: widget.playlistId,
                          showRemoveFromPlaylist: true,
                        ),
                      ),
                    ),
                  // Lark reaches "Add songs" from the empty state and the
                  // toolbar menu; ours also keeps a list-end row one tap away.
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
                    onTap: _openAddSongs,
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  /// Keep the optimistic order only while it still describes the same set of
  /// tracks; an add/remove elsewhere falls back to the stream's truth.
  List<Track> _displayOrder(List<Track> tracks) {
    final arranged = _arranged;
    if (arranged == null) return tracks;
    if (arranged.length != tracks.length) return tracks;
    final ids = tracks.map((t) => t.id).toSet();
    if (!arranged.every((t) => ids.contains(t.id))) return tracks;
    return arranged;
  }

  void _onReorder(List<Track> display, int oldIndex, int newIndex) {
    // `onReorderItem` already compensates for the removed row.
    final target = newIndex;
    if (target == oldIndex) return;
    final next = [...display];
    final moved = next.removeAt(oldIndex);
    next.insert(target, moved);
    setState(() => _arranged = next);
    unawaited(
      ref
          .read(playlistControllerProvider)
          .reorder(widget.playlistId, next.map((t) => t.id).toList()),
    );
  }

  void _openAddSongs() {
    context.pushNamed(
      'playlist-add',
      pathParameters: {'id': '${widget.playlistId}'},
    );
  }

  Future<void> _chooseCover(PlaylistWithCount playlist) async {
    final path = await ref.read(fileChannelProvider).pickImageCopy();
    if (path == null) return;
    await ref
        .read(playlistControllerProvider)
        .setCover(widget.playlistId, path);
  }
}

class _PlaylistHeader extends StatelessWidget {
  const _PlaylistHeader({
    required this.playlist,
    required this.accent,
    required this.onPlay,
    required this.onShuffle,
  });

  final PlaylistWithCount playlist;
  final Color accent;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              PlaylistCover(
                coverPath: playlist.coverPath,
                size: 72,
                borderRadius: 12,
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
                  onPressed: onPlay,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Play all'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: onShuffle,
                  icon: const Icon(Icons.shuffle),
                  label: const Text('Shuffle'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _PlaylistAction { cover, rename, add, delete }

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
