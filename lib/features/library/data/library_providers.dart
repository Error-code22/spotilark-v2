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
