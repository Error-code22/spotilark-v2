import 'dart:async';
import 'dart:convert';

import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;

import 'package:http/http.dart' as http;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/platform/windows_video_thumb.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/db/app_settings_store.dart';
import '../../../../core/db/database_provider.dart';
import '../../../../core/db/library_sort.dart';
import '../../streaming/online_playlist.dart';
import '../../streaming/online_search.dart';
import '../../streaming/stream_models.dart';
import 'album_art_cache.dart';
import 'album_art_source.dart';
import 'cover_art_eligibility.dart';
import 'cover_art_providers.dart';
import 'file_system_scanner.dart';
import 'library_repository.dart';
import 'library_scanner.dart';
import 'media_store_channel.dart';
import 'scan_roots.dart';

/// The one place the platform channel is constructed.
final mediaStoreChannelProvider = Provider<MediaStoreChannel>((ref) {
  return MediaStoreChannel();
});

/// The cover-art cache, kept in the app's data directory.
///
/// The bytes live next to the database, never next to the music: Spotilark
/// never writes into the user's library folders.
final albumArtCacheProvider = Provider<AlbumArtCache>((ref) {
  return AlbumArtCache.lazy(() async {
    final root = await getApplicationSupportDirectory();
    return Directory(AlbumArtCache.folderNameIn(root.path));
  });
});

/// The scanner for this platform.
///
/// Android reads MediaStore through the platform channel; every other
/// platform walks the folders in [scanRootsProvider] with the pure-Dart
/// filesystem scanner. The rest of the app never branches on the platform.
final libraryScannerProvider = Provider<LibraryScanner>((ref) {
  if (Platform.isAndroid) {
    return MediaStoreLibraryScanner(ref.watch(mediaStoreChannelProvider));
  }
  return FileSystemLibraryScanner(
    roots: ref.watch(scanRootsProvider),
    artCache: ref.watch(albumArtCacheProvider),
  );
});

/// Thumbnail cache for desktop videos (`<app data>/video_thumbs`).
///
/// Separate from [albumArtCacheProvider] so video keys (track row ids) can
/// never collide with album art ids and the folder can be wiped on its own.
/// Both share the same 256 MiB budget and oldest-first prune.
final videoThumbCacheProvider = Provider<AlbumArtCache>((ref) {
  return AlbumArtCache.lazy(() async {
    final root = await getApplicationSupportDirectory();
    return Directory(p.join(root.path, 'video_thumbs'));
  });
});

/// Where cover art comes from.
///
/// Android serves it from MediaStore; desktop reads the app-data cache the
/// filesystem scanner filled while it walked the folders and extracts video
/// thumbnails on demand into [videoThumbCacheProvider].
final albumArtSourceProvider = Provider<AlbumArtSource>((ref) {
  if (Platform.isAndroid) {
    // MediaStore first; catalog covers backfilled into the app-data cache
    // are the fallback for albums with no embedded MediaStore art.
    return FallbackAlbumArtSource([
      MediaStoreAlbumArtSource(ref.watch(mediaStoreChannelProvider)),
      CachedAlbumArtSource(ref.watch(albumArtCacheProvider)),
    ]);
  }
  return CachedAlbumArtSource(
    ref.watch(albumArtCacheProvider),
    videoCache: ref.watch(videoThumbCacheProvider),
    videoPath: (videoId) async {
      final track = await ref.read(libraryRepositoryProvider).fetchTrack(videoId);
      if (track == null || !track.isVideo) return null;
      final folder = track.folderPath;
      if (folder.isEmpty || folder == '/') return '/${track.fileName}';
      return p.join(folder, track.fileName);
    },
    videoThumbExtractor: Platform.isWindows
        ? (path) => windowsVideoThumbnail(path)
        : null,
  );
});

/// Repository = DB + scanner, both injected from providers so tests can
/// override either one.
final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(
    ref.watch(databaseProvider),
    ref.watch(libraryScannerProvider),
    // MediaStore is Android-only: on desktop there is nowhere to write tag
    // edits back to, and the repository says so instead of pretending.
    mediaStore: Platform.isAndroid
        ? ref.watch(mediaStoreChannelProvider)
        : null,
    rootsAvailable: Platform.isAndroid
        ? null
        : () => ref.read(scanRootsProvider).isNotEmpty,
  );
});

/// What the library screen is currently doing — scan in progress, needs
/// permission, etc. Kept separate from the track stream so a scan never
/// blanks the list the user is already reading.
enum LibraryStatus {
  idle,
  scanning,
  permissionDenied,
  empty,

  /// Desktop with no folder configured to scan.
  noFolders,

  error,
}

class LibraryController extends Notifier<LibraryStatus> {
  @override
  LibraryStatus build() => LibraryStatus.idle;

  /// Kicks off a rescan. Never throws — failures land in [state] so the UI
  /// can show a retry instead of a red screen.
  Future<void> rescan() async {
    if (state == LibraryStatus.scanning) return; // one scan at a time
    state = LibraryStatus.scanning;

    final repo = ref.read(libraryRepositoryProvider);
    try {
      // Load directly here (not only from the provider's async restore) so the
      // very first launch scan honors an existing filter.
      final minMs = await ref.read(scanMinDurationProvider.notifier).load();
      final outcome = await repo.rescan(minAudioDurationMs: minMs);
      state =
          switch (outcome) {
                ScanOutcome.success => LibraryStatus.idle,
                ScanOutcome.empty => LibraryStatus.empty,
                ScanOutcome.noRoots => LibraryStatus.noFolders,
                ScanOutcome.permissionDenied => ScanOutcome.permissionDenied,
                ScanOutcome.error => ScanOutcome.error,
              }
              as LibraryStatus;
      if (outcome == ScanOutcome.success) {
        // Covers are a background nicety: never hold the scan status open on
        // the network. No-ops quickly when every album is already cached.
        unawaited(fetchMissingCovers());
      }
    } catch (_) {
      state = LibraryStatus.error;
    }
  }

  /// Fetches missing cover art for albums that have an albumId but no cached art.
  ///
  /// Returns the number of covers successfully fetched and cached.
  /// Never throws — failures are swallowed so the UI stays stable.
  Future<int> fetchMissingCovers() async {
    try {
      final repo = ref.read(libraryRepositoryProvider);
      final cache = ref.read(albumArtCacheProvider);
      final backfill = ref.read(coverArtBackfillProvider.notifier);

      final albums = await repo.fetchAlbumsWithArtId();
      if (albums.isEmpty) return 0;

      // Filter to only albums missing cached art, skipping untagged rows
      // (albumId <= 0, placeholder tags, voice recordings) that would pull a
      // random catalog image onto a clip.
      final jobs = <AlbumArtJob>[];
      for (final album in albums) {
        if (!isEligibleCoverArtJob(
          albumId: album.albumId,
          album: album.album,
          artist: album.artist,
          title: album.sampleTitle,
        )) {
          continue;
        }
        final existing = await cache.read(album.albumId);
        if (existing == null || existing.isEmpty) {
          jobs.add(
            AlbumArtJob(
              albumId: album.albumId,
              album: album.album,
              artist: album.artist.isEmpty ? null : album.artist,
              trackTitle: album.sampleTitle.isEmpty ? null : album.sampleTitle,
            ),
          );
        }
      }

      if (jobs.isEmpty) return 0;
      return await backfill.backfill(jobs);
    } catch (_) {
      return 0;
    }
  }
}

final libraryControllerProvider =
    NotifierProvider<LibraryController, LibraryStatus>(LibraryController.new);

/// Live library feed. Emits after every rescan because the underlying drift
/// table changes — the screen just rebuilds from this, no manual refresh.
final tracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchTracks();
});

/// One live track row. Used by detail/edit surfaces so an in-place favorite or
/// tag update is reflected without closing and reopening the sheet.
final trackByIdProvider = StreamProvider.autoDispose.family<Track?, int>((
  ref,
  id,
) {
  return ref.watch(libraryRepositoryProvider).watchTrack(id);
});

// ── M4: the other five tabs ────────────────────────────────────────────────

/// The six home tabs, in Lark's order (Screen-Spec §3.7). Music is the
/// default; back at any other tab returns here (Q5).
enum LibraryTab { video, music, playlists, folder, artists, albums }

/// Per-tab sort choice — persisted per-tab since M8a (Lark persists all six;
/// key `settings.sort.<tab>`, value = enum name). Restore is fire-and-forget
/// after build: a slow/failed read just means defaults for a moment, never a
/// blocked list (M6 EQ pattern).
final tabSortProvider =
    NotifierProvider<TabSortController, Map<LibraryTab, LibrarySort>>(
      TabSortController.new,
    );

class TabSortController extends Notifier<Map<LibraryTab, LibrarySort>> {
  static const _keyPrefix = 'settings.sort.';

  @override
  Map<LibraryTab, LibrarySort> build() {
    _restore();
    return const {
      LibraryTab.music: LibrarySort.aToZ,
      LibraryTab.video: LibrarySort.newest,
      LibraryTab.playlists: LibrarySort.aToZ,
      LibraryTab.folder: LibrarySort.aToZ,
      LibraryTab.artists: LibrarySort.aToZ,
      LibraryTab.albums: LibrarySort.aToZ,
    };
  }

  Future<void> _restore() async {
    try {
      final store = AppSettingsStore(ref.read(databaseProvider));
      final restored = <LibraryTab, LibrarySort>{};
      for (final tab in LibraryTab.values) {
        final name = await store.get('$_keyPrefix${tab.name}');
        final sort = LibrarySort.values.asNameMap()[name];
        if (sort != null) restored[tab] = sort;
      }
      if (restored.isEmpty) return;
      state = {...state, ...restored};
    } catch (_) {
      // Defaults stand.
    }
  }

  LibrarySort forTab(LibraryTab tab) => state[tab] ?? LibrarySort.aToZ;

  void set(LibraryTab tab, LibrarySort sort) {
    state = {...state, tab: sort};
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set('$_keyPrefix${tab.name}', sort.name).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

/// Minimum audio duration admitted by the scanner.
///
/// Defaults to 15 s so 2–5 s game/voice clips and short memos stay out of the
/// music library on a fresh install. Zero (off) is still a selectable choice.
/// Stored in milliseconds so the Kotlin filter and the Dart filter agree.
class ScanFilterController extends Notifier<int> {
  static const _key = 'settings.scan.minDurationMs';

  /// Default minimum duration: hides short clips unless the user opts out.
  static const defaultMinDurationMs = 15000;

  var _restored = false;

  @override
  int build() => defaultMinDurationMs;

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    await load();
  }

  /// Reads the value at scan time as well as for Settings. Returns the value
  /// that was successfully loaded (0 on storage failure).
  Future<int> load() async {
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      final parsed = int.tryParse(raw ?? '');
      if (parsed != null) {
        final clamped = parsed.clamp(0, 600000);
        if (clamped != state) state = clamped;
        return clamped;
      }
    } catch (_) {
      // Off stands.
    }
    return state;
  }

  void set(int milliseconds) {
    final next = milliseconds.clamp(0, 600000);
    state = next;
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, next.toString()).catchError((_) {});
    } catch (_) {
      // Session-only when storage is unavailable.
    }
  }
}

final scanMinDurationProvider = NotifierProvider<ScanFilterController, int>(
  ScanFilterController.new,
);

/// Global row density (Lark's view style). Persisted since M8a (key
/// `settings.density`).
final densityProvider = NotifierProvider<DensityController, ListDensity>(
  DensityController.new,
);

class DensityController extends Notifier<ListDensity> {
  static const _key = 'settings.density';

  @override
  ListDensity build() {
    _restore();
    return ListDensity.medium;
  }

  Future<void> _restore() async {
    try {
      final name = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      final density = ListDensity.values.asNameMap()[name];
      if (density != null && density != state) state = density;
    } catch (_) {
      // Defaults stand.
    }
  }

  void set(ListDensity density) {
    state = density;
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, density.name).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

/// Cover-art shape for library rows (Lark's default circle or the squircle).
/// Persisted since session 26 (key `settings.coverShape`). The player's morph
/// cover is NOT affected — it always keeps its rounded square.
final coverShapeProvider = NotifierProvider<CoverShapeController, CoverShape>(
  CoverShapeController.new,
);

class CoverShapeController extends Notifier<CoverShape> {
  static const _key = 'settings.coverShape';

  @override
  CoverShape build() {
    _restore();
    return CoverShape.circle;
  }

  Future<void> _restore() async {
    try {
      final name = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      final shape = CoverShape.values.asNameMap()[name];
      if (shape != null && shape != state) state = shape;
    } catch (_) {
      // Defaults stand.
    }
  }

  void set(CoverShape shape) {
    state = shape;
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, shape.name).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

/// Videos tab feed. Re-subscribes when the sort changes (tabSortProvider).
final videosProvider = StreamProvider<List<Track>>((ref) {
  final sort = ref.watch(tabSortProvider.select((s) => s[LibraryTab.video]));
  return ref
      .watch(libraryRepositoryProvider)
      .watchVideos(sort: sort ?? LibrarySort.newest);
});

/// The four choices Lark's "Folders sort" sheet offers on the Video folders
/// screen (`tabs_settings_behaviour` §3.7's video-folder variant). Deliberately
/// not the same key as the Videos grid: the two lists sort independently.
const videoFolderSortOptions = [
  LibrarySort.newest,
  LibrarySort.mostPlayed,
  LibrarySort.aToZ,
  LibrarySort.mostCount,
];

/// Video folders sort (separate from the Video tab's own sort). Persisted as
/// `settings.sort.videoFolders`.
final videoFolderSortProvider =
    NotifierProvider<VideoFolderSortController, LibrarySort>(
      VideoFolderSortController.new,
    );

class VideoFolderSortController extends Notifier<LibrarySort> {
  static const _key = 'settings.sort.videoFolders';

  @override
  LibrarySort build() {
    _restore();
    return LibrarySort.newest;
  }

  Future<void> _restore() async {
    try {
      final name = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      final sort = LibrarySort.values.asNameMap()[name];
      if (sort != null && videoFolderSortOptions.contains(sort)) state = sort;
    } catch (_) {
      // Default stands.
    }
  }

  void set(LibrarySort sort) {
    if (!videoFolderSortOptions.contains(sort)) return;
    state = sort;
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, sort.name).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

/// Video folders list (Lark's "Video folders" screen).
///
/// Hidden folders (a user choice stored as exact paths) are filtered here,
/// not in the database query: the Videos tab, folder detail and playback all
/// keep seeing the files, and a rescan can never erase the preference.
final videoFoldersProvider = StreamProvider<List<VideoFolderGroup>>((ref) {
  final sort = ref.watch(videoFolderSortProvider);
  final hidden = ref.watch(hiddenVideoFoldersProvider);
  return ref
      .watch(libraryRepositoryProvider)
      .watchVideoFolders(sort: sort)
      .map(
        (folders) => [
          for (final folder in folders)
            if (!hidden.contains(folder.path)) folder,
        ],
      );
});

/// Exact folder paths hidden from the "Video folders" card list.
///
/// Stored as a JSON `List<String>` under one `app_settings` key (which the
/// existing backup already round-trips). A path list beats a per-track flag:
/// scans rewrite every track row, and hiding tracks would also remove them
/// from the Videos tab and playback.
class HiddenVideoFoldersController extends Notifier<Set<String>> {
  static const key = 'settings.hiddenVideoFolders';

  @override
  Set<String> build() {
    _restore();
    return const {};
  }

  Future<void> _restore() async {
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(key);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final paths = decoded
          .whereType<String>()
          .where((path) => path.isNotEmpty)
          .toSet();
      if (paths.isNotEmpty) state = paths;
    } catch (_) {
      // Default (nothing hidden) stands.
    }
  }

  void hide(String path) {
    if (path.isEmpty || state.contains(path)) return;
    _write({...state, path});
  }

  void show(String path) {
    if (!state.contains(path)) return;
    _write({...state}..remove(path));
  }

  void showAll() {
    if (state.isEmpty) return;
    _write(const {});
  }

  void _write(Set<String> next) {
    state = next;
    final sorted = next.toList()..sort();
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(key, jsonEncode(sorted)).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

final hiddenVideoFoldersProvider =
    NotifierProvider<HiddenVideoFoldersController, Set<String>>(
      HiddenVideoFoldersController.new,
    );

/// Video quality for online YouTube playback. Stored as `settings.videoQuality`
/// (one of the `VideoQuality` names) so it survives restarts and is applied
/// every time an online video is opened. Defaults to 720p.
class VideoQualityController extends Notifier<VideoQuality> {
  static const key = 'settings.videoQuality';

  @override
  VideoQuality build() {
    _restore();
    return VideoQuality.p720;
  }

  Future<void> _restore() async {
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(key);
      if (raw == null || raw.isEmpty) return;
      final quality = VideoQuality.values.asNameMap()[raw];
      if (quality != null) state = quality;
    } catch (_) {
      // Default stands.
    }
  }

  void set(VideoQuality quality) {
    state = quality;
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(key, quality.name).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

final videoQualityProvider =
    NotifierProvider<VideoQualityController, VideoQuality>(
      VideoQualityController.new,
    );

/// Live videos inside one folder. autoDispose — only the open detail matters.
final videoFolderTracksProvider = StreamProvider.autoDispose
    .family<List<Track>, String>((ref, path) {
      return ref.watch(libraryRepositoryProvider).watchVideoFolderTracks(path);
    });

final artistsProvider = StreamProvider<List<ArtistGroup>>((ref) {
  final sort = ref.watch(tabSortProvider.select((s) => s[LibraryTab.artists]));
  return ref
      .watch(libraryRepositoryProvider)
      .watchArtists(sort: sort ?? LibrarySort.aToZ);
});

final albumsProvider = StreamProvider<List<AlbumGroup>>((ref) {
  final sort = ref.watch(tabSortProvider.select((s) => s[LibraryTab.albums]));
  return ref
      .watch(libraryRepositoryProvider)
      .watchAlbums(sort: sort ?? LibrarySort.aToZ);
});

final foldersProvider = StreamProvider<List<FolderGroup>>((ref) {
  final sort = ref.watch(tabSortProvider.select((s) => s[LibraryTab.folder]));
  return ref
      .watch(libraryRepositoryProvider)
      .watchFolders(sort: sort ?? LibrarySort.aToZ);
});

/// Detail-screen feed: songs inside one artist/album/folder group.
/// autoDispose — the query only matters while its screen is on top.
final groupTracksProvider = StreamProvider.autoDispose
    .family<List<Track>, GroupQuery>((ref, query) {
      return ref.watch(libraryRepositoryProvider).watchGroupTracks(query);
    });

/// Whether the Videos tab may query MediaStore video (Android 13+ needs its
/// own grant). The tab calls `ref.invalidate(videoPermissionProvider)` after
/// a grant request.
final videoPermissionProvider = FutureProvider<bool>((ref) async {
  return ref.watch(libraryRepositoryProvider).hasVideoPermission();
});

// ── M8b: playlists ────────────────────────────────────────────────────────

/// Playlists tab feed: every playlist + member count, in the tab's sort
/// order. Rename/add/remove ripple through automatically (drift watch).
final playlistsProvider = StreamProvider<List<PlaylistWithCount>>((ref) {
  final sort =
      ref.watch(tabSortProvider.select((s) => s[LibraryTab.playlists])) ??
      LibrarySort.aToZ;
  return ref.watch(libraryRepositoryProvider).watchPlaylists(sort: sort);
});

/// Detail feed: one playlist's local tracks in position order. Kept for
/// callers that only care about library rows; the unified feed is
/// [playlistEntriesProvider].
final playlistTracksProvider = StreamProvider.autoDispose
    .family<List<Track>, int>((ref, playlistId) {
      return ref
          .watch(libraryRepositoryProvider)
          .watchPlaylistTracks(playlistId);
    });

/// Detail feed: local + online rows in display order. autoDispose — only the
/// open detail screen cares.
final playlistEntriesProvider = StreamProvider.autoDispose
    .family<List<PlaylistEntry>, int>((ref, playlistId) {
      return ref
          .watch(libraryRepositoryProvider)
          .watchPlaylistEntries(playlistId);
    });

/// Playlist mutations (M8b). Held by a plain Provider — it's an action
/// holder, not state. Every method swallows failures: the drift streams
/// still show the truth, and a UI tap must never red-screen (house rule).
class PlaylistController {
  PlaylistController(this._ref);

  final Ref _ref;

  LibraryRepository get _repo => _ref.read(libraryRepositoryProvider);

  /// Creates a playlist and returns its new id — null when the name is
  /// empty after trimming or the insert failed.
  Future<int?> create(String name, {String? sourceUrl}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    try {
      return await _repo.createPlaylist(trimmed, sourceUrl: sourceUrl);
    } catch (_) {
      return null;
    }
  }

  /// Saves a fetched YouTube playlist atomically. The rows hold metadata
  /// only; each play resolves a fresh stream URL through the 6-hour cache.
  Future<int?> importOnlinePlaylist(OnlinePlaylist playlist) async {
    final name = playlist.title.trim().isEmpty
        ? 'YouTube playlist'
        : playlist.title.trim();
    try {
      final id = await _repo.createPlaylistWithEntries(
        name: name,
        sourceUrl: playlist.sourceUrl,
        entries: [
          for (final track in playlist.tracks)
            PlaylistEntryDraft.online(
              videoId: track.videoId,
              title: track.title,
              uploader: track.uploader,
              durationMs: track.duration.inMilliseconds,
              thumbnailUrl: track.thumbnailUrl,
            ),
        ],
      );
      await _persistPlaylistCover(id, playlist);
      return id;
    } catch (_) {
      return null;
    }
  }

  /// Downloads the playlist cover to app storage and records it via
  /// [LibraryRepository.setPlaylistCover]. Falls back to the first track's
  /// thumbnail when the playlist has no cover of its own. All failures are
  /// swallowed — a missing cover is never a reason to fail an import.
  Future<void> _persistPlaylistCover(
    int playlistId,
    OnlinePlaylist playlist,
  ) async {
    final coverUrl =
        playlist.thumbnailUrl ??
        (playlist.tracks.isNotEmpty
            ? playlist.tracks.first.thumbnailUrl
            : null);
    if (coverUrl == null || coverUrl.isEmpty) return;

    try {
      final bytes = await _downloadImageBytes(coverUrl);
      if (bytes == null || bytes.isEmpty) return;

      final dir = await _coverDir();
      final file = File(p.join(dir.path, 'playlist_cover_$playlistId.jpg'));
      await file.writeAsBytes(bytes, flush: true);
      await _repo.setPlaylistCover(playlistId, file.path);
    } catch (_) {
      // Cover is a nicety; never block or fail the import.
    }
  }

  /// Downloads image bytes from [url] with a short timeout. Returns null on
  /// any failure (network, bad image, storage).
  Future<Uint8List?> _downloadImageBytes(String url) async {
    try {
      final uri = Uri.parse(url);
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// App-storage directory for playlist covers. Created lazily.
  Future<Directory> _coverDir() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory(p.join(root.path, 'playlist_covers'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Saves entries resolved from a local `.m3u` file.
  ///
  /// Returns the new playlist id, or null when there is nothing to save or the
  /// insert failed. Callers report the missing-track count themselves: a
  /// partially matched playlist is still worth keeping.
  Future<int?> importLocalPlaylist({
    required String name,
    required List<PlaylistEntryDraft> entries,
  }) async {
    if (entries.isEmpty) return null;
    final trimmed = name.trim();
    try {
      return await _repo.createPlaylistWithEntries(
        name: trimmed.isEmpty ? 'Imported playlist' : trimmed,
        entries: entries,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> rename(int id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    try {
      await _repo.renamePlaylist(id, trimmed);
    } catch (_) {
      // Previous name stands.
    }
  }

  Future<void> delete(int id) async {
    try {
      await _repo.deletePlaylist(id);
    } catch (_) {
      // Row stays; stream still truth.
    }
  }

  /// `true` = inserted, `false` = already present, `null` = write failed.
  Future<bool?> addTracks(int playlistId, List<int> trackIds) async {
    if (trackIds.isEmpty) return false;
    try {
      return await _repo.addPlaylistTracks(playlistId, trackIds) > 0;
    } catch (_) {
      // Nothing added.
      return null;
    }
  }

  /// `true` = inserted, `false` = already present, `null` = write failed.
  Future<bool?> addOnlineTrack(int playlistId, OnlineTrack track) async {
    try {
      return await _repo.addPlaylistEntries(playlistId, [
            PlaylistEntryDraft.online(
              videoId: track.videoId,
              title: track.title,
              uploader: track.uploader,
              durationMs: track.duration.inMilliseconds,
              thumbnailUrl: track.thumbnailUrl,
            ),
          ]) >
          0;
    } catch (_) {
      return null;
    }
  }

  Future<void> removeEntry(int playlistId, int entryId) async {
    try {
      await _repo.removePlaylistEntry(playlistId, entryId);
    } catch (_) {
      // Row stays.
    }
  }

  Future<void> removeEntries(int playlistId, Iterable<int> entryIds) async {
    for (final entryId in entryIds) {
      try {
        await _repo.removePlaylistEntry(playlistId, entryId);
      } catch (_) {
        // Individual failures don't stop the batch; the live stream is truth.
      }
    }
  }

  Future<void> removeTrack(int playlistId, int trackId) async {
    try {
      await _repo.removePlaylistTrack(playlistId, trackId);
    } catch (_) {
      // Row stays.
    }
  }

  Future<void> reorderEntries(int playlistId, List<int> orderedEntryIds) async {
    try {
      await _repo.reorderPlaylistEntries(playlistId, orderedEntryIds);
    } catch (_) {
      // The live query still shows the last persisted order.
    }
  }

  Future<void> reorder(int playlistId, List<int> orderedTrackIds) async {
    try {
      await _repo.reorderPlaylistTracks(playlistId, orderedTrackIds);
    } catch (_) {
      // The live query still shows the last persisted order.
    }
  }

  Future<void> setCover(int playlistId, String? path) async {
    try {
      await _repo.setPlaylistCover(playlistId, path);
    } catch (_) {
      // Fallback cover stays.
    }
  }
}

final playlistControllerProvider = Provider<PlaylistController>((ref) {
  return PlaylistController(ref);
});

// ── M8c: multi-select + removed songs ─────────────────────────────────────

/// Live count of user-removed tracks (Settings' restore row). Scanner-hidden
/// rows are NOT counted — their restore is a separate, later feature.
final hiddenCountProvider = StreamProvider<int>((ref) {
  return ref.watch(libraryRepositoryProvider).watchHiddenCount();
});

// ── v7: likes, recents, hidden files, stats ───────────────────────────────

/// Liked songs (Lark's Favorites smart list).
final favoriteTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchFavoriteTracks();
});

/// Recently played, newest first.
final recentTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchRecentlyPlayed();
});

/// Long-form narrations and podcasts with a saved checkpoint, newest first.
final continueListeningProvider = StreamProvider<List<ContinueListeningEntry>>((
  ref,
) {
  return ref.watch(libraryRepositoryProvider).watchContinueListening();
});

/// Count only — the Playlists tab shows the row conditionally without
/// rebuilding when a full list arrives.
final continueListeningCountProvider = Provider<int>((ref) {
  return ref.watch(continueListeningProvider).value?.length ?? 0;
});

/// Scanner-hidden files, shown on their own screen.
final hiddenTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchHiddenTracks();
});

final hiddenFileCountProvider = StreamProvider<int>((ref) {
  return ref.watch(libraryRepositoryProvider).watchHiddenFileCount();
});

/// User-removed ("trash") rows — per-item restore replaces the old
/// all-or-nothing Settings button.
final removedTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchUserHiddenTracks();
});

final listeningStatsProvider = FutureProvider<ListeningStats>((ref) {
  // Touch the track table's live feed so stats refresh after a play/listen
  // update or a restore changes the library.
  ref.watch(tracksProvider);
  return ref.watch(libraryRepositoryProvider).readListeningStats();
});

/// Top tracks by play count for the stats screen.
final mostPlayedTracksProvider = StreamProvider<List<Track>>((ref) {
  return ref
      .watch(libraryRepositoryProvider)
      .watchSortedTracks(LibrarySort.mostPlayed)
      .map(
        (rows) =>
            rows.where((t) => t.playCount > 0).take(10).toList(growable: false),
      );
});
