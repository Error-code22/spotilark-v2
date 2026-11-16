import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/audio/audio_handler.dart';
import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../../library/data/library_providers.dart';
import '../../library/presentation/tabs/songs_tab.dart';
import '../../library/presentation/widgets/online_track_action_sheet.dart';
import '../../library/presentation/widgets/song_tile.dart';
import '../../library/presentation/widgets/track_action_sheet.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/online_playback.dart';
import '../../streaming/online_playlist.dart';
import '../../streaming/online_search.dart';
import '../../streaming/spotify_playlist.dart';
import '../../streaming/stream_models.dart';
import '../../video/presentation/video_player_screen.dart';
import '../../streaming/streaming_providers.dart';
import '../data/song_search.dart';

/// M8f local search + M2 online discovery.
///
/// The segmented control scopes the query: **Local** is the original instant
/// library filter and never touches the network; **YouTube** searches through
/// the platform extractor and resolves a result only when it is tapped. The
/// library, playlists and player stay local-first either way.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

enum _SearchSource { local, youtube }

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();

  String _query = '';
  _SearchSource _source = _SearchSource.local;

  Timer? _debounce;
  AsyncValue<List<OnlineTrack>> _online = const AsyncData(<OnlineTrack>[]);
  int _searchGeneration = 0;

  String? _busyVideoId;
  bool _resolvingLink = false;
  bool _importing = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() => _query = value);
    if (_source == _SearchSource.youtube) _scheduleOnlineSearch();
  }

  void _onSourceChanged(_SearchSource next) {
    if (next == _source) return;
    _debounce?.cancel();
    _searchGeneration++;
    setState(() {
      _source = next;
      if (next == _SearchSource.local) {
        _online = const AsyncData(<OnlineTrack>[]);
      }
    });
    if (next == _SearchSource.youtube && _query.trim().isNotEmpty) {
      unawaited(_runOnlineSearch());
    }
  }

  void _scheduleOnlineSearch() {
    _debounce?.cancel();
    final query = _query.trim();
    if (query.isEmpty) {
      _searchGeneration++;
      setState(() => _online = const AsyncData(<OnlineTrack>[]));
      return;
    }
    _debounce = Timer(
      const Duration(milliseconds: 450),
      () => unawaited(_runOnlineSearch()),
    );
  }

  Future<void> _runOnlineSearch() async {
    final query = _query.trim();
    if (query.isEmpty) return;

    final generation = ++_searchGeneration;
    setState(() => _online = const AsyncLoading());

    try {
      final results = await ref.read(onlineSearchProvider).search(query);
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _online = AsyncData(results));
    } catch (error, stack) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _online = AsyncError(_friendlySearchError(error), stack));
    }
  }

  String _friendlySearchError(Object error) {
    if (error is OnlineSearchException) return error.message;
    return 'Could not search YouTube. Check your connection and try again.';
  }

  void _clearQuery() {
    _debounce?.cancel();
    _searchGeneration++;
    _controller.clear();
    setState(() {
      _query = '';
      _online = const AsyncData(<OnlineTrack>[]);
    });
  }

  Future<void> _playOnline(OnlineTrack track) async {
    if (_busyVideoId != null || _resolvingLink) return;
    setState(() => _busyVideoId = track.videoId);
    try {
      await playOnlineVideo(ref, track.videoId, hint: track);
    } on StreamResolutionException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Could not play this video. Check your connection.');
    } finally {
      if (mounted) setState(() => _busyVideoId = null);
    }
  }

  Future<void> _openYouTubeLink() async {
    if (_busyVideoId != null || _resolvingLink) return;

    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Play a YouTube link'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          decoration: const InputDecoration(
            hintText: 'https://youtu.be/… or an 11-character id',
          ),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Play'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (raw == null || raw.isEmpty) return;
    final videoId = normalizeVideoId(raw);
    if (!isYouTubeVideoId(videoId)) {
      _showMessage('That does not look like a YouTube video link.');
      return;
    }

    setState(() => _resolvingLink = true);
    try {
      await playOnlineVideo(ref, videoId);
    } on StreamResolutionException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Could not play this video. Check your connection.');
    } finally {
      if (mounted) setState(() => _resolvingLink = false);
    }
  }

  Future<void> _openPlaylistImport() async {
    if (_importing) return;

    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Import playlist'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          decoration: const InputDecoration(
            hintText:
                'https://open.spotify.com/playlist/… or youtube.com/playlist?list=…',
          ),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (raw == null || raw.isEmpty) return;

    final spotifyUrl = normalizeSpotifyPlaylistUrl(raw);
    final youtubeUrl = normalizeYouTubePlaylistUrl(raw);
    if (spotifyUrl == null && youtubeUrl == null) {
      _showMessage(
        'That does not look like a Spotify or YouTube playlist link.',
      );
      return;
    }

    setState(() => _importing = true);
    try {
      OnlinePlaylist playlist;
      if (spotifyUrl != null) {
        // Desktop only: extract Spotify tracks via yt-dlp, then match each to
        // YouTube for playback.
        if (!Platform.isWindows &&
            !Platform.isLinux &&
            !Platform.isMacOS) {
          _showMessage('Spotify playlist import is desktop-only.');
          return;
        }
        final importer = ref.read(spotifyPlaylistImporterProvider);
        final spotifyTracks = await importer.importTracks(spotifyUrl);
        final onlineTracks = await matchSpotifyTracksToYouTube(
          ref,
          spotifyTracks,
        );
        playlist = OnlinePlaylist(
          title: 'Spotify playlist',
          sourceUrl: spotifyUrl,
          tracks: onlineTracks,
        );
      } else {
        final importer = ref.read(onlinePlaylistImporterProvider);
        playlist = await importer.import(youtubeUrl!);
      }
      final id = await ref
          .read(playlistControllerProvider)
          .importOnlinePlaylist(playlist);
      if (!mounted) return;
      if (id == null) {
        _showMessage('Could not save the imported playlist.');
        return;
      }
      _showMessage(
        'Imported ${playlist.tracks.length} '
        '${playlist.tracks.length == 1 ? 'track' : 'tracks'}',
      );
      context.pushNamed('playlist', pathParameters: {'id': '$id'});
    } on OnlinePlaylistException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('Could not import that playlist. Check your connection.');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
          decoration: InputDecoration(
            hintText: _source == _SearchSource.local
                ? 'Songs, artists, albums'
                : 'Search YouTube',
            border: InputBorder.none,
          ),
          onChanged: _onQueryChanged,
          onSubmitted: (_) {
            if (_source == _SearchSource.youtube) {
              _debounce?.cancel();
              unawaited(_runOnlineSearch());
            }
          },
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close),
              onPressed: _clearQuery,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                SegmentedButton<_SearchSource>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: _SearchSource.local,
                      icon: Icon(Icons.library_music_outlined, size: 18),
                      label: Text('Local'),
                    ),
                    ButtonSegment(
                      value: _SearchSource.youtube,
                      icon: Icon(Icons.public, size: 18),
                      label: Text('YouTube'),
                    ),
                  ],
                  selected: {_source},
                  onSelectionChanged: (selection) =>
                      _onSourceChanged(selection.first),
                ),
                const Spacer(),
                if (_source == _SearchSource.youtube) ...[
                  IconButton(
                    tooltip: 'Import YouTube playlist',
                    icon: const Icon(Icons.playlist_add),
                    onPressed: (_resolvingLink || _importing)
                        ? null
                        : _openPlaylistImport,
                  ),
                  IconButton(
                    tooltip: 'Play YouTube link',
                    icon: const Icon(Icons.add_link),
                    onPressed: (_resolvingLink || _importing)
                        ? null
                        : _openYouTubeLink,
                  ),
                ],
              ],
            ),
          ),
          if (_resolvingLink || _importing)
            const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: _source == _SearchSource.local
                ? _buildLocal(tracks)
                : _buildOnline(),
          ),
        ],
      ),
    );
  }

  Widget _buildLocal(AsyncValue<List<Track>> tracks) {
    return tracks.when(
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
    );
  }

  Widget _buildOnline() {
    if (_query.trim().isEmpty) {
      return const _SearchMessage(
        icon: Icons.public,
        title: 'Search YouTube',
        message:
            'Find something to stream. Nothing is downloaded and your '
            'library stays untouched.',
      );
    }

    return _online.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => _SearchMessage(
        icon: Icons.cloud_off,
        title: 'YouTube search failed',
        message: '$error',
        action: FilledButton.tonalIcon(
          onPressed: () => unawaited(_runOnlineSearch()),
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
        ),
      ),
      data: (results) {
        if (results.isEmpty) {
          return _SearchMessage(
            icon: Icons.search_off,
            title: 'No online matches',
            message: 'Nothing for "${_query.trim()}" on YouTube.',
          );
        }

        return ListView.builder(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 16,
          ),
          itemCount: results.length,
          itemBuilder: (context, index) {
            final track = results[index];
            return _OnlineTrackTile(
              track: track,
              busy: _busyVideoId == track.videoId,
              onPlay: () => unawaited(_playOnline(track)),
              onPlayVideo: () =>
                  context.push('/video', extra: VideoArgs(
                    videos: const [],
                    initialIndex: 0,
                    onlineVideoId: track.videoId,
                  )),
              onMore: () => showOnlineTrackActionSheet(
                context,
                videoId: track.videoId,
                title: track.title,
                uploader: track.uploader,
                duration: track.duration,
                thumbnailUrl: track.thumbnailUrl,
                onPlay: () => _playOnline(track),
              ),
            );
          },
        );
      },
    );
  }
}

class _OnlineTrackTile extends StatelessWidget {
  const _OnlineTrackTile({
    required this.track,
    required this.busy,
    required this.onPlay,
    required this.onPlayVideo,
    required this.onMore,
  });

  final OnlineTrack track;
  final bool busy;
  final VoidCallback onPlay;
  final VoidCallback onPlayVideo;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final duration = formatDuration(track.duration);
    final subtitle = [
      if (track.uploader.isNotEmpty) track.uploader,
      if (duration.isNotEmpty) duration,
    ].join(' · ');

    final thumbnail = Container(
      width: 64,
      height: 40,
      color: accent.withValues(alpha: 0.15),
      child: Icon(Icons.music_video_outlined, color: accent, size: 22),
    );

    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: track.thumbnailUrl == null
            ? thumbnail
            : Image.network(
                track.thumbnailUrl!,
                width: 64,
                height: 40,
                fit: BoxFit.cover,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : thumbnail,
                errorBuilder: (_, _, _) => thumbnail,
              ),
      ),
      title: Text(
        track.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: busy
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : IconButton(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert),
              onPressed: onMore,
            ),
      onTap: busy
          ? null
          : () => _showPlayFormatPopup(context, onPlay, onPlayVideo),
    );
  }

  /// Ask whether to play as audio (MP3) or video (MP4).
  void _showPlayFormatPopup(
    BuildContext context,
    VoidCallback onPlayAudio,
    VoidCallback onPlayVideo,
  ) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Play'),
        content: const Text('Choose how to play this YouTube track.'),
        actions: [
          ListTile(
            leading: const Icon(Icons.audiotrack, size: 22),
            title: const Text('Play as audio (MP3)'),
            onTap: () {
              Navigator.of(dialogContext).pop();
              onPlayAudio();
            },
          ),
          ListTile(
            leading: const Icon(Icons.videocam, size: 22),
            title: const Text('Play video (MP4)'),
            onTap: () {
              Navigator.of(dialogContext).pop();
              onPlayVideo();
            },
          ),
        ],
      ),
    );
  }
}

class _SearchMessage extends StatelessWidget {
  const _SearchMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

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
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
