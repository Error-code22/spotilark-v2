import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_handler.dart';
import '../../../core/theme/app_theme.dart';
import '../../library/data/library_providers.dart';
import '../../library/presentation/tabs/songs_tab.dart';
import '../../library/presentation/widgets/song_tile.dart';
import '../../library/presentation/widgets/track_action_sheet.dart';
import '../../playback/data/playback_providers.dart';
import '../data/song_search.dart';

/// M8f — local search, opened from the library head's magnifier (the icon
/// that used to show "Search arrives in M8").
///
/// Lark's search screen is tabbed (songs / artists / albums, §[search]);
/// v1 ships SONGS only — the other two would need grouping UI that the
/// milestone doesn't carry. Everything runs over the already-loaded library
/// list, so there is no query latency and no network.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(sortedTracksProvider);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Songs, artists, albums',
            border: InputBorder.none,
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close),
              onPressed: () {
                _controller.clear();
                setState(() => _query = '');
              },
            ),
        ],
      ),
      body: tracks.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const _SearchMessage(
          icon: Icons.error_outline,
          title: 'Library unavailable',
          message: 'The library is still loading — try again in a moment.',
        ),
        data: (list) {
          if (_query.trim().isEmpty) {
            return const _SearchMessage(
              icon: Icons.search,
              title: 'Search your library',
              message: 'Titles, artists and albums. Nothing leaves this phone.',
            );
          }

          final results = searchSongs(list, _query);
          if (results.isEmpty) {
            return _SearchMessage(
              icon: Icons.search_off,
              title: 'No matches',
              message: 'Nothing for "${_query.trim()}".',
            );
          }

          // Like the Songs tab: tapping a row starts playback of the RESULTS
          // list at that row — searching then playing is one context.
          final nowPlaying = ref.watch(mediaItemProvider).value;
          final density = ref.watch(densityProvider);
          final playing = ref.watch(isPlayingProvider);

          return ListView.builder(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: results.length,
            itemBuilder: (context, index) {
              final track = results[index];
              final isCurrent =
                  nowPlaying != null &&
                  nowPlaying.id ==
                      PlaybackHandler.sourceForTrackId(track.id).toString();
              return SongTile.fromTrack(
                track,
                density: density,
                isPlaying: isCurrent,
                playing: playing,
                onTap: () => playTracks(ref, results, startIndex: index),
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

class _SearchMessage extends StatelessWidget {
  const _SearchMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: palette?.contentWeak),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette?.contentWeak,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
