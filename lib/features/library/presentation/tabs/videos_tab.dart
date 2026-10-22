import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/library_providers.dart';
import '../widgets/library_states.dart';
import '../widgets/video_grid.dart';

/// Video tab (Lark's `SearchBarVideoGridFragment`) — a card grid of every
/// video on the device. Android 13+ gates video behind its own permission,
/// so the tab carries Lark's `NoStoragePermissionView` equivalent and a
/// grant button. The header's folder button opens Lark's "Video folders"
/// screen; tapping a card opens the M7 video player (media_kit).
class VideosTab extends ConsumerWidget {
  const VideosTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permission = ref.watch(videoPermissionProvider);

    return permission.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const SizedBox.shrink(),
      data: (granted) {
        if (!granted) {
          return LibraryMessage(
            icon: Icons.videocam_off,
            title: 'Access needed',
            message:
                'Videos are stored separately from music — allow video '
                'access to see them here.',
            buttonLabel: 'Grant access',
            onPressed: () async {
              final repo = ref.read(libraryRepositoryProvider);
              await repo.requestVideoPermission();
              ref.invalidate(videoPermissionProvider);
              // Rescan so the newly-visible videos land in the DB.
              ref.read(libraryControllerProvider.notifier).rescan();
            },
          );
        }
        return const _VideoGrid();
      },
    );
  }
}

class _VideoGrid extends ConsumerWidget {
  const _VideoGrid();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final videos = ref.watch(videosProvider);

    return videos.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LibraryMessage(
        icon: Icons.error_outline,
        title: 'Video list error',
        message: '$e',
        buttonLabel: 'Try again',
        onPressed: () => ref.read(libraryControllerProvider.notifier).rescan(),
      ),
      data: (list) {
        if (list.isEmpty) {
          return LibraryMessage(
            icon: Icons.videocam_off,
            title: 'No videos found',
            message: 'Video files on your device will show up here.',
            buttonLabel: 'Rescan',
            onPressed: () =>
                ref.read(libraryControllerProvider.notifier).rescan(),
          );
        }

        return Column(
          children: [
            _VideoHead(count: list.length),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async =>
                    ref.read(libraryControllerProvider.notifier).rescan(),
                child: VideoGrid(videos: list, topPadding: 4),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// "61 videos" + the round folder button (Lark's Video folders entry point).
class _VideoHead extends StatelessWidget {
  const _VideoHead({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final weak = Theme.of(context).extension<SpotilarkPalette>()?.contentWeak;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 2),
      child: Row(
        children: [
          Text(
            '$count ${count == 1 ? 'video' : 'videos'}',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: weak),
          ),
          const Spacer(),
          IconButton.filledTonal(
            tooltip: 'Video folders',
            icon: const Icon(Icons.folder_outlined),
            onPressed: () => context.push('/video-folders'),
          ),
        ],
      ),
    );
  }
}
