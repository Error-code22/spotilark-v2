import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../library/data/library_providers.dart';
import '../../library/presentation/widgets/album_art.dart';
import '../../library/presentation/widgets/library_states.dart';

/// The per-song restore screen behind Settings → Removed songs.
///
/// "Delete" in Spotilark is a library hide (nothing on the device changes),
/// so this is effectively the app's trash. Restoring one row or all rows is
/// immediate and survives rescans.
class RemovedSongsScreen extends ConsumerWidget {
  const RemovedSongsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(removedTracksProvider);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Removed songs'),
        actions: [
          async.value?.isNotEmpty == true
              ? TextButton(
                  onPressed: () =>
                      _restoreAll(context, ref, async.value!.length),
                  child: const Text('Restore all'),
                )
              : const SizedBox.shrink(),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (tracks) {
          if (tracks.isEmpty) {
            return const LibraryMessage(
              icon: Icons.delete_sweep_outlined,
              title: 'Nothing removed',
              message:
                  'Songs you remove with multi-select or the track menu '
                  'appear here. Files on your device are never deleted.',
            );
          }
          return ListView.builder(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              return ListTile(
                leading: track.isVideo
                    ? Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(Icons.videocam_outlined, color: accent),
                      )
                    : AlbumArt(albumId: track.albumId, size: 48),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: track.artist.isEmpty
                    ? const Text('Removed from library')
                    : Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                trailing: IconButton(
                  tooltip: 'Restore',
                  icon: Icon(Icons.restore, color: accent),
                  onPressed: () => ref
                      .read(libraryRepositoryProvider)
                      .restoreUserHiddenTrack(track.id),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _restoreAll(
    BuildContext context,
    WidgetRef ref,
    int count,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore all?'),
        content: Text(
          '$count ${count == 1 ? 'item' : 'items'} will return to your '
          'library. Nothing on your device is changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(libraryRepositoryProvider).restoreHiddenTracks();
    messenger.showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Songs restored'),
      ),
    );
  }
}
