import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../data/library_providers.dart';
import 'sort_sheet.dart';
import 'widgets/album_art.dart';
import 'widgets/library_states.dart';
import 'widgets/video_grid.dart';

/// Lark's "Video folders" screen (`VideoFolderActivity`): folder cards
/// grouped by storage volume, each with a count and a two-video preview
/// strip. The app-bar sort writes [videoFolderSortProvider] — its own
/// persisted key, independent of the Videos tab's sort.
class VideoFoldersScreen extends ConsumerWidget {
  const VideoFoldersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(videoFoldersProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Video folders'),
        actions: [
          IconButton(
            tooltip: 'Hidden folders',
            icon: const Icon(Icons.folder_off_outlined),
            onPressed: () => context.push('/hidden-video-folders'),
          ),
          IconButton(
            tooltip: 'Folders sort',
            icon: const Icon(Icons.sort),
            onPressed: () => showVideoFolderSortSheet(context),
          ),
        ],
      ),
      body: folders.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LibraryMessage(
          icon: Icons.error_outline,
          title: 'Video folders error',
          message: '$e',
          buttonLabel: 'Try again',
          onPressed: () =>
              ref.read(libraryControllerProvider.notifier).rescan(),
        ),
        data: (list) {
          if (list.isEmpty) {
            return LibraryMessage(
              icon: Icons.folder_off,
              title: 'No video folders',
              message: 'Videos stored in folders will show up here.',
              buttonLabel: 'Rescan',
              onPressed: () =>
                  ref.read(libraryControllerProvider.notifier).rescan(),
            );
          }

          // Preserve the query's sort order inside each volume while keeping
          // the volumes in first-seen order (same pattern as Lark: one
          // section header per storage).
          final sections = <String, List<VideoFolderGroup>>{};
          for (final folder in list) {
            sections
                .putIfAbsent(_storageLabel(folder.path), () => [])
                .add(folder);
          }

          return RefreshIndicator(
            onRefresh: () async =>
                ref.read(libraryControllerProvider.notifier).rescan(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(
                top: 4,
                bottom: MediaQuery.paddingOf(context).bottom + 24,
              ),
              children: [
                for (final section in sections.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                    child: Text(
                      section.key,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: Theme.of(
                          context,
                        ).extension<SpotilarkPalette>()?.contentWeak,
                      ),
                    ),
                  ),
                  for (final folder in section.value)
                    _VideoFolderCard(folder: folder),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _VideoFolderCard extends ConsumerWidget {
  const _VideoFolderCard({required this.folder});

  final VideoFolderGroup folder;

  void _showHideMenu(BuildContext context, WidgetRef ref) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hide folder'),
        content: Text(
          'Hide "${folder.name}" from Video folders? Its videos stay in the '
          'Videos tab and can be restored later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              final controller =
                  ref.read(hiddenVideoFoldersProvider.notifier);
              controller.hide(folder.path);
              final messenger = ScaffoldMessenger.of(context);
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text('Hidden "${folder.name}"'),
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () => controller.show(folder.path),
                    ),
                  ),
                );
            },
            child: const Text('Hide'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final weak = palette?.contentWeak;
    final count = '${folder.count} ${folder.count == 1 ? 'video' : 'videos'}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: () => context.push('/video-folder', extra: folder.path),
          onLongPress: () => _showHideMenu(context, ref),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHigh,
                      ),
                      child: const Icon(Icons.folder, size: 17),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        folder.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      count,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: weak),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Hide folder',
                      icon: const Icon(
                        Icons.more_vert,
                        size: 18,
                        color: Color(0xFF9AA0A6),
                      ),
                      onPressed: () => _showHideMenu(context, ref),
                    ),
                    const Icon(Icons.chevron_right, size: 18),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 96,
                  child: Row(
                    children: [
                      for (
                        var i = 0;
                        i < folder.sampleVideoIds.length;
                        i++
                      ) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: VideoThumb(
                              videoId: folder.sampleVideoIds[i],
                              height: 96,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One detail screen per folder — the same density-aware grid as the tab, so
/// tapping a folder and then a video keeps the folder as the player queue.
class VideoFolderScreen extends ConsumerWidget {
  const VideoFolderScreen({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(videoFolderTracksProvider(path));

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _folderName(path),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: tracks.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LibraryMessage(
          icon: Icons.error_outline,
          title: 'Folder error',
          message: '$e',
          buttonLabel: 'Rescan',
          onPressed: () =>
              ref.read(libraryControllerProvider.notifier).rescan(),
        ),
        data: (list) {
          if (list.isEmpty) {
            return const LibraryMessage(
              icon: Icons.videocam_off,
              title: 'No videos here',
              message: 'This folder no longer has any playable videos.',
            );
          }
          return VideoGrid(videos: list);
        },
      ),
    );
  }
}

String _folderName(String path) {
  final i = path.lastIndexOf('/');
  return i >= 0 && i < path.length - 1 ? path.substring(i + 1) : path;
}

/// "Internal storage" / "SD card (...)" — enough to split the common two
/// volume layouts without adding a volume column to the schema.
String _storageLabel(String path) {
  if (path.startsWith('/storage/emulated/') || path.startsWith('/sdcard/')) {
    return 'Internal storage';
  }
  final match = RegExp(r'^/storage/([^/]+)/').firstMatch(path);
  if (match != null) {
    final volume = match.group(1)!;
    return volume.toUpperCase().contains('SD')
        ? 'SD card ($volume)'
        : 'Storage ($volume)';
  }
  return 'Storage';
}
