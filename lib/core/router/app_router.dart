import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/connect/presentation/connect_screen.dart';
import '../../features/connect/presentation/remote_library_page.dart';
import '../../features/library/presentation/continue_listening_screen.dart';
import '../../features/library/presentation/duplicate_finder_screen.dart';
import '../../features/library/presentation/group_tracks_screen.dart';
import '../../features/library/presentation/hidden_video_folders_screen.dart';
import '../../features/library/presentation/main_screen.dart';
import '../../features/library/presentation/media_info_screen.dart';
import '../../features/library/presentation/playlist_detail_screen.dart';
import '../../features/library/presentation/smart_tracks_screen.dart';
import '../../features/library/presentation/video_folders_screen.dart';
import '../../features/library/presentation/smart_playlists_screen.dart';
import '../../features/memories/presentation/memories_screen.dart';
import '../../features/downloads/presentation/downloads_screen.dart';
import '../../features/feedback/presentation/feedback_screen.dart';
import '../../features/identify/presentation/identify_page.dart';
import '../../features/identify/presentation/track_detail_page.dart';
import '../../features/live/live_screen.dart';
import '../../features/search/presentation/search_screen.dart';
import '../../features/settings/presentation/about_screen.dart';
import '../../features/settings/presentation/audio_effects_screen.dart';
import '../../features/settings/presentation/audio_quality_screen.dart';
import '../../features/settings/presentation/hidden_files_screen.dart';
import '../../features/settings/presentation/library_settings_screen.dart';
import '../../features/settings/presentation/listening_stats_screen.dart';
import '../../features/settings/presentation/lyrics_settings_screen.dart';
import '../../features/settings/presentation/playback_settings_screen.dart';
import '../../features/settings/presentation/removed_songs_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/settings/presentation/ytdlp_screen.dart';
import '../../features/settings/presentation/theme_screen.dart';
import '../../features/streaming/presentation/stream_test_screen.dart';
import '../../features/video/presentation/video_player_screen.dart';
import '../../features/server/presentation/server_settings_page.dart';
import '../../features/server/presentation/server_library_page.dart';

import '../db/app_database.dart' show AlbumTracks, ArtistTracks, FolderTracks;

/// Route table — one file, the single source of navigation truth (PLAN.md §2.5).
///
/// M4: the six-tab host at /library plus the three group detail screens
/// (Lark's artist/album/folder playlist fragments). Deep links map 1:1 to
/// paths here, mirroring Lark's URI scheme.
/// Maps custom-scheme deep links received from the OS (`spotilark://live?...`)
/// onto the router's `/live` route. Flutter passes the raw intent URI as the
/// initial platform route, whose `host` would otherwise be matched as `/`.
String? spotilarkDeepLinkRedirect(Uri uri) {
  if (uri.scheme != 'spotilark') return null;
  final host = uri.host.toLowerCase();
  final path = uri.path.toLowerCase();
  if (host == 'live' || host == 'join' || path == '/live' || path == '/join') {
    final query = uri.hasQuery ? '?${uri.query}' : '';
    return '/live$query';
  }
  return '/library';
}

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/library',
    redirect: (_, state) => spotilarkDeepLinkRedirect(state.uri),
    routes: [
      GoRoute(
        path: '/library',
        name: 'library',
        builder: (_, _) => const MainScreen(),
      ),
      // M7 — Lark's MainProcessVideoPlayerActivity as a route. The Videos
      // tab passes the full sorted list + index (prev/next walks the tab's
      // order). Defensive: a hand-typed deep link has no extra — the screen
      // renders its error state instead of crashing (M8 gives /video an
      // id-based form).
      GoRoute(
        path: '/video',
        name: 'video',
        builder: (_, state) => VideoPlayerScreen(
          args: state.extra as VideoArgs? ?? VideoArgs.empty,
        ),
      ),
      // Lark's separate "Video folders" activity, reached from the round
      // folder button above the Videos grid. The detail route keeps the
      // clicked folder as the player's queue.
      GoRoute(
        path: '/video-folders',
        name: 'video-folders',
        builder: (_, _) => const VideoFoldersScreen(),
      ),
      GoRoute(
        path: '/hidden-video-folders',
        name: 'hidden-video-folders',
        builder: (_, _) => const HiddenVideoFoldersScreen(),
      ),
      GoRoute(
        path: '/video-folder',
        name: 'video-folder',
        builder: (_, state) =>
            VideoFolderScreen(path: state.extra as String? ?? ''),
      ),
      GoRoute(
        path: '/artist',
        name: 'artist',
        builder: (_, state) => GroupTracksScreen(
          title: state.extra as String? ?? 'Unknown artist',
          query: ArtistTracks(state.extra as String? ?? ''),
        ),
      ),
      GoRoute(
        path: '/album',
        name: 'album',
        builder: (_, state) => GroupTracksScreen(
          title: state.extra as String? ?? 'Unknown album',
          query: AlbumTracks(state.extra as String? ?? ''),
        ),
      ),
      GoRoute(
        path: '/folder',
        name: 'folder',
        builder: (_, state) => GroupTracksScreen(
          title: state.extra as String? ?? 'Folder',
          query: FolderTracks(state.extra as String? ?? ''),
        ),
      ),
      // M8b — Lark's LocalPlaylistFragment (§17.1). The id lives in the
      // path so deep links work; a hand-typed bad id renders the screen's
      // "not found" state instead of crashing.
      GoRoute(
        path: '/playlist/:id',
        name: 'playlist',
        builder: (_, state) => PlaylistDetailScreen(
          playlistId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1,
        ),
        routes: [
          // Lark's fragment_add_songs (§17.1) — child route, so Back from
          // it returns to the detail screen.
          GoRoute(
            path: 'add',
            name: 'playlist-add',
            builder: (_, state) => PlaylistAddSongsScreen(
              playlistId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1,
            ),
          ),
        ],
      ),
      // M8f — local search over the loaded library (Lark's head magnifier).
      // v7 — the two smart playlists and read-only media info.
      GoRoute(
        path: '/favorites',
        name: 'favorites',
        builder: (_, _) =>
            const SmartTracksScreen(kind: SmartTrackList.favorites),
      ),
      GoRoute(
        path: '/recent',
        name: 'recent',
        builder: (_, _) =>
            const SmartTracksScreen(kind: SmartTrackList.recentlyPlayed),
      ),
      GoRoute(
        path: '/continue',
        name: 'continue',
        builder: (_, _) => const ContinueListeningScreen(),
      ),
      // M12 — Memories: "On this day, you were listening to..."
      GoRoute(
        path: '/memories',
        name: MemoriesScreen.routeName,
        builder: (_, _) => const MemoriesScreen(),
      ),
      // M12 — Smart Playlists: rule-based playlists that auto-populate
      GoRoute(
        path: '/smartPlaylists',
        name: SmartPlaylistsPage.routeName,
        builder: (_, _) => const SmartPlaylistsPage(),
      ),
      GoRoute(
        path: '/media/:id',
        name: 'media-info',
        builder: (_, state) => MediaInfoScreen(
          trackId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1,
        ),
      ),
      // M8f — local search over the loaded library (Lark's head magnifier).
      GoRoute(
        path: '/search',
        name: 'search',
        // `?q=` turns the screen into a targeted search ("More from <artist>").
        builder: (_, state) =>
            SearchScreen(initialQuery: state.uri.queryParameters['q'] ?? ''),
      ),
      // M11 — Identify: record a clip on the phone, ask the paired PC.
      GoRoute(
        path: '/identify',
        name: IdentifyPage.routeName,
        builder: (_, _) => const IdentifyPage(),
      ),
      // M13 — Live rooms: LAN Nearby list, one-tap join, host/guest views.
      GoRoute(
        path: '/live',
        name: 'live',
        builder: (_, _) => const LiveScreen(),
      ),
      // Deep link entry point for live invites (Android intent-filter for spotilark://live).
      // Redirects to /live preserving query parameters (code, host, port, kind).
      GoRoute(
        path: '/join',
        name: 'live-join',
        redirect: (_, state) => '/live${state.uri.query.isEmpty ? '' : '?${state.uri.query}'}',
      ),
      // M11 — Phone track detail page (from remote library or identify match).
      GoRoute(
        path: '/track/:id',
        name: 'track',
        builder: (_, state) => TrackDetailPage(
          trackId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1,
        ),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (_, _) => const SettingsScreen(),
        routes: [
          // Session 26 — the About page (version/build/licenses) is a child
          // route so Back returns to Settings, matching every other sub-page.
          GoRoute(
            path: 'theme',
            name: 'settings-theme',
            builder: (_, _) => const ThemeScreen(),
          ),
          // Connect v1 — LAN phone remote. Desktop hosts; Android connects.
          GoRoute(
            path: 'connect',
            name: 'settings-connect',
            builder: (_, _) => const ConnectScreen(),
            routes: [
              // M12 P1b — browse paired host's library (phone-side).
              GoRoute(
                path: 'remote-library',
                name: 'settings-connect-remote-library',
                builder: (_, _) => const RemoteLibraryPage(),
              ),
            ],
          ),
          GoRoute(
            path: 'about',
            name: 'settings-about',
            builder: (_, _) => const AboutScreen(),
          ),
          // Bug reports / feature requests with optional screenshots.
          GoRoute(
            path: 'feedback',
            name: 'settings-feedback',
            builder: (_, _) => const FeedbackScreen(),
          ),
          GoRoute(
            path: 'removed',
            name: 'settings-removed',
            builder: (_, _) => const RemovedSongsScreen(),
          ),
          GoRoute(
            path: 'hidden-files',
            name: 'settings-hidden-files',
            builder: (_, _) => const HiddenFilesScreen(),
          ),
          GoRoute(
            path: 'stats',
            name: 'settings-stats',
            builder: (_, _) => const ListeningStatsScreen(),
          ),
          // Dependency-free cleanup: group rows by title/artist/length and
          // hide the copies. Nothing on disk is touched.
          GoRoute(
            path: 'duplicates',
            name: 'settings-duplicates',
            builder: (_, _) => const DuplicateFinderScreen(),
          ),
          // Playback: speed + sleep timer (persisted via playbackSpeedProvider).
          GoRoute(
            path: 'playback',
            name: 'settings-playback',
            builder: (_, _) => const PlaybackSettingsScreen(),
          ),
          // Audio Effects: EQ, bass boost, virtualizer (bound to eqControllerProvider).
          GoRoute(
            path: 'eq',
            name: 'settings-eq',
            builder: (_, _) => const AudioEffectsScreen(),
          ),
          // Audio Quality: read-only info about streaming/download behaviour.
          GoRoute(
            path: 'quality',
            name: 'settings-quality',
            builder: (_, _) => const AudioQualityScreen(),
          ),
          // Library: scan filter + links to hidden/removed/duplicates/stats + rescan.
          GoRoute(
            path: 'library',
            name: 'settings-library',
            builder: (_, _) => const LibrarySettingsScreen(),
          ),
          // Lyrics: online toggle + source list (no AI/Groq in this build).
          GoRoute(
            path: 'lyrics',
            name: 'settings-lyrics',
            builder: (_, _) => const LyricsSettingsScreen(),
          ),
          // Desktop tool management (yt-dlp). Android never shows it.
          GoRoute(
            path: 'ytdlp',
            name: 'settings-ytdlp',
            builder: (_, _) => const YtDlpScreen(),
          ),
          // Offline audio copies (desktop until NewPipe exposes downloads).
          GoRoute(
            path: 'downloads',
            name: 'settings-downloads',
            builder: (_, _) => const DownloadsScreen(),
          ),
          if (kDebugMode)
            GoRoute(
              path: 'stream-test',
              name: 'settings-stream-test',
              builder: (_, _) => const StreamTestScreen(),
            ),
        ],
      ),
      // Self-hosted music server (Home / School laptops).
      GoRoute(
        path: '/server-settings',
        name: ServerSettingsPage.routeName,
        builder: (_, _) => const ServerSettingsPage(),
      ),
      GoRoute(
        path: '/server-library',
        name: ServerLibraryPage.routeName,
        builder: (_, _) => const ServerLibraryPage(),
      ),
    ],
    errorBuilder: (_, _) => const _NotFoundScreen(),
  );
});

class _NotFoundScreen extends StatelessWidget {
  const _NotFoundScreen();

  @override
  Widget build(BuildContext context) {
    return const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: Text('Screen not found')),
    );
  }
}
