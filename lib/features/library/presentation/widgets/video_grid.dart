import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';
import '../../../video/presentation/video_player_screen.dart';
import '../../data/library_providers.dart';
import 'album_art.dart';

/// The Videos tab's card grid, shared with the Video folders detail screen.
///
/// Density still drives the column count (3/2/1) exactly like the tab. The
/// player always receives the SAME list it is rendering, so prev/next walks
/// the current screen's order (the tab's sort, or the folder's videos).
class VideoGrid extends ConsumerWidget {
  const VideoGrid({super.key, required this.videos, this.topPadding = 8});

  final List<Track> videos;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final columns = ref.watch(densityProvider).videoColumns;
    final repository = ref.watch(libraryRepositoryProvider);

    return GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        columns == 1 ? 12 : 8,
        topPadding,
        columns == 1 ? 12 : 8,
        MediaQuery.paddingOf(context).bottom + 16,
      ),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        // Big = one wide row (16:9), grid cards keep the same ratio.
        childAspectRatio: columns == 1 ? 2.4 : 0.85,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: videos.length,
      itemBuilder: (context, index) {
        return _VideoCard(
          video: videos[index],
          wide: columns == 1,
          videos: videos,
          index: index,
          onStarted: (id) => repository.recordPlay(id).catchError((_) {}),
        );
      },
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.video,
    required this.wide,
    required this.videos,
    required this.index,
    required this.onStarted,
  });

  final Track video;
  final bool wide;
  final List<Track> videos;
  final int index;
  final void Function(int videoId) onStarted;

  @override
  Widget build(BuildContext context) {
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
        extra: VideoArgs(
          videos: videos,
          initialIndex: index,
          onStarted: onStarted,
        ),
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
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: weak),
        ),
      ],
    );
  }
}
