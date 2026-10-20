import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../library/data/library_providers.dart';
import '../../library/presentation/widgets/album_art.dart';
import '../../library/presentation/widgets/library_states.dart';

/// Hidden files (Lark's hidden-media vault).
///
/// The scanner flags paths containing a dot-segment. This screen lists those
/// rows and lets the user bring each one back into the normal library without
/// touching the filesystem or MediaStore. A rescan can't undo the choice:
/// `isHiddenSuppressed` is a separate column.
class HiddenFilesScreen extends ConsumerWidget {
  const HiddenFilesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(hiddenTracksProvider);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hidden files'),
        actions: [
          async.value?.isNotEmpty == true
              ? TextButton(
                  onPressed: () => _showAll(ref, async.value!),
                  child: const Text('Show all'),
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
              icon: Icons.folder_off_outlined,
              title: 'No hidden files',
              message:
                  'Files in dot-folders or folders marked .nomedia appear '
                  'here when Android MediaStore reports them.',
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
                    ? Icon(Icons.videocam_outlined, color: accent, size: 32)
                    : AlbumArt(albumId: track.albumId, size: 48),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  track.fileName.isEmpty ? track.folderPath : track.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Show in library',
                  icon: Icon(Icons.add_circle_outline, color: accent),
                  onPressed: () => ref
                      .read(libraryRepositoryProvider)
                      .setHiddenSuppressed(track.id, suppressed: true),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _showAll(WidgetRef ref, List<Track> tracks) async {
    for (final track in tracks) {
      await ref
          .read(libraryRepositoryProvider)
          .setHiddenSuppressed(track.id, suppressed: true);
    }
  }
}
