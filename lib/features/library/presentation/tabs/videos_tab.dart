import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';
import '../../../video/presentation/video_player_screen.dart';
import '../../data/library_providers.dart';
import '../widgets/album_art.dart';
import '../widgets/library_states.dart';

/// Video tab (Lark's `SearchBarVideoGridFragment`) — a card grid of every
/// video on the device. Android 13+ gates video behind its own permission,
/// so the tab carries Lark's `NoStoragePermissionView` equivalent and a
/// grant button. Tapping a card opens the M7 video player (media_kit).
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
    final density = ref.watch(densityProvider);

    return videos.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LibraryMessage(
        icon: Icons.error_outline,
        title: 'Video list error',
        message: '$e',
        buttonLabel: 'Try again',
        onPressed: () =>
            ref.read(libraryControllerProvider.notifier).rescan(),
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

        final columns = density.videoColumns;

        return RefreshIndicator(
          onRefresh: () async =>
              ref.read(libraryControllerProvider.notifier).rescan(),
          child: GridView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(columns == 1 ? 12 : 8).copyWith(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              // Big = one wide row (16:9), grid cards keep the same ratio.
              childAspectRatio: columns == 1 ? 2.4 : 0.85,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: list.length,
            itemBuilder: (context, index) {
              final video = list[index];
              return _VideoCard(
                video: video,
                wide: columns == 1,
                // The whole sorted list: prev/next in the player walks the
                // tab's own order (Lark's video queue = the grid).
                videos: list,
                index: index,
              );
            },
          ),
        );
      },
    );
  }
}

class _VideoCard extends ConsumerWidget {
  const _VideoCard({
    required this.video,
    required this.wide,
    required this.videos,
    required this.index,
  });

  final Track video;
  final bool wide;
  final List<Track> videos;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weak = Theme.of(context).extension<SpotilarkPalette>()?.contentWeak;
    final thumb = VideoThumb(videoId: video.id, height: wide ? 140 : 110);

    final card = Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (wide)
            Expanded(
              child: Row(
                children: [
                  SizedBox(width: 220, child: thumb),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: _VideoMeta(video: video, weak: weak),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            thumb,
            Padding(
              padding: const EdgeInsets.all(8),
              child: _VideoMeta(video: video, weak: weak),
            ),
          ],
        ],
      ),
    );

    return GestureDetector(
      onTap: () => context.pushNamed(
        'video',
        extra: VideoArgs(videos: videos, initialIndex: index),
      ),
      child: card,
    );
  }
}

class _VideoMeta extends StatelessWidget {
  const _VideoMeta({required this.video, required this.weak});

  final Track video;
  final Color? weak;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          video.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 2),
        Text(
          formatDurationMs(video.durationMs),
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: weak),
        ),
      ],
    );
  }
}
