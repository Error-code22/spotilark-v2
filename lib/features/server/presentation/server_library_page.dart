/// Server library screen: browse/search a connected self-hosted music server
/// (Home / School laptop) and play its tracks through the existing audio
/// engine.
///
/// Discovered from Settings ("Music server" → "Open library") and from the
/// Library head menu. Requires an active/reachable server profile; otherwise
/// shows an empty or error state that never touches local/YouTube playback.
library server_library_page;

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_toast.dart';
import '../../../core/utils/format.dart';
import '../../playback/data/playback_providers.dart';
import '../data/server_api_client.dart';
import '../data/server_models.dart';
import '../data/server_providers.dart';

/// The library tab: tracks list or albums grid.
enum ServerLibraryTab { tracks, albums }

/// Screen for browsing the active server's library.
class ServerLibraryPage extends ConsumerStatefulWidget {
  const ServerLibraryPage({super.key});

  static const routeName = 'server-library';

  @override
  ConsumerState<ServerLibraryPage> createState() => _ServerLibraryPageState();
}

class _ServerLibraryPageState extends ConsumerState<ServerLibraryPage> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  ServerLibraryTab _tab = ServerLibraryTab.tracks;

  /// Currently opened album (null = browsing all tracks / albums).
  ServerAlbum? _viewingAlbum;
  List<ServerTrack> _viewingAlbumTracks = const [];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Reload when the active server changes (e.g. switched in Settings).
    ref.listen(serverControllerProvider, (_, next) {
      if (!mounted) return;
      ref.read(serverLibraryProvider.notifier).loadFirst();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(serverLibraryProvider.notifier).loadFirst();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  ServerProfile? get _active => ref.read(serverControllerProvider).activeProfile;

  /// Tracks currently shown: album tracks when viewing an album, else the
  /// tab's loaded list.
  List<ServerTrack> get _shownTracks {
    if (_viewingAlbum != null) return _viewingAlbumTracks;
    return _tab == ServerLibraryTab.tracks
        ? ref.read(serverLibraryProvider).tracks
        : const <ServerTrack>[];
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    if (currentScroll >= maxScroll - 200) {
      ref.read(serverLibraryProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(serverControllerProvider);
    final active = state.activeProfile;
    final libState = ref.watch(serverLibraryProvider);
    final notifier = ref.read(serverLibraryProvider.notifier);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final colors = Theme.of(context).colorScheme;

    // No profiles configured at all.
    if (state.profiles.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Server library')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.router_outlined, size: 64, color: accent),
              const SizedBox(height: 16),
              Text(
                'No music server',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'Add your Home or School laptop server in Settings, then open '
                'its library here.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              FilledButton(
                key: const ValueKey('server-library-add-server'),
                onPressed: () => context.go('/server-settings'),
                child: const Text('Add server'),
              ),
            ],
          ),
        ),
      );
    }

    // Profiles exist but none reachable.
    if (state.isOffline && active == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Server library')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 64, color: colors.error),
              const SizedBox(height: 16),
              Text(
                'Can\'t reach any server',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                state.error ?? 'Check Tailscale/Wi-Fi.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const ValueKey('server-library-retry'),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
                onPressed: () =>
                    ref.read(serverControllerProvider.notifier).connect(),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => context.go('/server-settings'),
                child: const Text('Open server settings'),
              ),
            ],
          ),
        ),
      );
    }

    // Connected: build the library content.
    final title = _viewingAlbum == null
        ? (state.activeServerName ?? 'Server library')
        : _viewingAlbum!.name;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: _viewingAlbum == null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _viewingAlbum = null),
              ),
        bottom: _viewingAlbum == null
            ? PreferredSize(
                preferredSize: const Size.fromHeight(100),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Column(
                    children: [
                      TextField(
                        key: const ValueKey('server-library-search'),
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: 'Search library…',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchController.clear();
                                    notifier.setQuery('');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: colors.surfaceContainerHighest,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 0,
                          ),
                        ),
                        onChanged: notifier.setQuery,
                      ),
                      const SizedBox(height: 8),
                      ToggleButtons(
                        key: const ValueKey('server-library-tabs'),
                        isSelected: <bool>[
                          _tab == ServerLibraryTab.tracks,
                          _tab == ServerLibraryTab.albums,
                        ],
                        onPressed: (int index) {
                          setState(() {
                            _tab = index == 0
                                ? ServerLibraryTab.tracks
                                : ServerLibraryTab.albums;
                          });
                          notifier.loadFirst();
                        },
                        children: const <Widget>[
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.music_note, size: 20),
                                SizedBox(width: 6),
                                Text('Tracks'),
                              ],
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.album, size: 20),
                                SizedBox(width: 6),
                                Text('Albums'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )
            : null,
      ),
      body: _buildBody(context, state, libState, notifier, accent),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ServerControllerState state,
    ServerLibraryState libState,
    ServerLibraryNotifier notifier,
    Color accent,
  ) {
    // Error state
    if (libState.error != null && !libState.isLoading && _shownTracks.isEmpty) {
      return _ErrorView(
        message: libState.error!,
        onRetry: notifier.retry,
        onSettings: () => context.go('/server-settings'),
      );
    }

    // Empty state (loaded but no items)
    if (!libState.isLoading && _shownTracks.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(_tab == ServerLibraryTab.tracks
                ? Icons.music_off
                : Icons.library_music_outlined,
                size: 64, color: accent),
            const SizedBox(height: 16),
            Text(
              'No ${_tab == ServerLibraryTab.tracks ? 'tracks' : 'albums'}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Try searching or switch to the other view.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    // Content with items
    return RefreshIndicator(
      key: const ValueKey('server-library-refresh'),
      onRefresh: notifier.loadFirst,
      child: _tab == ServerLibraryTab.albums && _viewingAlbum == null
          ? _buildAlbumsGrid(context, libState, notifier, accent)
          : _buildTracksList(context, libState, notifier, accent),
    );
  }

  /// Tracks list (browse-all or inside an opened album).
  Widget _buildTracksList(
    BuildContext context,
    ServerLibraryState libState,
    ServerLibraryNotifier notifier,
    Color accent,
  ) {
    final tracks = _shownTracks;
    return ListView.builder(
      controller: _scrollController,
      itemCount: tracks.isEmpty ? 0 : tracks.length + 1,
      itemBuilder: (context, index) {
        if (index >= tracks.length) {
          return _buildFooter(context, libState, notifier, accent);
        }
        final track = tracks[index];
        final server = _active!;
        return _ServerTrackTile(
          key: ValueKey('server-library-track-${track.id}'),
          track: track,
          server: server,
          accent: accent,
          onTap: () => _playTrack(index, server),
          onAlbumTap: () => _openAlbumByTrack(track, server),
        );
      },
    );
  }

  /// Albums grid.
  Widget _buildAlbumsGrid(
    BuildContext context,
    ServerLibraryState libState,
    ServerLibraryNotifier notifier,
    Color accent,
  ) {
    return GridView.builder(
      controller: _scrollController,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 300,
        childAspectRatio: 0.82,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      padding: const EdgeInsets.all(12),
      itemCount: libState.albums.length + 1,
      itemBuilder: (context, index) {
        if (index >= libState.albums.length) {
          return _buildFooter(context, libState, notifier, accent);
        }
        final album = libState.albums[index];
        final server = _active!;
        return _ServerAlbumCard(
          key: ValueKey('server-library-album-${album.id}'),
          album: album,
          server: server,
          accent: accent,
          onTap: () => _openAlbum(album, server),
        );
      },
    );
  }

  Widget _buildFooter(
    BuildContext context,
    ServerLibraryState libState,
    ServerLibraryNotifier notifier,
    Color accent,
  ) {
    if (libState.loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Text('Loading more…'),
            ],
          ),
        ),
      );
    }
    if (!libState.hasMore) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Text(
            'End of list',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  /// Opens one album's tracks (same page, back via the app bar arrow).
  Future<void> _openAlbum(ServerAlbum album, ServerProfile server) async {
    try {
      final items =
          await ref.read(serverApiClientProvider).fetchAlbumTracks(server, album.id);
      if (!mounted) return;
      setState(() {
        _viewingAlbum = album;
        _viewingAlbumTracks = items;
      });
    } on ServerApiException catch (e) {
      if (mounted) showPillToast(context, e.message);
    } catch (_) {
      if (mounted) showPillToast(context, 'Failed to load album tracks.');
    }
  }

  /// Opens the album that a track belongs to (best-effort via album fetch).
  Future<void> _openAlbumByTrack(ServerTrack track, ServerProfile server) async {
    // Albums are keyed by id; we don't know the album id from a track row
    // here, so fall back to showing a search for the album name.
    if (!mounted) return;
    showPillToast(context, 'Album detail not available for this track.');
  }

  /// Starts playback of the loaded tracks beginning at [startIndex] through
  /// the existing audio engine. Server items carry a `server:` id (no numeric
  /// track id extra, so play-count writes are skipped) and the stream URL in
  /// extras, with the token embedded in the URL query.
  Future<void> _playTrack(int startIndex, ServerProfile server) async {
    final tracks = _shownTracks;
    if (tracks.isEmpty) return;
    try {
      final handler = ref.read(audioHandlerProvider);
      final items = tracks
          .map((t) => _serverMediaItem(t, server))
          .toList(growable: false);
      final start = startIndex.clamp(0, items.length - 1);
      await handler.setQueueAndPlay(items, startIndex: start);
      if (mounted) {
        showPillToast(context, 'Playing on ${server.name}.');
      }
    } catch (_) {
      if (mounted) showPillToast(context, 'Couldn\'t start playback.');
    }
  }

  /// Builds a [MediaItem] for a server track.
  MediaItem _serverMediaItem(ServerTrack track, ServerProfile server) {
    return MediaItem(
      id: 'server:${track.id}',
      title: track.title,
      artist: track.artist.isEmpty ? null : track.artist,
      album: track.album.isEmpty ? null : track.album,
      duration: track.durationMs > 0
          ? Duration(milliseconds: track.durationMs)
          : null,
      artUri: track.artId != null
          ? Uri.parse(ServerApiClient.artUrl(server.baseUrl, track.artId!, server.token))
          : null,
      extras: {
        'streamUrl': ServerApiClient.streamUrl(server.baseUrl, track.id, server.token),
        'source': 'server',
        'serverTrackId': track.id,
        if (track.artId != null) 'serverArtId': track.artId!,
      },
    );
  }
}

/// Individual track row in the server library list.
class _ServerTrackTile extends StatelessWidget {
  const _ServerTrackTile({
    super.key,
    required this.track,
    required this.server,
    required this.accent,
    required this.onTap,
    this.onAlbumTap,
  });

  final ServerTrack track;
  final ServerProfile server;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback? onAlbumTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final subtitle =
        '${track.artist.isEmpty ? 'Unknown artist' : track.artist} · ${track.album}';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      onTap: onTap,
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: track.hasArt
            ? ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.network(
                  ServerApiClient.artUrl(server.baseUrl, track.artId!, server.token),
                  fit: BoxFit.cover,
                  width: 48,
                  height: 48,
                  errorBuilder: (context, exception, stackTrace) => Icon(
                        Icons.music_note, color: accent, size: 24),
                ),
              )
            : Center(child: Icon(Icons.music_note, color: accent, size: 24)),
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
      ),
      trailing: Text(
        formatDurationMs(track.durationMs),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}

/// Individual album card in the server library grid.
class _ServerAlbumCard extends StatelessWidget {
  const _ServerAlbumCard({
    super.key,
    required this.album,
    required this.server,
    required this.accent,
    required this.onTap,
  });

  final ServerAlbum album;
  final ServerProfile server;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (album.hasArt)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  ServerApiClient.artUrl(server.baseUrl, album.artId!, server.token),
                  height: 150,
                  fit: BoxFit.cover,
                  errorBuilder: (context, exception, stackTrace) => Icon(Icons.album, color: accent, size: 40),
                ),
              )
            else
              Container(
                height: 150,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.album, color: accent, size: 40),
              ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    album.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    album.artist.isEmpty ? 'Unknown artist' : album.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${album.trackCount} track${album.trackCount == 1 ? '' : 's'}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Error view with retry and settings buttons.
class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
    this.onSettings,
  });

  final String message;
  final Future<void> Function() onRetry;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: colors.error),
            const SizedBox(height: 16),
            Text(
              'Couldn\'t load',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
              onPressed: onRetry,
            ),
            if (onSettings != null) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: onSettings,
                child: const Text('Open server settings'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Library state for the server library notifier.
class ServerLibraryState {
  const ServerLibraryState({
    this.tab = ServerLibraryTab.tracks,
    this.tracks = const <ServerTrack>[],
    this.albums = const <ServerAlbum>[],
    this.total = 0,
    this.tracksNextCursor,
    this.albumsNextCursor,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.query = '',
  });

  final ServerLibraryTab tab;
  final List<ServerTrack> tracks;
  final List<ServerAlbum> albums;
  final int total;
  final String? tracksNextCursor;
  final String? albumsNextCursor;
  final bool loading;
  final bool loadingMore;
  final String? error;
  final String query;

  bool get isLoading => loading || loadingMore;
  String? get nextCursor =>
      tab == ServerLibraryTab.tracks ? tracksNextCursor : albumsNextCursor;
  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  ServerLibraryState copyWith({
    ServerLibraryTab? tab,
    List<ServerTrack>? tracks,
    List<ServerAlbum>? albums,
    int? total,
    String? tracksNextCursor,
    bool clearTracksNextCursor = false,
    String? albumsNextCursor,
    bool clearAlbumsNextCursor = false,
    bool? loading,
    bool? loadingMore,
    String? error,
    bool clearError = false,
    String? query,
  }) {
    return ServerLibraryState(
      tab: tab ?? this.tab,
      tracks: tracks ?? this.tracks,
      albums: albums ?? this.albums,
      total: total ?? this.total,
      tracksNextCursor: clearTracksNextCursor
          ? null
          : tracksNextCursor ?? this.tracksNextCursor,
      albumsNextCursor: clearAlbumsNextCursor
          ? null
          : albumsNextCursor ?? this.albumsNextCursor,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      error: clearError ? null : error ?? this.error,
      query: query ?? this.query,
    );
  }
}

/// Notifier for browsing the active server's library.
class ServerLibraryNotifier extends Notifier<ServerLibraryState> {
  Timer? _debounceTimer;

  ServerApiClient get _api => ref.read(serverApiClientProvider);

  @override
  ServerLibraryState build() {
    ref.onDispose(() => _debounceTimer?.cancel());
    return const ServerLibraryState();
  }

  ServerProfile? get _active => ref.read(serverControllerProvider).activeProfile;

  /// Loads the first page of the current tab (or a fresh search).
  Future<void> loadFirst() async {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    final active = _active;
    if (active == null) {
      state = state.copyWith(
        error: null,
        tracks: const [],
        albums: const [],
        tracksNextCursor: null,
        albumsNextCursor: null,
      );
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    if (state.tab == ServerLibraryTab.tracks) {
      state = state.copyWith(tracksNextCursor: null);
    } else {
      state = state.copyWith(albumsNextCursor: null);
    }
    try {
      if (state.tab == ServerLibraryTab.tracks) {
        final page = await _api.fetchTracks(
          active,
          query: state.query,
          cursor: null,
          limit: 100,
        );
        if (!ref.mounted) return;
        state = state.copyWith(
          tracks: page.items,
          total: page.total,
          tracksNextCursor: page.nextCursor,
          loading: false,
          loadingMore: false,
        );
      } else {
        final page = await _api.fetchAlbums(
          active,
          query: state.query,
          cursor: null,
          limit: 50,
        );
        if (!ref.mounted) return;
        state = state.copyWith(
          albums: page.items,
          total: page.total,
          albumsNextCursor: page.nextCursor,
          loading: false,
          loadingMore: false,
        );
      }
    } on ServerApiException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: _mapError(e.message),
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: 'Couldn\'t load the library.',
      );
    }
  }

  /// Loads the next page using the stored cursor.
  Future<void> loadMore() async {
    if (state.loadingMore || !state.hasMore) return;
    final active = _active;
    if (active == null) return;

    state = state.copyWith(loadingMore: true, clearError: true);
    try {
      if (state.tab == ServerLibraryTab.tracks) {
        final page = await _api.fetchTracks(
          active,
          query: state.query,
          cursor: state.tracksNextCursor,
          limit: 100,
        );
        if (!ref.mounted) return;
        state = state.copyWith(
          tracks: [...state.tracks, ...page.items],
          tracksNextCursor: page.nextCursor,
          loadingMore: false,
        );
      } else {
        final page = await _api.fetchAlbums(
          active,
          query: state.query,
          cursor: state.albumsNextCursor,
          limit: 50,
        );
        if (!ref.mounted) return;
        state = state.copyWith(
          albums: [...state.albums, ...page.items],
          albumsNextCursor: page.nextCursor,
          loadingMore: false,
        );
      }
    } on ServerApiException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loadingMore: false,
        error: _mapError(e.message),
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loadingMore: false,
        error: 'Couldn\'t load more.',
      );
    }
  }

  /// Updates the search query. Debounced 300 ms; resets cursor on change.
  void setQuery(String query) {
    _debounceTimer?.cancel();
    final trimmed = query.trim();
    if (trimmed == state.query) return;
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!ref.mounted) return;
      state = state.copyWith(query: trimmed);
      loadFirst();
    });
  }

  /// Retries the last failed operation.
  Future<void> retry() async {
    if (state.isLoading) return;
    await loadFirst();
  }

  String _mapError(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('token was rejected') || lower.contains('unauthorized')) {
      return 'Server token was rejected. Check the token in Settings.';
    }
    if (lower.contains("can't reach") ||
        lower.contains('took too long') ||
        lower.contains('timeout') ||
        lower.contains('unreachable')) {
      return "Can't reach the server. Check Tailscale/Wi-Fi.";
    }
    if (lower.contains('not found')) {
      return 'The requested item was not found on the server.';
    }
    return 'Couldn\'t load the library.';
  }
}

final serverLibraryProvider =
    NotifierProvider<ServerLibraryNotifier, ServerLibraryState>(
  ServerLibraryNotifier.new,
);
