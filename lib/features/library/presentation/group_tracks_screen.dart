import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../playback/data/play_context.dart';
import '../../playback/data/playback_providers.dart';
import '../data/library_providers.dart';
import 'widgets/album_art.dart';
import 'widgets/song_tile.dart';
import 'widgets/track_action_sheet.dart';

/// One detail screen for all three group types (Lark's
/// `ArtistPlaylistFragment` / `AlbumPlaylistFragment` / `AudioFilesFragment`):
/// header actions = play-all + shuffle, then the group's songs as SongTiles.
/// The album/artist header art comes along in the query result (first row's
/// albumId), so no extra channel calls are needed.
class GroupTracksScreen extends ConsumerWidget {
  const GroupTracksScreen({
    super.key,
    required this.title,
    required this.query,
    this.headerAlbumId,
  });

  final String title;
  final GroupQuery query;
  final int? headerAlbumId;

  /// Origin recorded with every play from this screen.
  PlayContext get _playContext {
    final group = query;
    if (group is FolderTracks) {
      return PlayContext(kind: 'folder', id: group.path, title: title);
    }
    if (group is ArtistTracks) {
      return PlayContext(kind: 'artist', id: group.name, title: title);
    }
    if (group is AlbumTracks) {
      return PlayContext(kind: 'album', id: group.name, title: title);
    }
    return PlayContext(kind: 'group', title: title);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(groupTracksProvider(query));
    final density = ref.watch(densityProvider);
    final accent = Theme.of(context).extension<SpotilarkPalette>()?.accent;

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Shuffle play',
            icon: const Icon(Icons.shuffle),
            onPressed: () => playTracks(
              ref,
              tracks.value ?? const [],
              shuffle: true,
              context: _playContext,
            ),
          ),
          IconButton(
            tooltip: 'Play all',
            icon: const Icon(Icons.play_arrow),
            onPressed: () => playTracks(
              ref,
              tracks.value ?? const [],
              context: _playContext,
            ),
          ),
        ],
      ),
      body: tracks.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('Nothing here yet.'));
          }

          final nowPlaying = ref.watch(mediaItemProvider).value;
          final playing = ref.watch(isPlayingProvider);

          return ListView.builder(
            padding: EdgeInsets.only(
              top: 8,
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: list.length + 1,
            itemBuilder: (context, index) {
              // Header card: art + title + count (Lark's
              // artist_header_playlist / album_header_playlist, simplified).
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Row(
                    children: [
                      AlbumArt(
                        albumId: headerAlbumId ?? list.first.albumId,
                        size: 72,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${list.length} '
                              '${list.length == 1 ? 'song' : 'songs'}',
                              style: Theme.of(
                                context,
                              ).textTheme.bodyMedium?.copyWith(color: accent),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }

              final track = list[index - 1];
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
                  list,
                  startIndex: index - 1,
                  context: _playContext,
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
