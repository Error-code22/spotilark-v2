import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/app_toast.dart';
import '../../../../core/utils/format.dart';
import '../../data/library_providers.dart';
import '../../data/selection_providers.dart';
import 'playlist_dialogs.dart';

/// Bottom operation bar for §17.3 multi-select: Add to playlist / Like /
/// Delete / Info (Lark's Share · Delete · Add to playlist · Ringtone · Info,
/// trimmed to what v1 can honestly do — multi-select Share is deferred, and
/// Ringtone lives on the single-track action sheet).
///
/// Delete = user-hide (`isUserHidden`), never a MediaStore mutation. The
/// scanner can't resurrect it (schema v6 keeps the two flags apart), and
/// Settings carries a "Removed songs → Restore" row for anything the undo
/// snackbar misses.
class SelectionBar extends ConsumerWidget {
  const SelectionBar({super.key, required this.tracks});

  /// The visible list; the bar filters it by the current selection so callers
  /// can't pass a stale hand-built subset.
  final List<Track> tracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(selectionProvider);
    final selected = tracks
        .where((t) => selection.contains(t.id))
        .toList(growable: false);
    final enabled = selected.isNotEmpty;

    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      elevation: 8,
      child: SizedBox(
        height: 60,
        child: Row(
          children: [
            _BarAction(
              icon: Icons.playlist_add,
              label: 'Add',
              color: accent,
              onTap: enabled ? () => _addToPlaylist(context, ref) : null,
            ),
            _BarAction(
              icon: selected.every((t) => t.isFavorite)
                  ? Icons.favorite
                  : Icons.favorite_border,
              label: selected.every((t) => t.isFavorite) ? 'Unlike' : 'Like',
              color: accent,
              onTap: enabled ? () => _like(context, ref, selected) : null,
            ),
            _BarAction(
              icon: Icons.delete_outline,
              label: 'Delete',
              color: accent,
              onTap: enabled ? () => _delete(context, ref, selected) : null,
            ),
            _BarAction(
              icon: Icons.info_outline,
              label: 'Info',
              color: accent,
              // Lark's info panel is a single-item view.
              onTap: selected.length == 1
                  ? () => showTrackInfoSheet(context, selected.single)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addToPlaylist(BuildContext context, WidgetRef ref) async {
    final selection = ref.read(selectionProvider).toList(growable: false);
    // Capture everything before awaiting: the bar is unmounted as soon as
    // the selection clears, and `ref`/context are unsafe after that.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final selectionController = ref.read(selectionProvider.notifier);
    final added = await showAddToPlaylistSheet(context, selection);
    if (!added) return;
    selectionController.clear();
    showPillToastCaptured(
      container: container,
      messenger: messenger,
      text:
          'Added ${selection.length} '
          '${selection.length == 1 ? 'song' : 'songs'} to the playlist',
    );
  }

  Future<void> _like(
    BuildContext context,
    WidgetRef ref,
    List<Track> selected,
  ) async {
    final ids = selected.map((t) => t.id).toList(growable: false);
    final favorite = !selected.every((t) => t.isFavorite);
    final repo = ref.read(libraryRepositoryProvider);
    final selectionController = ref.read(selectionProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    selectionController.clear();
    await repo.setTracksFavorite(ids, favorite: favorite);
    showPillToastCaptured(
      container: container,
      messenger: messenger,
      text: favorite
          ? '${ids.length} ${ids.length == 1 ? 'song' : 'songs'} added to Liked'
          : '${ids.length} ${ids.length == 1 ? 'song' : 'songs'} removed from Liked',
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    List<Track> selected,
  ) async {
    final ids = selected.map((t) => t.id).toList(growable: false);
    // Capture everything the toast will touch. The Undo action outlives this
    // widget (the bar unmounts when the selection clears), and a `ref` read
    // from an unmounted Consumer throws (S18 "ref after dispose").
    final repo = ref.read(libraryRepositoryProvider);
    final selectionController = ref.read(selectionProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    selectionController.clear();
    try {
      await repo.setTracksHidden(ids);
    } catch (_) {
      return; // stream is still truth; nothing vanished
    }
    // Delete needs an Undo action — delivered by the top pill toast.
    showPillToastCaptured(
      container: container,
      messenger: messenger,
      text: '${ids.length} ${ids.length == 1 ? 'song' : 'songs'} removed',
      actionLabel: 'Undo',
      onAction: () => repo.setTracksHidden(ids, hidden: false),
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

// ── Add to playlist (§17.3 batch action) ────────────────────────────────────

/// Returns true when the tracks landed in a playlist (the caller clears the
/// selection and confirms); false on cancel.
Future<bool> showAddToPlaylistSheet(
  BuildContext context,
  List<int> trackIds,
) async {
  final added = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _AddToPlaylistSheet(trackIds: trackIds),
  );
  return added ?? false;
}

class _AddToPlaylistSheet extends ConsumerWidget {
  const _AddToPlaylistSheet({required this.trackIds});

  final List<int> trackIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);
    final count = trackIds.length;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add to playlist',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '$count ${count == 1 ? 'song' : 'songs'}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.add)),
              title: const Text('New playlist'),
              onTap: () => _createAndAdd(context, ref),
            ),
            const Divider(height: 1),
            Flexible(
              child: playlists.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(child: Text('Could not load playlists: $e')),
                ),
                data: (list) {
                  if (list.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('No playlists yet — create one above.'),
                      ),
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: list.length,
                    itemBuilder: (context, index) {
                      final playlist = list[index];
                      return ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.queue_music),
                        ),
                        title: Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${playlist.count} '
                          '${playlist.count == 1 ? 'song' : 'songs'}',
                        ),
                        onTap: () => _add(context, ref, playlist.id),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref, int playlistId) async {
    await ref.read(playlistControllerProvider).addTracks(playlistId, trackIds);
    if (context.mounted) Navigator.of(context).pop(true);
  }

  Future<void> _createAndAdd(BuildContext context, WidgetRef ref) async {
    int? created;
    await showCreatePlaylistDialog(context, onCreated: (id) => created = id);
    if (created == null) return;
    await ref.read(playlistControllerProvider).addTracks(created!, trackIds);
    if (context.mounted) Navigator.of(context).pop(true);
  }
}

// ── Track info (Lark's `dialog_ope_panel` info rows) ────────────────────────

Future<void> showTrackInfoSheet(BuildContext context, Track track) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final duration = formatDurationMs(track.durationMs);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                track.artist.isEmpty ? 'Unknown artist' : track.artist,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).hintColor,
                ),
              ),
              const SizedBox(height: 16),
              _InfoRow('Album', track.album.isEmpty ? '—' : track.album),
              if (duration.isNotEmpty) _InfoRow('Duration', duration),
              if (track.year != null) _InfoRow('Year', '${track.year}'),
              if (track.trackNumber != null)
                _InfoRow('Track', '${track.trackNumber}'),
              if ((track.genre ?? '').isNotEmpty)
                _InfoRow('Genre', track.genre!),
              _InfoRow('File', track.fileName.isEmpty ? '—' : track.fileName),
              _InfoRow(
                'Folder',
                track.folderPath.isEmpty ? '—' : track.folderPath,
              ),
              _InfoRow('Type', track.mimeType),
              if (track.bitrate != null)
                _InfoRow('Bitrate', '${track.bitrate} kbps'),
              if (track.sizeBytes > 0)
                _InfoRow('Size', _formatBytes(track.sizeBytes)),
              _InfoRow('Play count', '${track.playCount}'),
            ],
          ),
        ),
      );
    },
  );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}
