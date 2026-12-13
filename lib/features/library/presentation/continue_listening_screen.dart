import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../../playback/data/play_context.dart';
import '../../playback/data/playback_providers.dart';
import '../data/library_providers.dart';
import 'widgets/library_states.dart';
import 'widgets/song_tile.dart';
import 'widgets/track_action_sheet.dart';

const _continueContext = PlayContext(
  kind: 'history',
  title: 'Continue listening',
);

/// Continue listening â€” the long-form counterpart to Recently played.
///
/// A checkpoint is written automatically for audio over ten minutes (horror
/// narrations, podcast episodes, lectures) and the engine resumes it on the
/// next play. This screen makes those saved places visible and gives the
/// listener a way to start one over or remove it from the list.
class ContinueListeningScreen extends ConsumerWidget {
  const ContinueListeningScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(continueListeningProvider);
    final density = ref.watch(densityProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Continue listening')),
      body: entries.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (items) {
          if (items.isEmpty) {
            return const LibraryMessage(
              icon: Icons.play_circle_outline,
              title: 'Nothing to continue',
              message:
                  'Narrations and podcasts longer than 10 minutes save their '
                  'place automatically. Pause one and it will appear here.',
            );
          }

          final tracks = items.map((e) => e.track).toList(growable: false);
          final nowPlaying = ref.watch(mediaItemProvider).value;
          final playing = ref.watch(isPlayingProvider);
          final palette = Theme.of(context).extension<SpotilarkPalette>();
          final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

          return ListView.builder(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return _Header(
                  count: items.length,
                  accent: accent,
                  onPlayAll: () =>
                      playTracks(ref, tracks, context: _continueContext),
                );
              }

              final itemIndex = index - 1;
              final entry = items[itemIndex];
              final track = entry.track;
              final isCurrent =
                  nowPlaying != null &&
                  nowPlaying.id == trackSourceId(ref, track);
              final progress = track.durationMs <= 0
                  ? 0.0
                  : entry.positionMs / track.durationMs;
              final remainingMs = (track.durationMs - entry.positionMs)
                  .clamp(0, track.durationMs)
                  .toInt();

              return SongTile.fromTrack(
                track,
                density: density,
                isPlaying: isCurrent,
                playing: playing,
                progress: progress,
                progressLabel: '${formatTotalDurationMs(remainingMs)} left',
                onTap: () => playTracks(
                  ref,
                  tracks,
                  startIndex: itemIndex,
                  context: _continueContext,
                ),
                onLongPress: () => showTrackActionSheet(context, ref, track),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Continue options',
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (value) async {
                    if (value == 'startOver') {
                      await _startOver(context, ref, tracks, itemIndex);
                    } else if (value == 'remove') {
                      await _remove(context, ref, track);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'startOver',
                      child: Text('Start over'),
                    ),
                    // Removing the active row would be undone by the next
                    // 10-second checkpoint, so only offer it on other tracks.
                    if (!isCurrent)
                      const PopupMenuItem(
                        value: 'remove',
                        child: Text('Remove from Continue listening'),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// Clears the checkpoint, then starts the track from zero. If it is already
  /// the active track, avoid rebuilding the queue; seek and play instead.
  Future<void> _startOver(
    BuildContext context,
    WidgetRef ref,
    List<Track> tracks,
    int index,
  ) async {
    final track = tracks[index];
    final handler = ref.read(audioHandlerProvider);
    final nowPlaying = ref.read(mediaItemProvider).value;
    final isCurrent =
        nowPlaying != null && nowPlaying.id == trackSourceId(ref, track);

    await ref.read(libraryRepositoryProvider).clearResumePosition(track.id);
    if (!context.mounted) return;

    if (isCurrent) {
      await handler.seek(Duration.zero);
      await handler.play();
    } else {
      await playTracks(
        ref,
        tracks,
        startIndex: index,
        context: _continueContext,
      );
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, Track track) async {
    await ref.read(libraryRepositoryProvider).clearResumePosition(track.id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Removed from Continue listening'),
        ),
      );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.count,
    required this.accent,
    required this.onPlayAll,
  });

  final int count;
  final Color accent;
  final VoidCallback onPlayAll;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.play_circle_outline, color: accent, size: 32),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count in progress',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette?.contentWeak,
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onPlayAll,
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: const Text('Play all'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
