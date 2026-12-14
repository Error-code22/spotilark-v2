import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../../library/data/library_providers.dart';
import '../../library/presentation/tabs/songs_tab.dart';
import '../../library/presentation/widgets/online_track_action_sheet.dart';
import '../../library/presentation/widgets/song_tile.dart';
import '../../library/presentation/widgets/track_action_sheet.dart';
import '../../downloads/data/download_providers.dart';
import '../../playback/data/play_context.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/media_availability.dart';
import '../../streaming/online_playback.dart';
import '../../streaming/online_playlist.dart';
import '../../streaming/online_search.dart';
import '../../streaming/search_prefetch.dart';
import '../../streaming/spotify_playlist.dart';
import '../../streaming/spotify_url_importer.dart';
import '../../streaming/stream_models.dart';
import '../../video/presentation/video_player_screen.dart';
import 'package:spotilark/features/library/presentation/widgets/cover_art_widget.dart';
import '../../streaming/streaming_providers.dart';
import '../data/song_search.dart';
import '../data/search_history_provider.dart';
import '../../identify/data/identify_flow.dart';
import '../../identify/data/identify_providers.dart';
import '../../identify/domain/recognizer.dart';
import '../../connect/data/connect_providers.dart';

/// M8f local search + M2 online discovery â€” unified hybrid screen.
///
/// One query field. Local results render instantly; YouTube searches are
/// debounced (450 ms, min 2 chars) and appear inline below the library
/// section. No mode switch, no segmented control.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initialQuery = ''});

  /// Pre-fills the field and searches at once, for "More from <artist>" links.
  final String initialQuery;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();

  String _query = '';

  Timer? _debounce;
  AsyncValue<List<OnlineTrack>> _online = const AsyncData(<OnlineTrack>[]);

  /// The query `_online` actually describes. Guards the combined "no matches"
  /// state (and stale rows) while the debounce for a newer query is pending.
  String _onlineQuery = '';

  int _searchGeneration = 0;

  String? _busyVideoId;
  bool _resolvingLink = false;
  bool _importing = false;

  /// Whether the inline Identify panel belongs to THIS search session.
  /// The Identify flow is app-global (the dedicated page shares it), so a
  /// finished match from an earlier visit would otherwise stay pinned above
  /// the results forever. Starting the mic here — and only here — shows it.
  bool _showIdentify = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialQuery.trim();
    if (initial.isEmpty) return;
    _controller.text = initial;
    _query = initial;
    // A deep link is an explicit search, not typing: run it now instead of
    // waiting out the debounce that guards keystrokes.
    unawaited(_runOnlineSearch());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    final query = value.trim();
    _debounce?.cancel();
    // A finished inline match is a result card, not a search mode: typing a
    // new query dismisses it. Recording/sending stays put (the mic owns it).
    final identify = ref.read(identifyFlowProvider);
    if (_showIdentify &&
        (identify.status == IdentifyStatus.done ||
            identify.status == IdentifyStatus.error)) {
      _showIdentify = false;
      ref.read(identifyFlowProvider.notifier).reset();
    }
    // Every keystroke invalidates an in-flight search: without this, the old
    // query's results can land under the new text while the debounce runs.
    _searchGeneration++;
    setState(() {
      _query = value;
      if (query.length < 2) {
        _onlineQuery = '';
        _online = const AsyncData(<OnlineTrack>[]);
      } else if (query != _onlineQuery) {
        _online = const AsyncLoading();
      }
    });

    if (query.length < 2) return;
    _debounce = Timer(
      const Duration(milliseconds: 450),
      () => unawaited(_runOnlineSearch()),
    );
  }

  Future<void> _runOnlineSearch() async {
    final query = _query.trim();
    if (query.length < 2) return;

    final generation = ++_searchGeneration;
    setState(() {
      _onlineQuery = query;
      _online = const AsyncLoading();
    });

    try {
      final results = await ref.read(onlineSearchProvider).search(query);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _online = AsyncData(results);
        ref.read(onlineStatusProvider.notifier).markAvailable();
      });

      // Warm the first result if pre-fetch is enabled.
      if (results.isNotEmpty) {
        warmSearchResultInBackground(ref, results.first.videoId);
      }
    } catch (error, stack) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _online = AsyncError(_friendlySearchError(error), stack);
        ref.read(onlineStatusProvider.notifier).markUnavailable();
      });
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
      _onlineQuery = '';
      _online = const AsyncData(<OnlineTrack>[]);
    });
  }

  Future<void> _playOnline(OnlineTrack track) async {
    if (_query.trim().isNotEmpty) {
      unawaited(ref.read(searchHistoryProvider.notifier).add(_query.trim()));
    }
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
            hintText: 'https://youtu.be/â€¦ or an 11-character id',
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
                'https://open.spotify.com/playlist/â€¦ or youtube.com/playlist?list=â€¦',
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
        // Extract Spotify tracks and match each to YouTube for playback.
        // Desktop uses yt-dlp; mobile scrapes the public playlist page.
        List<SpotifyTrack> spotifyTracks;
        if (_isDesktop) {
          final importer = ref.read(spotifyPlaylistImporterProvider);
          spotifyTracks = await importer.importTracks(spotifyUrl);
        } else {
          final imported = await importSpotifyPlaylistFromUrl(spotifyUrl);
          spotifyTracks = imported.tracks;
        }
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

  bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(sortedTracksProvider);
    final history = ref.watch(searchHistoryProvider);
    final historyNotifier = ref.read(searchHistoryProvider.notifier);
    final identifyFlow = ref.watch(identifyFlowProvider);
    final identifyNotifier = ref.read(identifyFlowProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Songs, artists, albums â€” or YouTube',
            border: InputBorder.none,
          ),
          onChanged: _onQueryChanged,
          onSubmitted: (_) {
            _debounce?.cancel();
            if (_query.trim().isNotEmpty) {
              unawaited(historyNotifier.add(_query.trim()));
            }
            unawaited(_runOnlineSearch());
          },
        ),
        actions: [
          IconButton(
            tooltip: 'Identify music',
            icon: Icon(
              identifyFlow.isBusy ? Icons.mic_off : Icons.mic,
              color: identifyFlow.isBusy
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
            onPressed: (_resolvingLink || _importing || identifyFlow.isBusy)
                ? null
                : () async {
                    setState(() => _showIdentify = true);
                    await identifyNotifier.start();
                    if (!mounted) return;
                    if (identifyFlow.status == IdentifyStatus.error &&
                        identifyFlow.error != null) {
                      _showMessage(identifyFlow.error!);
                    }
                  },
          ),
          if (_query.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close),
              onPressed: _clearQuery,
            ),
          IconButton(
            tooltip: 'Import playlist',
            icon: const Icon(Icons.playlist_add),
            onPressed: (_resolvingLink || _importing)
                ? null
                : _openPlaylistImport,
          ),
          IconButton(
            tooltip: 'Play YouTube link',
            icon: const Icon(Icons.add_link),
            onPressed: (_resolvingLink || _importing) ? null : _openYouTubeLink,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_resolvingLink || _importing)
            const LinearProgressIndicator(minHeight: 2),
          if (_showIdentify && identifyFlow.status != IdentifyStatus.idle)
            Padding(
              padding: const EdgeInsets.all(16),
              child: SingleChildScrollView(
                child: _IdentifyBody(
                  flow: identifyFlow,
                  notifier: identifyNotifier,
                  onCancel: () => identifyNotifier.cancel(),
                  onListenAgain: () => identifyNotifier.start(),
                  onDismiss: () {
                    setState(() => _showIdentify = false);
                    identifyNotifier.reset();
                  },
                ),
              ),
            ),
          Expanded(
            child: tracks.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => const _SearchMessage(
                icon: Icons.error_outline,
                title: 'Library unavailable',
                message:
                    'The library is still loading â€” try again in a moment.',
              ),
              data: (allTracks) =>
                  _buildResults(allTracks, history, historyNotifier),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResults(
    List<Track> allTracks,
    List<String> history,
    SearchHistoryNotifier historyNotifier,
  ) {
    final query = _query.trim();
    if (query.isEmpty) {
      if (history.isNotEmpty) {
        return _buildHistory(history, historyNotifier);
      }
      return const _SearchMessage(
        icon: Icons.search,
        title: 'Search everything',
        message: 'Your library instantly â€” YouTube when you pause typing.',
      );
    }

    final localResults = searchSongs(allTracks, query);
    final hasLocal = localResults.isNotEmpty;
    final onlineState = _online;

    // Combined "no matches" only when online search has COMPLETED SUCCESSFULLY
    // with no results. Don't collapse the UI for loading or error states.
    final onlineData = onlineState.asData?.value;
    // Only trust the empty state once the debounce for THIS query finished.
    // Otherwise a query with no local match flashes "No matches" for 450 ms.
    final onlineEmpty =
        _onlineQuery == query &&
        onlineState is AsyncData &&
        (onlineData?.isEmpty ?? true);
    if (!hasLocal && onlineEmpty) {
      return _SearchMessage(
        icon: Icons.search_off,
        title: 'No matches',
        message: 'Nothing for "$query" in your library or on YouTube.',
      );
    }

    final nowPlaying = ref.watch(mediaItemProvider).value;
    final density = ref.watch(densityProvider);
    final playing = ref.watch(isPlayingProvider);

    return CustomScrollView(
      slivers: [
        if (hasLocal) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'In your library',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(
                    context,
                  ).extension<SpotilarkPalette>()?.contentWeak,
                ),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: localResults.length,
            itemBuilder: (context, index) {
              final track = localResults[index];
              final isCurrent =
                  nowPlaying != null &&
                  nowPlaying.id == trackSourceId(ref, track);
              return SongTile.fromTrack(
                track,
                density: density,
                isPlaying: isCurrent,
                playing: playing,
                onTap: () {
                  if (_query.trim().isNotEmpty) {
                    unawaited(historyNotifier.add(_query.trim()));
                  }
                  playTracks(
                    ref,
                    localResults,
                    startIndex: index,
                    context: PlayContext(
                      kind: 'search',
                      id: _query.trim(),
                      title: _query.trim(),
                    ),
                  );
                },
                onLongPress: () => showTrackActionSheet(context, ref, track),
                trailing: IconButton(
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => showTrackActionSheet(context, ref, track),
                ),
              );
            },
          ),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Text(
                  'On YouTube',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(
                      context,
                    ).extension<SpotilarkPalette>()?.contentWeak,
                  ),
                ),
                const Spacer(),
                _OnlineStatusIndicator(
                  online: _online,
                  onRetry: _runOnlineSearch,
                ),
              ],
            ),
          ),
        ),
        _buildOnlineSection(),
      ],
    );
  }

  /// Recent searches shown when the field is empty. Each row re-runs that
  /// search; the trailing X removes it.
  Widget _buildHistory(List<String> history, SearchHistoryNotifier notifier) {
    return ListView.builder(
      itemCount: history.length,
      itemBuilder: (context, index) {
        final query = history[index];
        return ListTile(
          leading: const Icon(Icons.history),
          title: Text(query, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            tooltip: 'Remove from history',
            icon: const Icon(Icons.close),
            onPressed: () => unawaited(notifier.remove(query)),
          ),
          onTap: () {
            _controller.text = query;
            _onQueryChanged(query);
            unawaited(notifier.add(query));
          },
        );
      },
    );
  }

  Widget _buildOnlineSection() {
    final downloads = ref.watch(activeDownloadStateProvider);
    return _online.when(
      loading: () => const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(),
          ),
        ),
      ),
      error: (error, _) => SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: _SearchMessage(
            icon: Icons.cloud_off,
            title: 'YouTube is unreachable',
            message: '$error',
            action: FilledButton.tonalIcon(
              onPressed: () => unawaited(_runOnlineSearch()),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ),
        ),
      ),
      data: (results) {
        if (results.isEmpty) {
          return const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No YouTube matches'),
              ),
            ),
          );
        }
        return SliverList.builder(
          itemCount: results.length,
          itemBuilder: (context, index) {
            final track = results[index];
            return _OnlineTrackTile(
              track: track,
              // Only an audio copy counts for the audio row's offline badge.
              downloaded: downloads.trackFor(track.videoId)?.isVideo == false,
              busy: _busyVideoId == track.videoId,
              onPlay: () => unawaited(_playOnline(track)),
              onPlayVideo: () => context.push(
                '/video',
                extra: VideoArgs(
                  videos: const [],
                  initialIndex: 0,
                  onlineVideoId: track.videoId,
                ),
              ),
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

/// Tiny inline status widget for the "On YouTube" section header.
class _OnlineStatusIndicator extends ConsumerWidget {
  const _OnlineStatusIndicator({required this.online, required this.onRetry});

  final AsyncValue<List<OnlineTrack>> online;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return online.when(
      loading: () => const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      error: (_, _) => IconButton(
        tooltip: 'Retry YouTube search',
        icon: const Icon(Icons.refresh, size: 18),
        onPressed: onRetry,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      ),
      data: (_) => const SizedBox.shrink(),
    );
  }
}

class _OnlineTrackTile extends StatelessWidget {
  const _OnlineTrackTile({
    required this.track,
    required this.downloaded,
    required this.busy,
    required this.onPlay,
    required this.onPlayVideo,
    required this.onMore,
  });

  final OnlineTrack track;
  final bool downloaded;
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

    return ListTile(
      leading: CoverArt(url: track.thumbnailUrl, size: 40, borderRadius: 8),
      title: Text(
        track.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (downloaded)
            Tooltip(
              message: 'Available offline',
              child: Icon(
                Icons.offline_pin,
                size: 18,
                color: accent,
                semanticLabel: 'Available offline',
              ),
            ),
          if (downloaded) const SizedBox(width: 4),
          _ytBadge(),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert),
              onPressed: onMore,
            ),
        ],
      ),
      onTap: busy
          ? null
          : () => _showPlayFormatPopup(context, onPlay, onPlayVideo),
    );
  }

  /// YT badge for online tracks.
  Widget _ytBadge() {
    return Container(
      margin: const EdgeInsets.only(left: 4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        'YT',
        style: TextStyle(
          fontSize: 8,
          fontWeight: FontWeight.w900,
          color: Colors.red,
          letterSpacing: 0.5,
        ),
      ),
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

/// Inline identify (Shazam-style) state shown on the search page while the
/// user records and matches a song. Reuses the same flow as the dedicated
/// Identify page but renders compactly within search results.
class _IdentifyBody extends ConsumerWidget {
  const _IdentifyBody({
    required this.flow,
    required this.notifier,
    required this.onCancel,
    required this.onListenAgain,
    required this.onDismiss,
  });

  final IdentifyState flow;
  final IdentifyFlow notifier;
  final VoidCallback onCancel;
  final VoidCallback onListenAgain;

  /// Hides the panel and resets the shared flow (the X on a finished match).
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    switch (flow.status) {
      case IdentifyStatus.recording:
        return _RecordingViewCompact(elapsed: flow.elapsed, onCancel: onCancel);
      case IdentifyStatus.sending:
        return _SendingViewCompact(onCancel: onCancel);
      case IdentifyStatus.done:
        return _DoneViewCompact(
          result: flow.result!,
          onListenAgain: onListenAgain,
          onDismiss: onDismiss,
          accent: accent,
        );
      case IdentifyStatus.error:
        return _ErrorViewCompact(
          error: flow.error ?? 'Identify failed.',
          onTryAgain: onListenAgain,
          onDismiss: onDismiss,
          accent: accent,
        );
      case IdentifyStatus.idle:
        return const SizedBox.shrink();
    }
  }
}

/// Compact recording view for inline search-page display.
class _RecordingViewCompact extends StatelessWidget {
  const _RecordingViewCompact({required this.elapsed, required this.onCancel});

  final Duration elapsed;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    const maxSeconds = 10;
    final progress = (elapsed.inSeconds / maxSeconds).clamp(0.0, 1.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Icon(Icons.mic, size: 48, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 8),
        Text('Listening…', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          '${elapsed.inSeconds} s / $maxSeconds s',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(value: progress, minHeight: 6),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.close),
          label: const Text('Cancel'),
          onPressed: onCancel,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 44),
          ),
        ),
      ],
    );
  }
}

/// Compact sending view for inline search-page display.
class _SendingViewCompact extends StatelessWidget {
  const _SendingViewCompact({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 16),
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text('Identifying…', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.close),
          label: const Text('Cancel'),
          onPressed: onCancel,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 44),
          ),
        ),
      ],
    );
  }
}

/// Compact done view for inline search-page display.
class _DoneViewCompact extends ConsumerWidget {
  const _DoneViewCompact({
    required this.result,
    required this.onListenAgain,
    required this.onDismiss,
    required this.accent,
  });

  final RecognitionSuccess result;
  final VoidCallback onListenAgain;
  final VoidCallback onDismiss;
  final Color accent;

  Future<void> _playOnPc(BuildContext context, WidgetRef ref) async {
    final query = '${result.artist} ${result.title}'.trim();
    final videoId = result.youtubeVideoId;
    final connectClient = ref.read(connectClientProvider.notifier);

    // Fast path: resolve the Shazam video ID to a direct audio URL on the
    // phone, then send kind:'url' so the PC plays it immediately.
    if (videoId != null && videoId.isNotEmpty) {
      try {
        final streamResolver = ref.read(streamResolverProvider);
        final resolved = await streamResolver.resolveAudio(
          videoId,
          quality: AudioQuality.balanced128,
        );
        final audio = resolved.audio;
        if (audio != null && audio.url.isNotEmpty) {
          final urlTrackRef = <String, dynamic>{
            'kind': 'url',
            'id': audio.url,
            'videoId': videoId,
            'artist': result.artist,
            'title': result.title,
            'query': query,
            'durationMs': resolved.extraction.duration.inMilliseconds,
            if (resolved.extraction.thumbnailUrl != null &&
                resolved.extraction.thumbnailUrl!.isNotEmpty)
              'artworkUrl': resolved.extraction.thumbnailUrl,
            if (audio.headers.isNotEmpty) 'headers': audio.headers,
          };
          await connectClient.playTrackOnHost(trackRef: urlTrackRef);
          return;
        }
      } catch (_) {
        // Fall through to the youtube fallback below.
      }
    }

    // Fallback: send the YouTube video ID and let the host resolve it.
    await connectClient.playTrackOnHost(
      trackRef: {
        'kind': 'youtube',
        'id': videoId,
        'artist': result.artist,
        'title': result.title,
        'query': query,
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 60,
                    height: 60,
                    child: result.artworkUrl != null
                        ? Image.network(
                            result.artworkUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _fallbackArtwork(accent),
                          )
                        : _fallbackArtwork(accent),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (result.artist.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          result.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                      if (result.album.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          result.album,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                      if (result.score > 0) ...[
                        const SizedBox(height: 6),
                        Text(
                          '(${(result.score * 100).round()}% match)',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: onDismiss,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.video_library_outlined),
          label: const Text('Find on YouTube'),
          onPressed: () {
            final query = '${result.artist} ${result.title}'.trim();
            if (query.isNotEmpty) {
              onDismiss();
              context.pushNamed('search', queryParameters: {'q': query});
            }
          },
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 44),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.computer),
          label: const Text('Play on PC'),
          onPressed: () => _playOnPc(context, ref),
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 44),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.replay),
          label: const Text('Listen again'),
          onPressed: onListenAgain,
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 44),
          ),
        ),
      ],
    );
  }

  Widget _fallbackArtwork(Color accent) {
    return Container(
      color: accent.withValues(alpha: 0.15),
      child: Icon(Icons.music_note, color: accent, size: 28),
    );
  }
}

/// Compact error view for inline search-page display.
class _ErrorViewCompact extends StatelessWidget {
  const _ErrorViewCompact({
    required this.error,
    required this.onTryAgain,
    required this.onDismiss,
    required this.accent,
  });

  final String error;
  final VoidCallback onTryAgain;
  final VoidCallback onDismiss;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 20),
            onPressed: onDismiss,
          ),
        ),
        const SizedBox(height: 8),
        Icon(
          Icons.error_outline,
          size: 48,
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(height: 8),
        Text(
          error,
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
          onPressed: onTryAgain,
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 44),
          ),
        ),
      ],
    );
  }
}
