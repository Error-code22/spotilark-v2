import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';
import '../../../playback/data/playback_providers.dart';
import '../../data/library_providers.dart';
import 'album_art.dart';
import 'playlist_dialogs.dart';

/// The per-track action panel (Lark's `dialog_ope_panel`).
///
/// Every song surface uses this one sheet, so actions can never drift between
/// the library, search, group screens, playlists and smart lists. Actions are
/// real v1 features: play now / next / queue, like, add to playlist, media
/// info, go-to album/artist/folder, remove from playlist and hide.
Future<void> showTrackActionSheet(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  int? playlistId,
  bool showRemoveFromPlaylist = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => _TrackActionSheet(
      hostContext: context,
      initialTrack: track,
      playlistId: playlistId,
      showRemoveFromPlaylist: showRemoveFromPlaylist,
    ),
  );
}

class _TrackActionSheet extends ConsumerStatefulWidget {
  const _TrackActionSheet({
    required this.hostContext,
    required this.initialTrack,
    this.playlistId,
    this.showRemoveFromPlaylist = false,
  });

  /// The screen that opened the sheet. Closing the sheet unmounts its own
  /// context, so follow-up dialogs/snacks/navigation must use this one.
  final BuildContext hostContext;
  final Track initialTrack;
  final int? playlistId;
  final bool showRemoveFromPlaylist;

  @override
  ConsumerState<_TrackActionSheet> createState() => _TrackActionSheetState();
}

class _TrackActionSheetState extends ConsumerState<_TrackActionSheet> {
  late bool _liked = widget.initialTrack.isFavorite;

  BuildContext get hostContext => widget.hostContext;
  Track get track => widget.initialTrack;
  int? get playlistId => widget.playlistId;
  bool get showRemoveFromPlaylist => widget.showRemoveFromPlaylist;

  Future<void> _toggleFavorite() async {
    final next = !_liked;
    setState(() => _liked = next);
    try {
      await ref
          .read(libraryRepositoryProvider)
          .setTrackFavorite(track.id, favorite: next);
    } catch (e) {
      if (!mounted) return;
      setState(() => _liked = !next);
      _snack(context, 'Could not update Liked: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final liked = _liked;

    void close() => Navigator.of(context).maybePop();

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: AlbumArt(albumId: track.albumId, size: 48),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  if (track.artist.isNotEmpty) track.artist,
                  if (track.durationMs > 0) formatDurationMs(track.durationMs),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                icon: Icon(
                  liked ? Icons.favorite : Icons.favorite_border,
                  color: liked ? accent : null,
                ),
                onPressed: _toggleFavorite,
              ),
            ),
            const Divider(height: 1),

            _Action(
              icon: Icons.play_arrow,
              label: 'Play now',
              onTap: () {
                close();
                playTrackNow(ref, track);
              },
            ),
            _Action(
              icon: Icons.playlist_play,
              label: 'Play next',
              onTap: () {
                final host = hostContext;
                close();
                playNextTrack(ref, track).then((_) {
                  if (host.mounted) {
                    _snack(host, 'Playing next: ${track.title}');
                  }
                });
              },
            ),
            _Action(
              icon: Icons.add_to_queue,
              label: 'Add to queue',
              onTap: () {
                final host = hostContext;
                close();
                addTrackToQueue(ref, track).then((_) {
                  if (host.mounted) {
                    _snack(host, 'Added to queue');
                  }
                });
              },
            ),
            _Action(
              icon: liked ? Icons.favorite : Icons.favorite_border,
              label: liked ? 'Remove from Liked' : 'Add to Liked',
              onTap: _toggleFavorite,
            ),
            _Action(
              icon: Icons.playlist_add,
              label: 'Add to playlist',
              onTap: () {
                close();
                _showPlaylistPicker(hostContext, ref, track);
              },
            ),
            if (showRemoveFromPlaylist && playlistId != null)
              _Action(
                icon: Icons.remove_circle_outline,
                label: 'Remove from playlist',
                destructive: true,
                onTap: () {
                  close();
                  ref
                      .read(playlistControllerProvider)
                      .removeTrack(playlistId!, track.id);
                },
              ),
            const Divider(height: 1),
            _Action(
              icon: Icons.info_outline,
              label: 'Media info',
              onTap: () {
                close();
                hostContext.pushNamed(
                  'media-info',
                  pathParameters: {'id': '${track.id}'},
                );
              },
            ),
            if (!track.isVideo)
              _Action(
                icon: Icons.notifications_active_outlined,
                label: 'Set as ringtone',
                onTap: () async {
                  final host = hostContext;
                  final channel = ref.read(mediaStoreChannelProvider);
                  close();
                  try {
                    final status = await channel.setRingtone(track.id);
                    if (!host.mounted) return;
                    _snack(host, switch (status) {
                      'ok' => 'Set as the default ringtone',
                      'permission' =>
                        'Allow Modify system settings, then try again',
                      _ => 'Android could not find this song',
                    });
                  } catch (e) {
                    if (host.mounted) {
                      _snack(host, 'Could not set the ringtone: $e');
                    }
                  }
                },
              ),
            if (track.album.isNotEmpty)
              _Action(
                icon: Icons.album_outlined,
                label: 'Go to album',
                onTap: () {
                  close();
                  hostContext.pushNamed('album', extra: track.album);
                },
              ),
            if (track.artist.isNotEmpty)
              _Action(
                icon: Icons.person_outline,
                label: 'Go to artist',
                onTap: () {
                  close();
                  hostContext.pushNamed('artist', extra: track.artist);
                },
              ),
            if (track.folderPath.isNotEmpty)
              _Action(
                icon: Icons.folder_outlined,
                label: 'Go to folder',
                onTap: () {
                  close();
                  hostContext.pushNamed('folder', extra: track.folderPath);
                },
              ),
            const Divider(height: 1),
            _Action(
              icon: Icons.visibility_off_outlined,
              label: 'Remove from library',
              destructive: true,
              onTap: () async {
                await _confirmHide(hostContext, ref, track);
                if (hostContext.mounted) close();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)),
    );
}

Future<void> _confirmHide(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Remove from library?'),
      content: Text(
        '"${track.title}" will be hidden from Spotilark. '
        'Nothing on your device is changed, and you can restore it from '
        'Settings → Removed songs.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  await ref.read(libraryRepositoryProvider).setTracksHidden([
    track.id,
  ], hidden: true);
  messenger?.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      content: const Text('Removed from library'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => ref.read(libraryRepositoryProvider).setTracksHidden([
          track.id,
        ], hidden: false),
      ),
    ),
  );
}

Future<void> _showPlaylistPicker(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final playlists = ref.read(playlistsProvider).value ?? const [];
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Add to playlist',
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: playlists.length,
              itemBuilder: (context, index) {
                final playlist = playlists[index];
                return ListTile(
                  leading: const Icon(Icons.queue_music),
                  title: Text(playlist.name),
                  subtitle: Text(
                    '${playlist.count} '
                    '${playlist.count == 1 ? 'song' : 'songs'}',
                  ),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    await ref.read(playlistControllerProvider).addTracks(
                      playlist.id,
                      [track.id],
                    );
                    if (context.mounted) {
                      _snack(context, 'Added to ${playlist.name}');
                    }
                  },
                );
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('New playlist'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              showCreatePlaylistDialog(
                context,
                onCreated: (id) async {
                  await ref.read(playlistControllerProvider).addTracks(id, [
                    track.id,
                  ]);
                  if (context.mounted) _snack(context, 'Added to playlist');
                },
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurface;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(label, style: TextStyle(color: color)),
      onTap: onTap,
    );
  }
}
