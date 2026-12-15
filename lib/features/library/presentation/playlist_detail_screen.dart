import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/library_sort.dart';
import '../../../core/platform/system_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../playback/data/play_context.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/online_playback.dart';
import '../../streaming/playlist_playback.dart';
import '../../streaming/stream_models.dart';
import '../data/library_providers.dart';
import '../data/m3u_export.dart';
import '../data/scan_roots.dart' show defaultScanRoots;
import 'tabs/songs_tab.dart';
import 'widgets/online_track_action_sheet.dart';
import 'widgets/playlist_cover.dart';
import 'widgets/playlist_dialogs.dart';
import 'widgets/selection_bar.dart';
import 'widgets/song_tile.dart';
import 'widgets/track_action_sheet.dart';

/// Playlist detail (Lark's `LocalPlaylistFragment`, Screen-Spec Â§17.1):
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
  bool _starting = false;

  /// Optimistic order while the DB write lands; null = mirror the stream.
  List<PlaylistEntry>? _arranged;

  /// Selected playlist entry IDs (not track IDs — avoids collision with the
  /// global songs-tab selectionProvider owned by MainScreen).
  final Set<int> _selectedEntryIds = {};

  /// Origin written to history for plays started on this screen; refreshed on
  /// every build (name and cover can change while the screen is open).
  PlayContext? _playContext;

  bool get _selecting => _selectedEntryIds.isNotEmpty;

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

        // A playlist's origin stays fixed while this screen is open.
        _playContext = PlayContext(
          kind: 'playlist',
          id: '${playlist.id}',
          title: playlist.name,
          thumb: playlist.coverPath ?? '',
        );

        final entriesAsync = ref.watch(
          playlistEntriesProvider(widget.playlistId),
        );
        final density = ref.watch(densityProvider);
        final palette = Theme.of(context).extension<SpotilarkPalette>();
        final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

        return entriesAsync.when(
          loading: () => Scaffold(
            appBar: AppBar(
              title: Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            body: const Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Scaffold(
            appBar: AppBar(
              title: Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            body: Center(child: Text('Failed to load: $e')),
          ),
          data: (entries) {
            final display = _displayOrder(entries);
            final playingId = ref.watch(mediaItemProvider).value?.id;
            final playing = ref.watch(isPlayingProvider);

            final header = _PlaylistHeader(
              playlist: playlist,
              accent: accent,
              onPlay: display.isEmpty || _starting
                  ? null
                  : () => unawaited(_play(display)),
              onShuffle: display.isEmpty || _starting
                  ? null
                  : () => unawaited(_play(display, shuffle: true)),
            );

            final appBar = _selecting
                ? AppBar(
                    leading: IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Clear selection',
                      onPressed: () =>
                          setState(() => _selectedEntryIds.clear()),
                    ),
                    title: Text(
                      '${_selectedEntryIds.length} selected',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    actions: [
                      IconButton(
                        tooltip: 'Select all',
                        icon: const Icon(Icons.checklist),
                        onPressed: () => _selectAll(display),
                      ),
                    ],
                  )
                : AppBar(
                    title: Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    actions: [
                      IconButton(
                        tooltip: _arranging
                            ? 'Done arranging'
                            : 'Arrange songs',
                        icon: Icon(_arranging ? Icons.check : Icons.swap_vert),
                        onPressed: () {
                          setState(() {
                            _arranging = !_arranging;
                            if (_arranging) _selectedEntryIds.clear();
                          });
                        },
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
                            case _PlaylistAction.export:
                              _exportAsM3u8(playlist);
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
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: _PlaylistAction.cover,
                            child: ListTile(
                              leading: Icon(Icons.image_outlined),
                              title: Text('Change cover'),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          const PopupMenuItem(
                            value: _PlaylistAction.rename,
                            child: ListTile(
                              leading: Icon(Icons.edit_outlined),
                              title: Text('Rename'),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          const PopupMenuItem(
                            value: _PlaylistAction.add,
                            child: ListTile(
                              leading: Icon(Icons.add),
                              title: Text('Add songs'),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          // M3U export writes plain files to the user's disk, which is
                          // meaningful only on desktop (Android has no shared "folder to
                          // write to" the user picks here, and MediaStore is not a file
                          // the user can point another player at). `Platform.isWindows`
                          // is not a constant, so this list cannot be `const`.
                          if (Platform.isWindows ||
                              Platform.isLinux ||
                              Platform.isMacOS)
                            const PopupMenuItem(
                              value: _PlaylistAction.export,
                              child: ListTile(
                                leading: Icon(Icons.file_download_outlined),
                                title: Text('Export as M3U'),
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          const PopupMenuItem(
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
                  );

            Widget body;
            if (display.isEmpty) {
              body = ListView(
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
            } else if (_arranging) {
              body = ReorderableListView.builder(
                header: header,
                buildDefaultDragHandles: false,
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 16,
                ),
                itemCount: display.length,
                onReorderItem: (oldIndex, newIndex) =>
                    _onReorder(display, oldIndex, newIndex),
                itemBuilder: (context, index) {
                  final entry = display[index];
                  return _entryTile(
                    entry,
                    key: ValueKey('arrange-${entry.id}'),
                    density: density,
                    isCurrent: _isCurrent(playingId, entry),
                    playing: playing,
                    onTap: () => unawaited(_play(display, startIndex: index)),
                    onLongPress: () {
                      // Starting selection exits arrange mode
                      setState(() {
                        _arranging = false;
                        _toggleSelection(entry.id);
                      });
                    },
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
            } else {
              body = Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.only(
                        bottom: MediaQuery.paddingOf(context).bottom + 16,
                      ),
                      children: [
                        header,
                        for (var i = 0; i < display.length; i++)
                          _entryTile(
                            display[i],
                            density: density,
                            isCurrent: _isCurrent(playingId, display[i]),
                            playing: playing,
                            onTap: _selecting
                                ? () => _toggleSelection(display[i].id)
                                : () =>
                                      unawaited(_play(display, startIndex: i)),
                            onLongPress: _selecting
                                ? () => _toggleSelection(display[i].id)
                                : () => _toggleSelection(display[i].id),
                            trailing: _selecting
                                ? Checkbox(
                                    value: _selectedEntryIds.contains(
                                      display[i].id,
                                    ),
                                    onChanged: (_) =>
                                        _toggleSelection(display[i].id),
                                  )
                                : IconButton(
                                    icon: const Icon(Icons.more_vert),
                                    onPressed: () =>
                                        _showEntryActions(display[i], display),
                                  ),
                          ),
                        // Lark reaches "Add songs" from the empty state and
                        // the toolbar menu; ours also keeps a list-end row one
                        // tap away.
                        if (!_selecting)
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
                    ),
                  ),
                  if (_selecting)
                    _SelectionBottomBar(
                      selectedEntryIds: _selectedEntryIds,
                      display: display,
                      playlistId: widget.playlistId,
                      onRemove: () => _removeSelected(display),
                      onAddToPlaylist: () => _addSelectedToPlaylist(display),
                      onInfo: () => _showSelectedInfo(display),
                      accent: accent,
                    ),
                ],
              );
            }

            return Scaffold(
              appBar: appBar,
              body: Column(
                children: [
                  if (_starting) const LinearProgressIndicator(minHeight: 2),
                  Expanded(child: body),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// One row in the mixed list. Local entries reuse [SongTile]'s library
  /// layout; online entries paint the cached thumbnail in the same square so
  /// the list never jumps between row shapes.
  Widget _entryTile(
    PlaylistEntry entry, {
    Key? key,
    required ListDensity density,
    required bool isCurrent,
    required bool playing,
    required VoidCallback onTap,
    required VoidCallback onLongPress,
    Widget? trailing,
  }) {
    final track = entry.track;
    if (track != null) {
      return SongTile.fromTrack(
        track,
        key: key,
        density: density,
        isPlaying: isCurrent,
        playing: playing,
        onTap: onTap,
        onLongPress: onLongPress,
        trailing: trailing,
      );
    }
    return SongTile(
      key: key,
      title: entry.displayTitle,
      artist: entry.displayArtist,
      durationMs: entry.displayDurationMs,
      artUrl: entry.thumbnailUrl,
      artFallbackUrl: entry.thumbnailFallbackUrl,
      density: density,
      isPlaying: isCurrent,
      playing: playing,
      online: entry.isOnline,
      onTap: onTap,
      onLongPress: onLongPress,
      trailing: trailing,
    );
  }

  bool _isCurrent(String? playingId, PlaylistEntry entry) {
    if (playingId == null) return false;
    final track = entry.track;
    if (track != null) {
      return playingId == trackSourceId(ref, track);
    }
    return playingId == 'youtube:${entry.videoId}';
  }

  void _showEntryActions(PlaylistEntry entry, List<PlaylistEntry> display) {
    final track = entry.track;
    if (track != null) {
      unawaited(
        showTrackActionSheet(
          context,
          ref,
          track,
          playlistId: widget.playlistId,
          showRemoveFromPlaylist: true,
        ),
      );
      return;
    }

    final videoId = entry.videoId;
    if (videoId == null || videoId.isEmpty) return;
    final index = display.indexWhere((e) => e.id == entry.id);

    unawaited(
      showOnlineTrackActionSheet(
        context,
        videoId: videoId,
        title: entry.displayTitle,
        uploader: entry.displayArtist,
        duration: Duration(milliseconds: entry.displayDurationMs),
        thumbnailUrl: entry.thumbnailUrl,
        onPlay: () => index < 0
            ? playOnlineVideo(ref, videoId)
            : _play(display, startIndex: index),
        playlistId: widget.playlistId,
        playlistEntryId: entry.id,
      ),
    );
  }

  /// Continuous playback for the whole list.
  ///
  /// Pure-local playlists keep using [playTracks] (one queue up front); once a
  /// playlist contains a YouTube row, [playPlaylistEntries] resolves online
  /// streams lazily as the queue advances.
  Future<void> _play(
    List<PlaylistEntry> display, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    if (_starting || display.isEmpty) return;
    setState(() => _starting = true);
    final playContext = _playContext;
    try {
      if (display.any((entry) => entry.isOnline)) {
        await playPlaylistEntries(
          ref,
          display,
          startIndex: startIndex,
          shuffle: shuffle,
          context: playContext,
        );
      } else {
        final tracks = display
            .map((entry) => entry.track)
            .whereType<Track>()
            .toList(growable: false);
        await playTracks(
          ref,
          tracks,
          startIndex: startIndex,
          shuffle: shuffle,
          context: playContext,
        );
      }
    } on StreamResolutionException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Could not start this playlist.');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, content: Text(message)),
      );
  }

  /// Keep the optimistic order only while it still describes the same set of
  /// entries; an add/remove elsewhere falls back to the stream's truth.
  List<PlaylistEntry> _displayOrder(List<PlaylistEntry> entries) {
    final arranged = _arranged;
    if (arranged == null || arranged.length != entries.length) return entries;
    final current = {for (final entry in entries) entry.id: entry};
    final ordered = <PlaylistEntry>[];
    for (final entry in arranged) {
      final fresh = current[entry.id];
      if (fresh == null) return entries;
      ordered.add(fresh);
    }
    return ordered;
  }

  void _onReorder(List<PlaylistEntry> display, int oldIndex, int newIndex) {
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
          .reorderEntries(
            widget.playlistId,
            next.map((entry) => entry.id).toList(),
          ),
    );
  }

  void _openAddSongs() {
    context.pushNamed(
      'playlist-add',
      pathParameters: {'id': '${widget.playlistId}'},
    );
  }

  /// Exports the playlist's local tracks to an `.m3u8` file the user names and
  /// places in a folder they type. Desktop only (see the menu-item guard).
  Future<void> _exportAsM3u8(PlaylistWithCount playlist) async {
    final tracks = await ref.read(
      playlistTracksProvider(widget.playlistId).future,
    );
    if (tracks.isEmpty) {
      _showMessage('Nothing to export.');
      return;
    }

    final defaultDir = await _defaultExportDirectory();
    if (!mounted) return;

    final result = await showDialog<_ExportM3uResult>(
      context: context,
      builder: (dialogContext) => _ExportM3uDialog(
        defaultDir: defaultDir,
        playlistName: playlist.name,
      ),
    );
    if (result == null || result.folder.isEmpty) return;

    try {
      final written = await exportM3u8ToFolder(
        tracks: tracks,
        directoryPath: result.folder,
        fileName: result.fileName.isEmpty
            ? '${playlist.name}.m3u8'
            : result.fileName,
        pathOf: (track) =>
            p.normalize(p.join(track.folderPath, track.fileName)),
      );
      if (!mounted) return;
      _showMessage('Exported to $written');
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not export the playlist.');
    }
  }

  /// Sensible starting folder: the known music dir, else the app documents dir.
  Future<String> _defaultExportDirectory() async {
    final roots = defaultScanRoots();
    if (roots.isNotEmpty) return roots.first.path;
    try {
      return (await getApplicationDocumentsDirectory()).path;
    } catch (_) {
      return Directory.systemTemp.path;
    }
  }

  Future<void> _chooseCover(PlaylistWithCount playlist) async {
    final path = await ref.read(fileChannelProvider).pickImageCopy();
    if (path == null) return;
    await ref
        .read(playlistControllerProvider)
        .setCover(widget.playlistId, path);
  }

  void _toggleSelection(int entryId) {
    setState(() {
      if (!_selectedEntryIds.remove(entryId)) {
        _selectedEntryIds.add(entryId);
      }
    });
  }

  void _selectAll(List<PlaylistEntry> display) {
    setState(() {
      if (_selectedEntryIds.length == display.length) {
        _selectedEntryIds.clear();
      } else {
        _selectedEntryIds.addAll(display.map((e) => e.id));
      }
    });
  }

  Future<void> _removeSelected(List<PlaylistEntry> display) async {
    final ids = _selectedEntryIds.toList(growable: false);
    if (ids.isEmpty) return;
    setState(() => _selectedEntryIds.clear());
    await ref
        .read(playlistControllerProvider)
        .removeEntries(widget.playlistId, ids);
    if (!mounted) return;
    _showMessage('Removed ${ids.length} song${ids.length == 1 ? '' : 's'}');
  }

  Future<void> _addSelectedToPlaylist(List<PlaylistEntry> display) async {
    final byId = {for (final entry in display) entry.id: entry};
    final localTrackIds = _selectedEntryIds
        .map((id) => byId[id]?.track)
        .whereType<Track>()
        .map((t) => t.id)
        .toList(growable: false);
    if (localTrackIds.isEmpty) return;
    final added = await showAddToPlaylistSheet(context, localTrackIds);
    if (!mounted) return;
    if (added) {
      setState(() => _selectedEntryIds.clear());
      _showMessage(
        'Added ${localTrackIds.length} song${localTrackIds.length == 1 ? '' : 's'} to the playlist',
      );
    }
  }

  void _showSelectedInfo(List<PlaylistEntry> display) {
    if (_selectedEntryIds.length != 1) return;
    final byId = {for (final entry in display) entry.id: entry};
    final track = byId[_selectedEntryIds.first]?.track;
    if (track != null) {
      showTrackInfoSheet(context, track);
    }
  }

  @override
  void dispose() {
    _selectedEntryIds.clear();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PlaylistDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlistId != widget.playlistId) {
      _selectedEntryIds.clear();
    }
  }
}

/// Bottom operation bar for playlist multi-select: Remove / Add to playlist / Info.
/// Visually consistent with [SelectionBar] but playlist-scoped (entry IDs, not track IDs).
class _SelectionBottomBar extends ConsumerWidget {
  const _SelectionBottomBar({
    required this.selectedEntryIds,
    required this.display,
    required this.playlistId,
    required this.onRemove,
    required this.onAddToPlaylist,
    required this.onInfo,
    required this.accent,
  });

  final Set<int> selectedEntryIds;
  final List<PlaylistEntry> display;
  final int playlistId;
  final VoidCallback onRemove;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onInfo;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A selected entry can vanish if the live stream removes it; skip stale
    // ids instead of throwing from firstWhere.
    final byId = {for (final entry in display) entry.id: entry};
    final localSelected = selectedEntryIds
        .map((id) => byId[id]?.track)
        .whereType<Track>()
        .toList(growable: false);
    final hasLocal = localSelected.isNotEmpty;
    final singleLocal =
        localSelected.length == 1 && selectedEntryIds.length == 1;

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              _BarAction(
                icon: Icons.delete_outline,
                label: 'Remove',
                color: accent,
                onTap: onRemove,
              ),
              _BarAction(
                icon: Icons.playlist_add,
                label: 'Add',
                color: accent,
                onTap: hasLocal ? onAddToPlaylist : null,
              ),
              _BarAction(
                icon: Icons.info_outline,
                label: 'Info',
                color: accent,
                onTap: singleLocal ? onInfo : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarAction extends StatelessWidget {
  const _BarAction({
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final foreground = enabled
        ? color
        : Theme.of(context).disabledColor.withValues(alpha: 0.5);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: foreground),
            const SizedBox(height: 2),
            Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: foreground),
            ),
          ],
        ),
      ),
    );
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
                fallbackThumbnailUrl: playlist.firstThumbnailUrl,
                fallbackAlbumId: playlist.firstAlbumId,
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

enum _PlaylistAction { cover, rename, add, export, delete }

/// Add-songs screen (Lark's `fragment_add_songs`, Screen-Spec Â§17.1):
/// toolbar + every library song with a tick box + the bottom "Add" button.
/// Already-member tracks may be ticked again â€” the insert dedupes, so the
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

/// Returned by [_ExportM3uDialog] once the user confirms.
class _ExportM3uResult {
  const _ExportM3uResult(this.folder, this.fileName);

  final String folder;
  final String fileName;
}

/// M3U export dialog. Both [TextEditingController]s live inside this stateful
/// widget and are disposed when the dialog unmounts — never after the
/// `showDialog` future resolves, which crashes on the exit animation.
class _ExportM3uDialog extends StatefulWidget {
  const _ExportM3uDialog({required this.defaultDir, required this.playlistName});

  final String defaultDir;
  final String playlistName;

  @override
  State<_ExportM3uDialog> createState() => _ExportM3uDialogState();
}

class _ExportM3uDialogState extends State<_ExportM3uDialog> {
  late final _nameController =
      TextEditingController(text: '${widget.playlistName}.m3u8');
  late final _folderController = TextEditingController(text: widget.defaultDir);

  @override
  void dispose() {
    _nameController.dispose();
    _folderController.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_ExportM3uResult(
        _folderController.text.trim(),
        _nameController.text.trim(),
      ));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Export as M3U'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'File name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _folderController,
            decoration: const InputDecoration(hintText: 'Folder'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Export')),
      ],
    );
  }
}
