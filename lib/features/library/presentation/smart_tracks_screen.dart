import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../playback/data/play_context.dart';
import '../../playback/data/playback_providers.dart';
import '../data/library_providers.dart';
import 'widgets/library_states.dart';
import 'widgets/song_tile.dart';
import 'widgets/track_action_sheet.dart';

/// Lark's two smart playlists, Favorites and Recently played (Screen-Spec
/// Â§3.3/Â§17). This screen is shared because both are just "play this live
/// list"; only the title, empty copy and accent glyph differ.
enum SmartTrackList { favorites, recentlyPlayed }

class SmartTracksScreen extends ConsumerWidget {
  const SmartTracksScreen({super.key, required this.kind});

  final SmartTrackList kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = kind == SmartTrackList.favorites
        ? ref.watch(favoriteTracksProvider)
        : ref.watch(recentTracksProvider);
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final title = kind == SmartTrackList.favorites
        ? 'Liked songs'
        : 'Recently played';
    final playContext = PlayContext(kind: 'smart', id: kind.name, title: title);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (tracks) {
          if (tracks.isEmpty) {
            return LibraryMessage(
              icon: kind == SmartTrackList.favorites
                  ? Icons.favorite_border
                  : Icons.history,
              title: title,
              message: kind == SmartTrackList.favorites
                  ? 'Tap the heart on a song or in the player to save it here.'
                  : 'Songs you play will appear here automatically.',
            );
          }

          final nowPlaying = ref.watch(mediaItemProvider).value;
          final playing = ref.watch(isPlayingProvider);
          final density = ref.watch(densityProvider);

          return ListView.builder(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: tracks.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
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
                        child: Icon(
                          kind == SmartTrackList.favorites
                              ? Icons.favorite
                              : Icons.history,
                          color: accent,
                          size: 30,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${tracks.length} '
                              '${tracks.length == 1 ? 'song' : 'songs'}',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: palette?.contentWeak,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: accent,
                                    foregroundColor: Colors.black,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () => playTracks(
                                    ref,
                                    tracks,
                                    context: playContext,
                                  ),
                                  icon: const Icon(Icons.play_arrow, size: 18),
                                  label: const Text('Play all'),
                                ),
                                const SizedBox(width: 8),
                                IconButton.filledTonal(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => playTracks(
                                    ref,
                                    tracks,
                                    shuffle: true,
                                    context: playContext,
                                  ),
                                  icon: const Icon(Icons.shuffle, size: 18),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }

              final track = tracks[index - 1];
              final isCurrent =
                  nowPlaying != null &&
                  nowPlaying.id == trackSourceId(ref, track);
              return SongTile.fromTrack(
                track,
                density: density,
                isPlaying: isCurrent,
                playing: playing,
                onTap: () => playTracks(
                  ref,
                  tracks,
                  startIndex: index - 1,
                  context: playContext,
                ),
                onLongPress: () => showTrackActionSheet(context, ref, track),
                trailing: IconButton(
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => showTrackActionSheet(context, ref, track),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
