import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../library/data/library_providers.dart';
import '../../library/presentation/widgets/album_art.dart';
import '../../playback/data/play_context.dart';
import '../../playback/data/playback_providers.dart';

/// Offline listening statistics: totals plus the ten most-played tracks.
/// Everything is local; no analytics service is involved.
class ListeningStatsScreen extends ConsumerWidget {
  const ListeningStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(listeningStatsProvider);
    final top = ref.watch(mostPlayedTracksProvider);
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(title: const Text('Listening stats')),
      body: stats.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (s) {
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Row(
                children: [
                  Expanded(
                    child: _StatCard(
                      icon: Icons.headphones,
                      label: 'Listened',
                      value: _durationLabel(s.listenedMs),
                      accent: accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatCard(
                      icon: Icons.play_circle_outline,
                      label: 'Plays',
                      value: '${s.totalPlays}',
                      accent: accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StatCard(
                      icon: Icons.library_music_outlined,
                      label: 'Songs',
                      value: '${s.trackCount}',
                      accent: accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatCard(
                      icon: Icons.schedule,
                      label: 'Library time',
                      value: _durationLabel(s.libraryMs),
                      accent: accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                'Most played',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              top.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Text('Failed to load: $e'),
                data: (tracks) {
                  if (tracks.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'Play a few songs and your top tracks will appear here.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    );
                  }
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < tracks.length; i++) ...[
                          ListTile(
                            leading: AlbumArt(
                              albumId: tracks[i].albumId,
                              size: 40,
                            ),
                            title: Text(
                              tracks[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${tracks[i].playCount} '
                              '${tracks[i].playCount == 1 ? 'play' : 'plays'}',
                            ),
                            trailing: Text(
                              _durationLabel(tracks[i].listenedMs),
                              style: theme.textTheme.bodySmall,
                            ),
                            onTap: () => playTracks(
                              ref,
                              tracks,
                              startIndex: i,
                              context: const PlayContext(
                                kind: 'stats',
                                title: 'Most played',
                              ),
                            ),
                          ),
                          if (i != tracks.length - 1)
                            const Divider(height: 1, indent: 72),
                        ],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
              Text(
                'Listening time is counted only while audio is actually '
                'playing. Seeks and paused time do not count.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static String _durationLabel(int ms) {
    if (ms <= 0) return '0 min';
    final totalMinutes = ms ~/ 60000;
    if (totalMinutes < 1) return '<1 min';
    if (totalMinutes < 60) return '$totalMinutes min';
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    return minutes == 0 ? '$hours h' : '$hours h $minutes min';
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(height: 10),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}
