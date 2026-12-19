import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_toast.dart';
import '../../../core/utils/youtube_artwork.dart';
import '../../playback/data/play_context.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/playlist_playback.dart';
import '../../streaming/stream_models.dart';
import '../data/library_providers.dart';
import '../data/online_favorites.dart';
import 'widgets/library_states.dart';
import 'widgets/online_track_action_sheet.dart';
import 'widgets/song_tile.dart';
import 'widgets/track_action_sheet.dart';

/// Lark's two smart playlists, Favorites and Recently played (Screen-Spec
/// 3.3/17). This screen is shared because both are just "play this live
/// list"; only the title, empty copy and accent glyph differ.
///
/// Favorites merges local `tracks.isFavorite` rows with liked YouTube tracks
/// (see [onlineFavoritesProvider]) into one newest-like-first list.
enum SmartTrackList { favorites, recentlyPlayed }

class SmartTracksScreen extends ConsumerWidget {
  const SmartTracksScreen({super.key, required this.kind});

  final SmartTrackList kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorites = kind == SmartTrackList.favorites;
    final async = isFavorites
        ? ref.watch(favoriteTracksProvider)
        : ref.watch(recentTracksProvider);
    final onlineFavorites = isFavorites
        ? ref.watch(onlineFavoritesProvider)
        : const <OnlineFavorite>[];
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final title = isFavorites ? 'Liked songs' : 'Recently played';
    final playContext = PlayContext(kind: 'smart', id: kind.name, title: title);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (tracks) {
          final entries = isFavorites
              ? _mergeFavorites(tracks, onlineFavorites)
              : [for (final track in tracks) _FavoriteEntry.local(track)];
          if (entries.isEmpty) {
            return LibraryMessage(
              icon: isFavorites ? Icons.favorite_border : Icons.history,
              title: title,
              message: isFavorites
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
            itemCount: entries.length + 1,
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
                          isFavorites ? Icons.favorite : Icons.history,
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
                              '${entries.length} '
                              '${entries.length == 1 ? 'song' : 'songs'}',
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
                                  onPressed: () => _playEntries(
                                    context,
                                    ref,
                                    entries,
                                    playContext: playContext,
                                  ),
                                  icon: const Icon(Icons.play_arrow, size: 18),
                                  label: const Text('Play all'),
                                ),
                                const SizedBox(width: 8),
                                IconButton.filledTonal(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _playEntries(
                                    context,
                                    ref,
                                    entries,
                                    playContext: playContext,
                                    shuffle: true,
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

              final entryIndex = index - 1;
              final entry = entries[entryIndex];
              final online = entry.online;
              if (online != null) {
                final isCurrent =
                    nowPlaying != null &&
                    nowPlaying.id == 'youtube:${online.videoId}';
                void openActions() {
                  showOnlineTrackActionSheet(
                    context,
                    videoId: online.videoId,
                    title: online.title,
                    uploader: online.uploader,
                    duration: online.duration,
                    thumbnailUrl: online.thumbnailUrl,
                    onPlay: () => _playEntries(
                      context,
                      ref,
                      entries,
                      playContext: playContext,
                      startIndex: entryIndex,
                    ),
                  );
                }

                return SongTile(
                  title: online.title,
                  artist: online.uploader,
                  durationMs: online.durationMs,
                  artUrl: online.thumbnailUrl,
                  artFallbackUrl: youtubeFallbackArtwork(
                    online.thumbnailUrl,
                  ),
                  density: density,
                  isPlaying: isCurrent,
                  playing: playing,
                  online: true,
                  onTap: () => _playEntries(
                    context,
                    ref,
                    entries,
                    playContext: playContext,
                    startIndex: entryIndex,
                  ),
                  onLongPress: openActions,
                  trailing: IconButton(
                    icon: const Icon(Icons.more_vert),
                    onPressed: openActions,
                  ),
                );
              }

              final track = entry.track!;
              final isCurrent =
                  nowPlaying != null &&
                  nowPlaying.id == trackSourceId(ref, track);
              return SongTile.fromTrack(
                track,
                density: density,
                isPlaying: isCurrent,
                playing: playing,
                onTap: () => _playEntries(
                  context,
                  ref,
                  entries,
                  playContext: playContext,
                  startIndex: entryIndex,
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

class _FavoriteEntry {
  const _FavoriteEntry.local(Track this.track) : online = null;
  const _FavoriteEntry.online(OnlineFavorite this.online) : track = null;

  final Track? track;
  final OnlineFavorite? online;

  int get favoritedAtMs => track?.favoritedAtMs ?? online!.favoritedAtMs;
}

List<_FavoriteEntry> _mergeFavorites(
  List<Track> tracks,
  List<OnlineFavorite> online,
) {
  final indexed = <(int, _FavoriteEntry)>[
    for (var i = 0; i < tracks.length; i++) (i, _FavoriteEntry.local(tracks[i])),
    for (var i = 0; i < online.length; i++)
      (tracks.length + i, _FavoriteEntry.online(online[i])),
  ];
  indexed.sort((a, b) {
    final byTime = b.$2.favoritedAtMs.compareTo(a.$2.favoritedAtMs);
    return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
  });
  return [for (final item in indexed) item.$2];
}

Future<void> _playEntries(
  BuildContext context,
  WidgetRef ref,
  List<_FavoriteEntry> entries, {
  required PlayContext playContext,
  int startIndex = 0,
  bool shuffle = false,
}) async {
  if (entries.isEmpty) return;
  final hasOnline = entries.any((entry) => entry.online != null);
  try {
    if (!hasOnline) {
      await playTracks(
        ref,
        [for (final entry in entries) entry.track!],
        startIndex: startIndex,
        shuffle: shuffle,
        context: playContext,
      );
      return;
    }

    final playlistEntries = <PlaylistEntry>[
      for (var i = 0; i < entries.length; i++)
        if (entries[i].track != null)
          PlaylistEntry(
            id: -(i + 1),
            playlistId: 0,
            position: i,
            sourceKey: 'local:${entries[i].track!.id}',
            track: entries[i].track,
          )
        else
          PlaylistEntry(
            id: -(i + 1),
            playlistId: 0,
            position: i,
            sourceKey: 'youtube:${entries[i].online!.videoId}',
            videoId: entries[i].online!.videoId,
            title: entries[i].online!.title,
            uploader: entries[i].online!.uploader,
            durationMs: entries[i].online!.durationMs,
            thumbnailUrl: entries[i].online!.thumbnailUrl,
          ),
    ];
    await playPlaylistEntries(
      ref,
      playlistEntries,
      startIndex: startIndex,
      shuffle: shuffle,
      context: playContext,
    );
  } on StreamResolutionException catch (error) {
    if (context.mounted) showPillToast(context, error.message);
  } catch (_) {
    if (context.mounted) showPillToast(context, 'Could not play this song.');
  }
}
