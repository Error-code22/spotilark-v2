import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/db/app_settings_store.dart';
import '../../../../core/db/database_provider.dart';
import '../../../../core/db/library_sort.dart';
import 'library_repository.dart';
import 'media_store_channel.dart';

/// The one place the platform channel is constructed.
final mediaStoreChannelProvider = Provider<MediaStoreChannel>((ref) {
  return MediaStoreChannel();
});

/// Repository = DB + channel, both injected from providers so tests can
/// override either one.
final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(
    ref.watch(databaseProvider),
    ref.watch(mediaStoreChannelProvider),
  );
});

/// What the library screen is currently doing — scan in progress, needs
/// permission, etc. Kept separate from the track stream so a scan never
/// blanks the list the user is already reading.
enum LibraryStatus { idle, scanning, permissionDenied, empty, error }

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
      final outcome = await repo.rescan();
      state = switch (outcome) {
        ScanOutcome.success => LibraryStatus.idle,
        ScanOutcome.empty => LibraryStatus.empty,
        ScanOutcome.permissionDenied => LibraryStatus.permissionDenied,
        ScanOutcome.error => LibraryStatus.error,
      };
    } catch (_) {
      state = LibraryStatus.error;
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

/// Detail feed: one playlist's tracks in position order. autoDispose — only
/// the open detail / add-songs screen cares.
final playlistTracksProvider = StreamProvider.autoDispose
    .family<List<Track>, int>((ref, playlistId) {
      return ref
          .watch(libraryRepositoryProvider)
          .watchPlaylistTracks(playlistId);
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
  Future<int?> create(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    try {
      return await _repo.createPlaylist(trimmed);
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

  Future<void> addTracks(int playlistId, List<int> trackIds) async {
    if (trackIds.isEmpty) return;
    try {
      await _repo.addPlaylistTracks(playlistId, trackIds);
    } catch (_) {
      // Nothing added.
    }
  }

  Future<void> removeTrack(int playlistId, int trackId) async {
    try {
      await _repo.removePlaylistTrack(playlistId, trackId);
    } catch (_) {
      // Row stays.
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
