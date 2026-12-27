import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../audio/resume_policy.dart';
import '../utils/youtube_artwork.dart';
import 'library_sort.dart';
import '../../features/identify/data/recognition_history.dart';

part 'app_database.g.dart';

/// The local source of truth (PLAN.md §2.1).
///
/// Schema v2 — replaces the M0 `LibraryItems` placeholder with the real
/// `tracks` table designed in `docs/M1-library-design.md`. Columns are chosen
/// to power exactly what the Lark-derived UI needs: the song row
/// (cover + title + artist), the group rows (album/artist/folder + count),
/// the six tabs, and sorting.
///
/// Screens never touch this directly — they go through providers
/// (PLAN.md §3.1).
class Tracks extends Table {
  /// MediaStore `_ID`. Not autoIncrement — this is the platform's own id and
  /// doubles as our primary key. Playback builds `content://media/external/
  /// audio/media/{id}` from it, so we never store content URIs.
  IntColumn get id => integer()();

  TextColumn get title => text()();
  TextColumn get artist => text().withDefault(const Constant(''))();
  TextColumn get album => text().withDefault(const Constant(''))();

  /// Join key for album art (`content://media/external/audio/albumart/{id}`).
  IntColumn get albumId => integer().nullable()();
  TextColumn get albumArtist => text().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get trackNumber => integer().nullable()();
  IntColumn get year => integer().nullable()();

  /// Filled in a later milestone — MediaStore exposes genres only through a
  /// relation join, so the scanner leaves it null for now (M4).
  TextColumn get genre => text().nullable()();

  IntColumn get sizeBytes => integer().withDefault(const Constant(0))();
  IntColumn get dateAddedSec => integer().withDefault(const Constant(0))();
  IntColumn get dateModifiedSec => integer().withDefault(const Constant(0))();
  TextColumn get mimeType => text().withDefault(const Constant('audio/mpeg'))();
  IntColumn get bitrate => integer().nullable()();

  /// Splits the Videos tab from Songs (Lark's six-tab split).
  BoolColumn get isVideo => boolean().withDefault(const Constant(false))();

  /// Derived from the file path — powers the Folders tab.
  TextColumn get folderPath => text().withDefault(const Constant(''))();
  TextColumn get fileName => text().withDefault(const Constant(''))();

  /// Lark's hidden-files vault (`HiddenMediaFetcher`). Hidden files are
  /// scanned but not shown unless the user opts in. This is the SCANNER's
  /// view (dot-files / `.nomedia`), rewritten on every rescan.
  BoolColumn get isHidden => boolean().withDefault(const Constant(false))();

  /// M8c — the USER's "removed from library" flag (multi-select delete).
  /// Deliberately separate from [isHidden]: that one comes from the
  /// filesystem and is overwritten by `applyScan` on every rescan, so a
  /// shared column would resurrect every deleted song the moment the user
  /// pulls to refresh. `applyScan` never writes this column (its companions
  /// leave it out), so user deletions survive rescans until restored.
  BoolColumn get isUserHidden => boolean().withDefault(const Constant(false))();

  /// Incremented by the playback handler each time a track starts (M4) —
  /// powers the "Most played" sort. Survives rescans: `applyScan` upserts
  /// only the scanned columns it receives, and companions leave this one out.
  IntColumn get playCount => integer().withDefault(const Constant(0))();

  /// Favorite / "Liked" flag (schema v7). Kept on the track row so a rescan
  /// cannot lose it; `favoritedAtMs` provides newest-first ordering for the
  /// Liked smart list.
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  IntColumn get favoritedAtMs => integer().withDefault(const Constant(0))();

  /// Last time the track actually started (epoch ms). Powers the Recently
  /// played smart list; zero means it has never played.
  IntColumn get lastPlayedAtMs => integer().withDefault(const Constant(0))();

  /// Accumulated audible listening time (milliseconds). The handler only adds
  /// deltas while the player is actually running, so leaving a song paused
  /// never inflates this.
  IntColumn get listenedMs => integer().withDefault(const Constant(0))();

  /// User override for a scanner-hidden file: when true, `isHidden` rows are
  /// allowed back into the normal library without touching the file or
  /// MediaStore. `applyScan` rewrites `isHidden` but never this column, so an
  /// unhide survives a rescan.
  BoolColumn get isHiddenSuppressed =>
      boolean().withDefault(const Constant(false))();

  /// Soft-delete: a file that vanished from the device keeps its row (and its
  /// playlist membership) but disappears from the library. A rescan flips it
  /// back if the file returns.
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Small key-value store for app configuration (M6 first user: the EQ config,
/// which must survive restarts and be re-applied on every audio session).
/// Deliberately not a JSON blob column on Tracks or shared_preferences:
/// PLAN §2 storage is SQLite as the source of truth.
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// User playlists (M8b) — Lark's `playlist_table`, same shape.
///
/// No FK constraints on purpose: tracks are soft-deleted (a file that left
/// the device keeps its row), and referential integrity is the UI's
/// business — a playlist insert must never be rejected by an id the
/// scanner hasn't written yet.
class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Not unique — Lark allows same-named playlists; the create dialog
  /// doesn't dedupe either.
  TextColumn get name => text()();

  /// Epoch ms — "Newest" sort for the Playlists tab.
  IntColumn get createdAtMs => integer().withDefault(const Constant(0))();

  /// Absolute path to a user-chosen cover copied into app-private storage
  /// (schema v7). Null keeps Lark's first-member artwork / placeholder.
  TextColumn get coverPath => text().nullable()();

  /// The YouTube playlist this playlist was imported from (schema v10), kept
  /// so a future "Refresh from YouTube" can re-fetch it. Null for playlists
  /// built by hand.
  TextColumn get sourceUrl => text().nullable()();
}

/// Unified playlist membership (schema v10). One row is either a local library
/// track ([trackId], joined on read for fresh metadata) or an online YouTube
/// video ([videoId] plus the cached metadata shown while offline). The signed
/// stream URL is deliberately NOT stored here — playback always goes through
/// `StreamResolver`, whose 6-hour cache supplies a fresh URL.
///
/// A per-row id (instead of a composite primary key) lets the UI reorder a
/// mixed local/online list and remove exactly the row the user tapped.
@DataClassName('PlaylistEntryRow')
class PlaylistEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get playlistId => integer()();
  IntColumn get position => integer().withDefault(const Constant(0))();

  /// Stable identity inside the playlist: `local:<trackId>` or
  /// `youtube:<videoId>`. Adding the same source twice is a no-op.
  TextColumn get sourceKey => text()();

  IntColumn get trackId => integer().nullable()();
  TextColumn get videoId => text().nullable()();

  /// Cached online metadata. Local rows leave these at their defaults and the
  /// reader takes title/artist/duration from the joined `tracks` row instead.
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get uploader => text().withDefault(const Constant(''))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  TextColumn get thumbnailUrl => text().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {playlistId, sourceKey},
  ];
}

/// App-managed lyrics (schema v8). One row per track; the raw LRC/plain text is
/// stored in SQLite so the offline library never depends on an app-data file.
/// Sibling `.lrc` files remain an external source and are resolved on demand;
/// only content the app fetches or the user edits is persisted here.
class TrackLyrics extends Table {
  @override
  String get tableName => 'lyrics';

  IntColumn get trackId => integer().customConstraint(
    'NOT NULL REFERENCES tracks(id) ON DELETE CASCADE',
  )();

  TextColumn get content => text()();

  /// `legacy` (imported old `<trackId>.lrc`), an online provider name, or `user`.
  TextColumn get source => text().withDefault(const Constant('local'))();

  IntColumn get updatedAtMs => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {trackId};
}

/// Per-track resume point for long-form audio (schema v9). Kept in its own
/// table so the 10-second playback checkpoint never invalidates the `tracks`
/// queries that every library tab watches. A row disappears with its track
/// (FK cascade); a soft-deleted/scanner-hidden track simply drops out of the
/// Continue listening query until it is restored.
class ResumePositions extends Table {
  IntColumn get trackId => integer().customConstraint(
    'NOT NULL REFERENCES tracks(id) ON DELETE CASCADE',
  )();

  IntColumn get positionMs => integer()();

  /// Epoch ms of the last checkpoint — Continue listening's "newest" order.
  IntColumn get updatedAtMs => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {trackId};
}

/// M11 R5 — Identify recognition history (schema v11).
/// Local-only cache of successful Shazam lookups. Pruned to the newest 100
/// rows on every insert. No audio bytes, no fingerprints, no network.
class Recognitions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get shazamKey => text().withDefault(const Constant(''))();
  TextColumn get title => text()();
  TextColumn get artist => text().withDefault(const Constant(''))();
  TextColumn get album => text().withDefault(const Constant(''))();
  TextColumn get artworkUrl => text().nullable()();
  RealColumn get score => real().withDefault(const Constant(0.0))();
  IntColumn get matchedTrackId => integer().nullable()();
  TextColumn get deviceLabel => text().withDefault(const Constant(''))();
  IntColumn get clipMs => integer().withDefault(const Constant(0))();
  IntColumn get createdAtMs => integer()();
}

/// M12 — Play history for Memories ("On this day").
///
/// One row per play start. Unlike `last_played_at_ms` (which is overwritten
/// each time), this append-only log lets us answer "what were you listening
/// to on this date last year?" and build streaks, year-in-review, etc.
class PlayHistory extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// References `tracks.id`. Cascade on delete.
  IntColumn get trackId => integer().customConstraint(
    'NOT NULL REFERENCES tracks(id) ON DELETE CASCADE',
  )();

  /// Epoch ms when the track started playing.
  IntColumn get playedAtMs => integer()();

  /// Milliseconds actually heard before the user stopped/skipped (v7+).
  IntColumn get listenedMs => integer().withDefault(const Constant(0))();

  /// Context kind where playback started: playlist / album / artist / folder / search / download / online.
  TextColumn get ctxKind => text().withDefault(const Constant(''))();

  /// Context identifier (playlist id, album name, artist name, folder path, query, etc.).
  TextColumn get ctxId => text().withDefault(const Constant(''))();

  /// Human-readable context title for display.
  TextColumn get ctxTitle => text().withDefault(const Constant(''))();

  /// Thumbnail/artwork URL or path for the context.
  TextColumn get ctxThumb => text().withDefault(const Constant(''))();
}

/// Bug reports and feature requests (schema v14).
///
/// A row is written as soon as the user taps Send, so feedback is never lost
/// when the phone is offline. [status] is `pending` until the Supabase upload
/// (screenshots + row) succeeds, then `synced`. [clientId] is generated on the
/// device and is also the unique key in Supabase, making retries idempotent.
@DataClassName('FeedbackReportRow')
class FeedbackReports extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get clientId => text().unique()();

  /// `bug` or `feature`.
  TextColumn get kind => text()();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get details => text()();
  TextColumn get contact => text().nullable()();

  TextColumn get appVersion => text().withDefault(const Constant(''))();
  TextColumn get buildNumber => text().withDefault(const Constant(''))();
  TextColumn get platform => text().withDefault(const Constant(''))();

  /// JSON array of app-private image paths copied by the picker.
  TextColumn get imagePaths => text().withDefault(const Constant('[]'))();

  /// `pending` or `synced`.
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get createdAtMs => integer()();
  IntColumn get syncedAtMs => integer().nullable()();
  TextColumn get lastError => text().nullable()();
}

@DriftDatabase(
  tables: [
    Tracks,
    AppSettings,
    Playlists,
    PlaylistEntries,
    TrackLyrics,
    ResumePositions,
    Recognitions,
    PlayHistory,
    FeedbackReports,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_open());

  AppDatabase.forTesting(super.executor);

  /// v1 shipped only the M0 placeholder on the developer's own phone.
  /// v2 is the real schema; v3 adds playCount (M4 "Most played");
  /// v4 adds app_settings (M6 EQ persistence); v5 adds the playlist tables
  /// (M8b); v6 adds isUserHidden (M8c multi-select delete — kept apart from
  /// the scanner's isHidden so rescans can't un-delete anything);
  /// v7 closes the offline-v1 feature gaps: favorites, recents, listening
  /// time, per-file hidden override and playlist covers. v8 moves app-managed
  /// lyrics out of app-data files into the local `lyrics` table. v9 adds
  /// long-form resume checkpoints for narrations and podcasts. v10 unifies
  /// playlist membership into `playlist_entries` (local + YouTube rows) and
  /// records an imported playlist's source URL. v11 adds the `recognitions`
  /// table for Identify history (M11 R5). v12 adds `play_history` for
  /// Memories ("On this day"). v13 adds context columns to play_history
  /// (ctxKind, ctxId, ctxTitle, ctxThumb) for Stats screen grouping. v14 adds
  /// the local `feedback_reports` outbox for bug reports/feature requests.
  @override
  int get schemaVersion => 14;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createRecognitionIndex(m);
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // Drop the placeholder, create the real tables + indexes.
        // createAll() builds the CURRENT schema, so the additive steps
        // below must not run afterwards (they'd duplicate columns/tables).
        await m.deleteTable('library_items');
        await m.createAll();
        await _createRecognitionIndex(m);
      } else {
        if (from < 3) {
          // Additive: the scanned library survives.
          await m.addColumn(tracks, tracks.playCount);
        }
        if (from < 4) {
          await m.createTable(appSettings);
        }
        if (from < 5) {
          // M8b — playlists are purely additive; existing rows untouched.
          // Created in their v5 shape (raw SQL) because the v10 migration
          // below moves `playlist_tracks` rows into `playlist_entries`.
          await customStatement(
            'CREATE TABLE playlists ('
            'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
            'name TEXT NOT NULL, '
            'created_at_ms INTEGER NOT NULL DEFAULT 0)',
          );
          await customStatement(
            'CREATE TABLE playlist_tracks ('
            'playlist_id INTEGER NOT NULL, '
            'track_id INTEGER NOT NULL, '
            'position INTEGER NOT NULL DEFAULT 0, '
            'PRIMARY KEY (playlist_id, track_id))',
          );
        }
        if (from < 6) {
          // M8c — user-hidden flag. Defaults false, so nothing disappears on
          // upgrade; the scanner's is_hidden column is independent.
          await m.addColumn(tracks, tracks.isUserHidden);
        }
        if (from < 7) {
          // Offline-v1 closeout — all additive, every new flag defaults off /
          // zero, so upgrading users see an unchanged library.
          await m.addColumn(tracks, tracks.isFavorite);
          await m.addColumn(tracks, tracks.favoritedAtMs);
          await m.addColumn(tracks, tracks.lastPlayedAtMs);
          await m.addColumn(tracks, tracks.listenedMs);
          await m.addColumn(tracks, tracks.isHiddenSuppressed);
          await m.addColumn(playlists, playlists.coverPath);
        }
        if (from < 8) {
          // Additive. Legacy <trackId>.lrc files are imported lazily by the
          // lyrics resolver, so an upgrade never needs path_provider here.
          await m.createTable(trackLyrics);
        }
        if (from < 9) {
          // Additive. Existing users simply have no Continue listening rows
          // until they next play a long narration or podcast.
          await m.createTable(resumePositions);
        }
        if (from < 10) {
          // M10 playlist core. Existing local memberships become
          // `local:<trackId>` entries, preserving their order. The old join
          // table is dropped once copied.
          await m.addColumn(playlists, playlists.sourceUrl);
          await m.createTable(playlistEntries);
          await customStatement(
            'INSERT INTO playlist_entries '
            '(playlist_id, position, source_key, track_id) '
            "SELECT playlist_id, position, 'local:' || track_id, track_id "
            'FROM playlist_tracks '
            'ORDER BY playlist_id, position, track_id',
          );
          await customStatement('DROP TABLE playlist_tracks');
        }
        if (from < 11) {
          // M11 R5 — additive: the recognitions table for Identify history.
          // Pruning is handled at insert time; the index supports newest-first
          // ordering and the 100-row cap.
          await m.createTable(recognitions);
          await _createRecognitionIndex(m);
        }
        if (from < 12) {
          // M12 — additive: play_history for Memories. Existing users start
          // with an empty history; it fills as they play.
          await m.createTable(playHistory);
          await _createPlayHistoryIndex(m);
        }
        if (from < 13) {
          // M13 — additive: context columns for play_history (Stats screen).
          // Only an actual v12 database lacks them: a v11-or-older upgrade
          // creates the table above with today's shape, columns included.
          if (from >= 12) {
            await m.addColumn(playHistory, playHistory.ctxKind);
            await m.addColumn(playHistory, playHistory.ctxId);
            await m.addColumn(playHistory, playHistory.ctxTitle);
            await m.addColumn(playHistory, playHistory.ctxThumb);
          }
        }
        if (from < 14) {
          // M14 - additive: local feedback outbox. Existing installs simply
          // start with an empty queue.
          await m.createTable(feedbackReports);
        }
      }
    },
    // Both track-owned tables reference tracks. Drift opens SQLite with foreign
    // keys off by default, so enable them per connection; this makes track
    // deletion clean up lyrics/resume rows instead of leaving orphans.
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Creates the Identify-history index. [Migrator.createAll] only creates
  /// entities in `allSchemaEntities`; indexes are not part of that list, so
  /// fresh installs need this explicit call (the v11 upgrade does the same).
  Future<void> _createRecognitionIndex(Migrator m) => m.createIndex(
    Index(
      'idx_recognitions_created_at_ms_desc',
      'CREATE INDEX idx_recognitions_created_at_ms_desc '
          'ON recognitions (created_at_ms DESC)',
    ),
  );

  /// Index for Memories queries: filter by playedAtMs range, then join by
  /// trackId. Supports "On this day" lookups efficiently.
  Future<void> _createPlayHistoryIndex(Migrator m) => m.createIndex(
    Index(
      'idx_play_history_played_at_ms_desc',
      'CREATE INDEX idx_play_history_played_at_ms_desc '
          'ON play_history (played_at_ms DESC)',
    ),
  );

  static QueryExecutor _open() => driftDatabase(name: 'spotilark');

  // ── Reads ────────────────────────────────────────────────────────────────

  /// Live library feed for the UI to watch. Audio only — videos live in the
  /// same table but belong to the Videos tab (Lark's split).
  Stream<List<Track>> watchTracks({bool includeHidden = false}) {
    final query = select(tracks)
      ..where(
        (t) =>
            t.isDeleted.equals(false) &
            t.isVideo.equals(false) &
            // M8c: user-deleted rows never come back through this feed;
            // restoring them is Settings' job.
            t.isUserHidden.equals(false),
      );

    if (!includeHidden) {
      // A scanner-hidden file the user explicitly restored stays visible:
      // `isHidden` is the filesystem's view, `isHiddenSuppressed` ours.
      query.where(
        (t) => t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true),
      );
    }

    query.orderBy([
      (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
    ]);

    return query.watch();
  }

  /// Same as [watchTracks] but honouring the tab's LibrarySort choice.
  Stream<List<Track>> watchSortedTracks(
    LibrarySort sort, {
    bool includeHidden = false,
  }) {
    final query = select(tracks)
      ..where(
        (t) =>
            t.isDeleted.equals(false) &
            t.isVideo.equals(false) &
            t.isUserHidden.equals(false),
      );

    if (!includeHidden) {
      query.where(
        (t) => t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true),
      );
    }

    query.orderBy([(t) => _orderBy(sort, t)]);
    return query.watch();
  }

  Future<int> countVisible() async {
    final c = countAll();
    final q = selectOnly(tracks)
      ..addColumns([c])
      ..where(
        tracks.isDeleted.equals(false) &
            (tracks.isHidden.equals(false) |
                tracks.isHiddenSuppressed.equals(true)) &
            tracks.isUserHidden.equals(false),
      );
    final row = await q.getSingle();
    return row.read(c) ?? 0;
  }

  // ── M4: videos + groups ──────────────────────────────────────────────────

  /// Videos tab: every visible video row, sorted. (Same table as songs,
  /// split by `isVideo` — Lark's six-tab split.)
  Stream<List<Track>> watchVideos({required LibrarySort sort}) {
    final query = select(tracks)
      ..where(
        (t) =>
            t.isVideo.equals(true) &
            t.isDeleted.equals(false) &
            (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true)) &
            t.isUserHidden.equals(false),
      );
    query.orderBy([(t) => _orderBy(sort, t)]);
    return query.watch();
  }

  /// One ORDER BY term shared by the per-track lists. Group lists build their
  /// own SQL (they order by aggregates).
  OrderingTerm _orderBy(LibrarySort sort, Tracks t) => switch (sort) {
    LibrarySort.aToZ => OrderingTerm(
      expression: t.title.collate(Collate.noCase),
    ),
    LibrarySort.newest => OrderingTerm(
      expression: t.dateAddedSec,
      mode: OrderingMode.desc,
    ),
    LibrarySort.longestDuration => OrderingTerm(
      expression: t.durationMs,
      mode: OrderingMode.desc,
    ),
    LibrarySort.mostPlayed => OrderingTerm(
      expression: t.playCount,
      mode: OrderingMode.desc,
    ),
    // Artist sort = artist, then title.
    LibrarySort.artist => OrderingTerm(
      expression: t.artist.collate(Collate.noCase),
    ),
    // Aggregates don't exist on a single row — fall back to title.
    LibrarySort.mostCount => OrderingTerm(
      expression: t.title.collate(Collate.noCase),
    ),
  };

  /// ORDER BY for aggregate columns, per sort (see Lark's per-source sheets).
  /// [newest] / [plays] / [cnt] / [totalMs] are the aliased select outputs.
  static String _groupOrder(LibrarySort sort) => switch (sort) {
    LibrarySort.aToZ => 'name COLLATE NOCASE ASC',
    LibrarySort.newest => 'newest DESC',
    LibrarySort.mostPlayed => 'plays DESC',
    LibrarySort.mostCount => 'cnt DESC',
    LibrarySort.longestDuration => 'total_ms DESC',
    LibrarySort.artist => 'name COLLATE NOCASE ASC',
  };

  static const _groupWhere =
      'is_deleted = 0 AND (is_hidden = 0 OR is_hidden_suppressed = 1) '
      'AND is_user_hidden = 0 AND is_video = 0';

  /// Artists tab: GROUP BY artist with count / newest / plays and a sample
  /// albumId for the row art. Empty `artist` groups as "Unknown artist" in
  /// the UI (MediaStore often leaves artist blank).
  Stream<List<ArtistGroup>> watchArtists({required LibrarySort sort}) {
    return customSelect(
      'SELECT artist AS name, COUNT(*) AS cnt, MAX(date_added_sec) AS newest, '
      'SUM(duration_ms) AS total_ms, SUM(play_count) AS plays, '
      'MAX(album_id) AS album_id FROM tracks '
      'WHERE $_groupWhere GROUP BY artist '
      'ORDER BY ${_groupOrder(sort)}',
      readsFrom: {tracks},
    ).watch().map((rows) => rows.map(_readArtistGroup).toList());
  }

  /// Albums tab: GROUP BY album (Lark keys albums by name for grouping).
  Stream<List<AlbumGroup>> watchAlbums({required LibrarySort sort}) {
    return customSelect(
      'SELECT album AS name, COUNT(*) AS cnt, MAX(date_added_sec) AS newest, '
      'SUM(duration_ms) AS total_ms, SUM(play_count) AS plays, '
      'MAX(album_id) AS album_id FROM tracks '
      'WHERE $_groupWhere GROUP BY album '
      'ORDER BY ${_groupOrder(sort)}',
      readsFrom: {tracks},
    ).watch().map((rows) => rows.map(_readAlbumGroup).toList());
  }

  /// Folder tab: GROUP BY folder_path; `name` is the path, the UI shows the
  /// basename. `artist` carries a sample track's artist for the subtitle.
  Stream<List<FolderGroup>> watchFolders({required LibrarySort sort}) {
    return customSelect(
      'SELECT folder_path AS name, COUNT(*) AS cnt, '
      'MAX(date_added_sec) AS newest, SUM(duration_ms) AS total_ms, '
      'SUM(play_count) AS plays, MAX(album_id) AS album_id, '
      "MAX(title) AS sample_title FROM tracks "
      'WHERE $_groupWhere GROUP BY folder_path '
      'ORDER BY ${_groupOrder(sort)}',
      readsFrom: {tracks},
    ).watch().map((rows) => rows.map(_readFolderGroup).toList());
  }

  /// Video folders (Lark's "Video folders" screen) — the same grouping as
  /// [watchFolders] but over videos only. Each group also carries up to two
  /// sample video ids so the folder card can show its preview strip without a
  /// second query per row.
  ///
  /// Correlated subqueries instead of window functions: Android's bundled
  /// SQLite predates `ROW_NUMBER()` on older API levels this app supports.
  Stream<List<VideoFolderGroup>> watchVideoFolders({
    required LibrarySort sort,
  }) {
    const videoWhere =
        'is_deleted = 0 AND (is_hidden = 0 OR is_hidden_suppressed = 1) '
        'AND is_user_hidden = 0 AND is_video = 1 AND folder_path != \'\'';
    const sampleWhere =
        's.folder_path = tracks.folder_path AND s.is_video = 1 '
        'AND s.is_deleted = 0 '
        'AND (s.is_hidden = 0 OR s.is_hidden_suppressed = 1) '
        'AND s.is_user_hidden = 0';

    return customSelect(
      'SELECT folder_path AS name, COUNT(*) AS cnt, '
      'MAX(date_added_sec) AS newest, SUM(duration_ms) AS total_ms, '
      'SUM(play_count) AS plays, '
      '(SELECT s.id FROM tracks AS s WHERE $sampleWhere '
      'ORDER BY s.date_added_sec DESC, s.id DESC LIMIT 1) AS sample1, '
      '(SELECT s.id FROM tracks AS s WHERE $sampleWhere '
      'ORDER BY s.date_added_sec DESC, s.id DESC LIMIT 1 OFFSET 1) AS sample2 '
      'FROM tracks WHERE $videoWhere GROUP BY folder_path '
      'ORDER BY ${_groupOrder(sort)}',
      readsFrom: {tracks},
    ).watch().map((rows) => rows.map(_readVideoFolderGroup).toList());
  }

  static ArtistGroup _readArtistGroup(QueryRow row) => ArtistGroup(
    artist: row.read<String>('name'),
    count: row.read<int>('cnt'),
    newestSec: row.read<int>('newest'),
    totalMs: row.read<int>('total_ms'),
    plays: row.read<int>('plays'),
    albumId: row.readNullable<int>('album_id'),
  );

  static AlbumGroup _readAlbumGroup(QueryRow row) => AlbumGroup(
    album: row.read<String>('name'),
    count: row.read<int>('cnt'),
    newestSec: row.read<int>('newest'),
    totalMs: row.read<int>('total_ms'),
    plays: row.read<int>('plays'),
    albumId: row.readNullable<int>('album_id'),
  );

  static FolderGroup _readFolderGroup(QueryRow row) => FolderGroup(
    path: row.read<String>('name'),
    count: row.read<int>('cnt'),
    newestSec: row.read<int>('newest'),
    totalMs: row.read<int>('total_ms'),
    plays: row.read<int>('plays'),
    albumId: row.readNullable<int>('album_id'),
    sampleTitle: row.read<String>('sample_title'),
  );

  static VideoFolderGroup _readVideoFolderGroup(QueryRow row) {
    final samples = [
      row.readNullable<int>('sample1'),
      row.readNullable<int>('sample2'),
    ].whereType<int>().toList(growable: false);
    return VideoFolderGroup(
      path: row.read<String>('name'),
      count: row.read<int>('cnt'),
      newestSec: row.read<int>('newest'),
      totalMs: row.read<int>('total_ms'),
      plays: row.read<int>('plays'),
      sampleVideoIds: samples,
    );
  }

  /// Live videos inside one folder (the Video folders detail screen).
  Stream<List<Track>> watchVideoFolderTracks(String path) {
    final query = select(tracks)
      ..where(
        (t) =>
            t.folderPath.equals(path) &
            t.isVideo.equals(true) &
            t.isDeleted.equals(false) &
            (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true)) &
            t.isUserHidden.equals(false),
      )
      ..orderBy([
        (t) =>
            OrderingTerm(expression: t.dateAddedSec, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
      ]);
    return query.watch();
  }

  /// Live tracks inside one group (detail screens), audio only.
  Stream<List<Track>> watchGroupTracks(GroupQuery query) {
    final inner = select(tracks)
      ..where(
        (t) =>
            t.isDeleted.equals(false) &
            (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true)) &
            t.isUserHidden.equals(false) &
            t.isVideo.equals(false),
      );
    switch (query) {
      case FolderTracks(:final path):
        inner.where((t) => t.folderPath.equals(path));
        inner.orderBy([
          (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
        ]);
      case ArtistTracks(:final name):
        inner.where((t) => t.artist.equals(name));
        inner.orderBy([
          (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
        ]);
      case AlbumTracks(:final name):
        inner.where((t) => t.album.equals(name));
        inner.orderBy([
          (t) => OrderingTerm(expression: t.trackNumber),
          (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
        ]);
    }
    return inner.watch();
  }

  // ── M12: paged library for remote browsing ──────────────────────────────────

  /// A page of library items for remote browsing.
  ///
  /// [cursor] is an opaque base64-encoded offset. Null means the first page.
  /// [limit] is clamped to 1..200. [query] filters on title/artist/album (case-insensitive).
  /// Returns (totalCount, items, nextCursor) where nextCursor is null at the end.
  Future<(int, List<Track>, String?)> fetchLibraryPage({
    String? cursor,
    int limit = 100,
    String query = '',
  }) async {
    // Clamp limit to 1..200 per protocol limits.
    final clampedLimit = limit.clamp(1, 200);

    // Decode cursor (base64 of offset integer).
    int offset = 0;
    if (cursor != null && cursor.isNotEmpty) {
      try {
        final decoded = base64Url.decode(cursor);
        final offsetStr = utf8.decode(decoded);
        offset = int.tryParse(offsetStr) ?? 0;
      } on FormatException {
        // Invalid cursor → treat as first page (defensive).
        offset = 0;
      }
    }

    // The same visibility rule the Songs tab uses: nothing deleted, no videos,
    // nothing user-hidden, and scanner-hidden rows only when the user restored
    // them (`isHiddenSuppressed`).
    Expression<bool> visible(Tracks t) =>
        t.isDeleted.equals(false) &
        t.isVideo.equals(false) &
        t.isUserHidden.equals(false) &
        (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true));

    // Empty query means "no filter" — browsing, not searching.
    final needle = query.trim();
    Expression<bool> matches(Tracks t) => needle.isEmpty
        ? visible(t)
        : visible(t) &
              (t.title.like('%$needle%') |
                  t.artist.like('%$needle%') |
                  t.album.like('%$needle%'));

    // Total count (only meaningful on the first page; the caller decides
    // whether to send it).
    final countExpr = countAll();
    final countQuery = selectOnly(tracks)
      ..addColumns([countExpr])
      ..where(matches(tracks));
    final total = (await countQuery.getSingle()).read(countExpr) ?? 0;

    // Fetch one extra row to detect whether another page exists. Title sort
    // with an id tiebreak keeps paging stable across equal titles.
    final pageQuery = select(tracks)
      ..where(matches)
      ..orderBy([
        (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
        (t) => OrderingTerm(expression: t.id),
      ])
      ..limit(clampedLimit + 1, offset: offset);
    final rows = await pageQuery.get();

    // Determine next cursor.
    String? nextCursor;
    final items = rows.length > clampedLimit
        ? rows.sublist(0, clampedLimit)
        : rows;
    if (rows.length > clampedLimit) {
      final nextOffset = offset + clampedLimit;
      nextCursor = base64Url.encode(utf8.encode(nextOffset.toString()));
    }

    return (total, items, nextCursor);
  }

  /// Absolute folder + file name for streaming one visible library row.
  /// Returns null when the row is missing, deleted, a video, or user-hidden.
  Future<({String folderPath, String fileName})?> fetchTrackLocation(
    int id,
  ) async {
    final query = select(tracks)
      ..where(
        (t) =>
            t.id.equals(id) &
            t.isDeleted.equals(false) &
            t.isVideo.equals(false) &
            t.isUserHidden.equals(false) &
            (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true)),
      );
    final row = await query.getSingleOrNull();
    if (row == null) return null;
    final folderPath = row.folderPath;
    final fileName = row.fileName;
    if (folderPath.isEmpty || fileName.isEmpty) return null;
    return (folderPath: folderPath, fileName: fileName);
  }

  /// Album ID for one visible library row.
  /// Returns null when the row is missing, deleted, a video, or user-hidden.
  Future<int?> fetchTrackAlbumId(int id) async {
    final query = select(tracks)
      ..where(
        (t) =>
            t.id.equals(id) &
            t.isDeleted.equals(false) &
            t.isVideo.equals(false) &
            t.isUserHidden.equals(false) &
            (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true)),
      );
    final row = await query.getSingleOrNull();
    if (row == null) return null;
    return row.albumId;
  }

  /// Album id, album title and artist for one visible library row.
  ///
  /// Used by the Connect host to fetch cover art from a public catalog when
  /// MediaStore has no embedded artwork. Returns null for invisible rows.
  Future<({int? albumId, String album, String artist})?> fetchTrackArtworkInfo(
    int id,
  ) async {
    final query = select(tracks)
      ..where(
        (t) =>
            t.id.equals(id) &
            t.isDeleted.equals(false) &
            t.isVideo.equals(false) &
            t.isUserHidden.equals(false) &
            (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true)),
      );
    final row = await query.getSingleOrNull();
    if (row == null) return null;
    return (albumId: row.albumId, album: row.album, artist: row.artist);
  }

  /// Called by the playback handler when a track starts (M4 play counting).
  /// v7 also stamps the Recently-played clock in the same statement.
  /// M12: also appends a row to `play_history` for Memories ("On this day").
  /// M13: accepts optional context (playlist/album/artist/folder/search/download/online)
  /// for Stats screen grouping. Parameters are optional so the existing tear-off
  /// in main.dart (`onTrackStarted: db.recordPlay`) still type-checks.
  Future<void> recordPlay(
    int trackId, {
    String ctxKind = '',
    String ctxId = '',
    String ctxTitle = '',
    String ctxThumb = '',
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await customUpdate(
      'UPDATE tracks SET play_count = play_count + 1, '
      'last_played_at_ms = ? WHERE id = ?',
      variables: [Variable.withInt(nowMs), Variable.withInt(trackId)],
      updates: {tracks},
      updateKind: UpdateKind.update,
    );
    // Play history is "nice to have" for Memories ("On this day"). A remote or
    // offline track might not have a row in `tracks` (its id lives in the
    // downloads index instead), so the FK constraint would crash playback.
    // Never let a missing track row kill playback.
    try {
      await into(playHistory).insert(
        PlayHistoryCompanion(
          trackId: Value(trackId),
          playedAtMs: Value(nowMs),
          listenedMs: const Value(0),
          ctxKind: Value(ctxKind),
          ctxId: Value(ctxId),
          ctxTitle: Value(ctxTitle),
          ctxThumb: Value(ctxThumb),
        ),
      );
    } catch (_) {
      // FK violation or other constraint error — skip play history, playback
      // continues unaffected.
    }
  }

  /// M12 — "On this day": tracks played on this month/day in any previous
  /// year, newest first. Returns (trackId, playedAtMs, title, artist, count)
  /// grouped by track so a song played multiple times on this date shows once
  /// with its most recent play.
  Future<List<PlayOnThisDayRow>> getPlaysOnThisDay() async {
    final now = DateTime.now();
    final monthStr = now.month.toString().padLeft(2, '0');
    final dayStr = now.day.toString().padLeft(2, '0');

    final data = await customSelect(
      '''
      SELECT
        ph.track_id,
        MAX(ph.played_at_ms) AS played_at_ms,
        t.title,
        t.artist,
        COUNT(*) AS play_count
      FROM play_history ph
      JOIN tracks t ON t.id = ph.track_id
      WHERE t.is_deleted = 0
        AND t.is_video = 0
        AND t.is_user_hidden = 0
        AND strftime('%m', ph.played_at_ms / 1000, 'unixepoch') = ?
        AND strftime('%d', ph.played_at_ms / 1000, 'unixepoch') = ?
      GROUP BY ph.track_id
      ORDER BY MAX(ph.played_at_ms) DESC
      ''',
      variables: [Variable.withString(monthStr), Variable.withString(dayStr)],
      readsFrom: {tracks, playHistory},
    ).get();
    return data
        .map((row) {
          return PlayOnThisDayRow(
            trackId: row.read<int>('track_id'),
            playedAtMs: row.read<int>('played_at_ms'),
            title: row.read<String>('title'),
            artist: row.read<String>('artist'),
            playCount: row.read<int>('play_count'),
          );
        })
        .toList(growable: false);
  }

  /// Adds actual audible playback time (v7). Negative/zero deltas are ignored
  /// so a seek or a clock glitch can never reduce the total.
  /// M13: also adds the delta to the newest `play_history` row for that track,
  /// capped so one row can never exceed `tracks.duration_ms` (when duration is
  /// 0, cap at 6 hours). Wrapped in try/catch — listening stats must never
  /// break playback.
  Future<void> recordListened(int trackId, int deltaMs) async {
    if (deltaMs <= 0) return;
    // Update the track's total listened_ms.
    await customUpdate(
      'UPDATE tracks SET listened_ms = listened_ms + ? WHERE id = ?',
      variables: [Variable.withInt(deltaMs), Variable.withInt(trackId)],
      updates: {tracks},
      updateKind: UpdateKind.update,
    );
    // Also update the newest play_history row for this track, capped.
    // If the track has no duration, cap at 6 hours (21_600_000 ms).
    try {
      await transaction(() async {
        // Fetch track duration to compute the cap.
        final trackRow =
            await (select(tracks)
                  ..where((t) => t.id.equals(trackId))
                  ..limit(1))
                .getSingleOrNull();
        if (trackRow == null) return;
        final durationMs = trackRow.durationMs;
        final capMs = durationMs > 0 ? durationMs : 21600000; // 6 hours

        // Find the newest play_history row for this track.
        final historyRow =
            await (select(playHistory)
                  ..where((ph) => ph.trackId.equals(trackId))
                  ..orderBy([(ph) => OrderingTerm.desc(ph.playedAtMs)])
                  ..limit(1))
                .getSingleOrNull();
        if (historyRow == null) return;

        final currentListened = historyRow.listenedMs;
        final newListened = (currentListened + deltaMs).clamp(0, capMs);
        if (newListened == currentListened) return;

        await (update(playHistory)..where((ph) => ph.id.equals(historyRow.id)))
            .write(PlayHistoryCompanion(listenedMs: Value(newListened)));
      });
    } catch (_) {
      // Never let stats updates break playback.
    }
  }

  /// Recent plays for the Stats screen — newest first, one row per play.
  Future<List<RecentPlayRow>> recentPlays({int limit = 12}) async {
    final rows = await customSelect(
      '''
      SELECT
        ph.id,
        ph.track_id,
        ph.played_at_ms,
        ph.listened_ms,
        ph.ctx_kind,
        ph.ctx_id,
        ph.ctx_title,
        ph.ctx_thumb,
        t.title,
        t.artist,
        t.album,
        t.duration_ms,
        t.album_id
      FROM play_history ph
      JOIN tracks t ON t.id = ph.track_id
      WHERE t.is_deleted = 0
        AND t.is_video = 0
        AND t.is_user_hidden = 0
      ORDER BY ph.played_at_ms DESC
      LIMIT ?
      ''',
      variables: [Variable.withInt(limit)],
      readsFrom: {tracks, playHistory},
    ).get();
    return rows
        .map(
          (row) => RecentPlayRow(
            id: row.read<int>('id'),
            trackId: row.read<int>('track_id'),
            playedAtMs: row.read<int>('played_at_ms'),
            listenedMs: row.read<int>('listened_ms'),
            ctxKind: row.read<String>('ctx_kind'),
            ctxId: row.read<String>('ctx_id'),
            ctxTitle: row.read<String>('ctx_title'),
            ctxThumb: row.read<String>('ctx_thumb'),
            title: row.read<String>('title'),
            artist: row.read<String>('artist'),
            album: row.read<String>('album'),
            durationMs: row.read<int>('duration_ms'),
            albumId: row.readNullable<int>('album_id'),
          ),
        )
        .toList(growable: false);
  }

  /// Aggregate listening stats for a time range (Stats screen).
  /// [sinceMs] — epoch ms lower bound (exclusive). [dayBuckets] — number of daily buckets
  /// (default 7 for week). [bucketMs] — bucket size in ms (default 24h).
  /// All times are local (DateTime.now() local).
  Future<ListenStats> listenStats({
    required int sinceMs,
    int dayBuckets = 7,
    int bucketMs = 86400000,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Core aggregates: plays, listenedSeconds, distinctSongs, distinctArtists.
    final aggRow = await customSelect(
      '''
      SELECT
        COUNT(*) AS plays,
        COALESCE(SUM(ph.listened_ms), 0) AS listened_ms,
        COALESCE(SUM(t.duration_ms), 0) AS duration_ms,
        COUNT(DISTINCT ph.track_id) AS distinct_songs,
        COUNT(DISTINCT t.artist) AS distinct_artists
      FROM play_history ph
      JOIN tracks t ON t.id = ph.track_id
      WHERE t.is_deleted = 0
        AND t.is_video = 0
        AND t.is_user_hidden = 0
        AND ph.played_at_ms > ?
        AND ph.played_at_ms <= ?
      ''',
      variables: [Variable.withInt(sinceMs), Variable.withInt(nowMs)],
      readsFrom: {tracks, playHistory},
    ).getSingle();

    final plays = aggRow.read<int>('plays');
    final listenedMs = aggRow.read<int>('listened_ms');
    final durationMs = aggRow.read<int>('duration_ms');
    final distinctSongs = aggRow.read<int>('distinct_songs');
    final distinctArtists = aggRow.read<int>('distinct_artists');

    // Seconds: SUM(listened_ms)/1000. When nothing in the range carries
    // listened time (history written before v13), fall back to the summed
    // track lengths rather than showing zero minutes next to top songs.
    final listenedSeconds = listenedMs > 0
        ? (listenedMs / 1000).round()
        : (durationMs / 1000).round();

    // Top 5 songs: track + plays + seconds (listened_ms per track, fallback to
    // plays * duration_ms when listened_ms is 0 for that track).
    final topSongsRows = await customSelect(
      '''
      SELECT
        ph.track_id,
        t.title,
        t.artist,
        t.album,
        t.duration_ms,
        t.album_id,
        COUNT(*) AS play_count,
        COALESCE(SUM(ph.listened_ms), 0) AS listened_ms
      FROM play_history ph
      JOIN tracks t ON t.id = ph.track_id
      WHERE t.is_deleted = 0
        AND t.is_video = 0
        AND t.is_user_hidden = 0
        AND ph.played_at_ms > ?
        AND ph.played_at_ms <= ?
      GROUP BY ph.track_id
      ORDER BY play_count DESC, listened_ms DESC
      LIMIT 5
      ''',
      variables: [Variable.withInt(sinceMs), Variable.withInt(nowMs)],
      readsFrom: {tracks, playHistory},
    ).get();

    final topSongs = topSongsRows
        .map((row) {
          final trackListenedMs = row.read<int>('listened_ms');
          final trackDurationMs = row.read<int>('duration_ms');
          final playCount = row.read<int>('play_count');
          final seconds = trackListenedMs > 0
              ? (trackListenedMs / 1000).round()
              : ((playCount * trackDurationMs) / 1000).round();
          return TopSong(
            trackId: row.read<int>('track_id'),
            title: row.read<String>('title'),
            artist: row.read<String>('artist'),
            album: row.read<String>('album'),
            durationMs: trackDurationMs,
            albumId: row.readNullable<int>('album_id'),
            plays: playCount,
            seconds: seconds,
          );
        })
        .toList(growable: false);

    // Top 8 artists: name + plays + seconds + representative thumb/track id.
    final topArtistsRows = await customSelect(
      '''
      SELECT
        t.artist,
        COUNT(*) AS play_count,
        COALESCE(SUM(ph.listened_ms), 0) AS listened_ms,
        COALESCE(SUM(t.duration_ms), 0) AS duration_ms,
        MAX(t.album_id) AS album_id,
        MAX(t.id) AS track_id
      FROM play_history ph
      JOIN tracks t ON t.id = ph.track_id
      WHERE t.is_deleted = 0
        AND t.is_video = 0
        AND t.is_user_hidden = 0
        AND ph.played_at_ms > ?
        AND ph.played_at_ms <= ?
      GROUP BY t.artist
      ORDER BY play_count DESC, listened_ms DESC
      LIMIT 8
      ''',
      variables: [Variable.withInt(sinceMs), Variable.withInt(nowMs)],
      readsFrom: {tracks, playHistory},
    ).get();

    final topArtists = topArtistsRows
        .map((row) {
          final artistListenedMs = row.read<int>('listened_ms');
          final artistDurationMs = row.read<int>('duration_ms');
          final playCount = row.read<int>('play_count');
          final seconds = artistListenedMs > 0
              ? (artistListenedMs / 1000).round()
              : ((playCount * artistDurationMs) / 1000).round();
          return TopArtist(
            artist: row.read<String>('artist'),
            plays: playCount,
            seconds: seconds,
            albumId: row.readNullable<int>('album_id'),
            trackId: row.readNullable<int>('track_id'),
          );
        })
        .toList(growable: false);

    // Buckets: one query, bucketed in Dart. SQLite date functions on a
    // millisecond column are easy to get subtly wrong across platforms, and
    // the row count here is bounded by the history size.
    final byDaySeconds = List<int>.filled(dayBuckets, 0);
    final byHourSeconds = List<int>.filled(24, 0);
    final bucketRows = await customSelect(
      '''
      SELECT
        ph.played_at_ms,
        ph.listened_ms,
        t.duration_ms
      FROM play_history ph
      JOIN tracks t ON t.id = ph.track_id
      WHERE t.is_deleted = 0
        AND t.is_video = 0
        AND t.is_user_hidden = 0
        AND ph.played_at_ms > ?
        AND ph.played_at_ms <= ?
      ''',
      variables: [Variable.withInt(sinceMs), Variable.withInt(nowMs)],
      readsFrom: {tracks, playHistory},
    ).get();

    final nowLocal = DateTime.now();
    final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    for (final row in bucketRows) {
      final playedAtMs = row.read<int>('played_at_ms');
      final listenedMs = row.read<int>('listened_ms');
      final trackDurationMs = row.read<int>('duration_ms');
      final seconds = listenedMs > 0
          ? (listenedMs / 1000).round()
          : (trackDurationMs / 1000).round();
      final played = DateTime.fromMillisecondsSinceEpoch(playedAtMs).toLocal();
      final playedStart = DateTime(played.year, played.month, played.day);
      final offset = todayStart.difference(playedStart).inDays;
      if (offset >= 0 && offset < dayBuckets) {
        byDaySeconds[offset] += seconds;
      }
      byHourSeconds[played.hour] += seconds;
    }

    return ListenStats(
      plays: plays,
      listenedSeconds: listenedSeconds,
      distinctSongs: distinctSongs,
      distinctArtists: distinctArtists,
      topSongs: topSongs,
      topArtists: topArtists,
      byDaySeconds: byDaySeconds,
      byHourSeconds: byHourSeconds,
    );
  }

  /// Consecutive local calendar days with ≥1 play, ending today or yesterday.
  /// Yesterday-only streak must still count (otherwise streak reads 0 before
  /// the first play of the day).
  Future<int> listeningStreak() async {
    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    final yesterdayStart = todayStart - 86400000;

    // Check if there's any play today.
    final todayPlays = await customSelect(
      'SELECT COUNT(*) AS c FROM play_history ph '
      'JOIN tracks t ON t.id = ph.track_id '
      'WHERE t.is_deleted = 0 AND t.is_video = 0 AND t.is_user_hidden = 0 '
      'AND ph.played_at_ms >= ? AND ph.played_at_ms < ?',
      variables: [
        Variable.withInt(todayStart),
        Variable.withInt(todayStart + 86400000),
      ],
      readsFrom: {tracks, playHistory},
    ).getSingle();
    final hasToday = todayPlays.read<int>('c') > 0;

    // Check if there's any play yesterday.
    final yesterdayPlays = await customSelect(
      'SELECT COUNT(*) AS c FROM play_history ph '
      'JOIN tracks t ON t.id = ph.track_id '
      'WHERE t.is_deleted = 0 AND t.is_video = 0 AND t.is_user_hidden = 0 '
      'AND ph.played_at_ms >= ? AND ph.played_at_ms < ?',
      variables: [
        Variable.withInt(yesterdayStart),
        Variable.withInt(todayStart),
      ],
      readsFrom: {tracks, playHistory},
    ).getSingle();
    final hasYesterday = yesterdayPlays.read<int>('c') > 0;

    if (!hasToday && !hasYesterday) return 0;

    int streak = 0;
    var checkStart = hasToday ? todayStart : yesterdayStart;

    while (true) {
      final dayEnd = checkStart + 86400000;
      final dayPlays = await customSelect(
        'SELECT COUNT(*) AS c FROM play_history ph '
        'JOIN tracks t ON t.id = ph.track_id '
        'WHERE t.is_deleted = 0 AND t.is_video = 0 AND t.is_user_hidden = 0 '
        'AND ph.played_at_ms >= ? AND ph.played_at_ms < ?',
        variables: [Variable.withInt(checkStart), Variable.withInt(dayEnd)],
        readsFrom: {tracks, playHistory},
      ).getSingle();
      if (dayPlays.read<int>('c') == 0) break;
      streak++;
      checkStart -= 86400000;
    }

    return streak;
  }

  /// Total number of play_history rows (visible tracks only).
  Future<int> historyCount() async {
    final row = await customSelect(
      'SELECT COUNT(*) AS c FROM play_history ph '
      'JOIN tracks t ON t.id = ph.track_id '
      'WHERE t.is_deleted = 0 AND t.is_video = 0 AND t.is_user_hidden = 0',
      readsFrom: {tracks, playHistory},
    ).getSingle();
    return row.read<int>('c');
  }

  /// Deletes play_history rows older than [keepDays] (default 730 = 2 years).
  /// Called from Settings; just provides the capability.
  Future<void> prunePlayHistory({int keepDays = 730}) async {
    final cutoffMs =
        DateTime.now().millisecondsSinceEpoch - keepDays * 86400000;
    await customUpdate(
      'DELETE FROM play_history WHERE played_at_ms < ?',
      variables: [Variable.withInt(cutoffMs)],
      updates: {playHistory},
    );
  }

  // ── v9: long-form resume / Continue listening ───────────────────────────

  /// Saved resume point for [trackId], or null when the track is short-form,
  /// has no checkpoint, or is close enough to the end to count as finished.
  Future<Duration?> readResumePosition(int trackId) async {
    final track = await (select(
      tracks,
    )..where((t) => t.id.equals(trackId))).getSingleOrNull();
    if (track == null || track.isVideo) return null;
    final duration = Duration(milliseconds: track.durationMs);
    if (!ResumePolicy.isLongForm(duration)) return null;

    final saved = await (select(
      resumePositions,
    )..where((r) => r.trackId.equals(trackId))).getSingleOrNull();
    if (saved == null) return null;

    final position = Duration(milliseconds: saved.positionMs);
    return ResumePolicy.canResume(position: position, duration: duration)
        ? position
        : null;
  }

  /// Persists a checkpoint for a long-form audio track. A checkpoint that is
  /// too early, too near the end, or on a short/video row clears any previous
  /// row instead — so "finished" and "start over" both stop appearing in
  /// Continue listening.
  Future<void> saveResumePosition(int trackId, int positionMs) async {
    final track = await (select(
      tracks,
    )..where((t) => t.id.equals(trackId))).getSingleOrNull();
    if (track == null || track.isVideo) return;

    final duration = Duration(milliseconds: track.durationMs);
    final keep = ResumePolicy.positionToSave(
      position: Duration(milliseconds: positionMs),
      duration: duration,
    );
    if (keep == null) {
      await clearResumePosition(trackId);
      return;
    }

    await into(resumePositions).insertOnConflictUpdate(
      ResumePositionsCompanion.insert(
        trackId: Value(trackId),
        positionMs: keep.inMilliseconds,
        updatedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
      ),
    );
  }

  Future<void> clearResumePosition(int trackId) {
    return (delete(
      resumePositions,
    )..where((r) => r.trackId.equals(trackId))).go();
  }

  /// Long-form tracks with a real mid-track checkpoint, newest checkpoint
  /// first. Videos, short tracks, hidden/removed rows and nearly-finished
  /// items are excluded in SQL (or in the final guard) so the UI stays honest.
  Stream<List<ContinueListeningEntry>> watchContinueListening() {
    final query =
        select(tracks).join([
            innerJoin(
              resumePositions,
              resumePositions.trackId.equalsExp(tracks.id),
            ),
          ])
          ..where(
            tracks.isDeleted.equals(false) &
                tracks.isVideo.equals(false) &
                tracks.isUserHidden.equals(false) &
                (tracks.isHidden.equals(false) |
                    tracks.isHiddenSuppressed.equals(true)) &
                tracks.durationMs.isBiggerOrEqualValue(
                  ResumePolicy.minTrackDuration.inMilliseconds,
                ) &
                resumePositions.positionMs.isBiggerOrEqualValue(
                  ResumePolicy.minSavedPosition.inMilliseconds,
                ),
          )
          ..orderBy([
            OrderingTerm.desc(resumePositions.updatedAtMs),
            OrderingTerm.asc(tracks.id),
          ]);

    return query.watch().map((rows) {
      final entries = <ContinueListeningEntry>[];
      for (final row in rows) {
        final track = row.readTable(tracks);
        final positionMs = row.readTable(resumePositions).positionMs;
        final position = Duration(milliseconds: positionMs);
        final duration = Duration(milliseconds: track.durationMs);
        if (!ResumePolicy.canResume(position: position, duration: duration)) {
          continue;
        }
        entries.add(
          ContinueListeningEntry(track: track, positionMs: positionMs),
        );
      }
      return entries;
    });
  }

  // ── v7: favorites, recents, hidden files, stats ─────────────────────────

  /// Live single-track row for the player's like button / media info sheet.
  Stream<Track?> watchTrack(int id) {
    return (select(tracks)..where((t) => t.id.equals(id))).watchSingleOrNull();
  }

  /// One-shot lookup used by desktop video thumbnail generation to map a
  /// track row id to its folder/file path.
  Future<Track?> fetchTrack(int id) {
    return (select(tracks)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// Liked songs smart list (Lark's Favorites), newest-like first. Missing
  /// rows are filtered out exactly like the normal library.
  Stream<List<Track>> watchFavoriteTracks() {
    final query = select(tracks)
      ..where(
        (t) =>
            t.isDeleted.equals(false) &
            t.isVideo.equals(false) &
            t.isUserHidden.equals(false) &
            (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true)) &
            t.isFavorite.equals(true),
      )
      ..orderBy([
        (t) =>
            OrderingTerm(expression: t.favoritedAtMs, mode: OrderingMode.desc),
      ]);
    return query.watch();
  }

  /// Visibility + play-history predicate shared by the recently-played watch
  /// and one-shot queries.
  Expression<bool> _recentlyPlayedWhere(Tracks t) =>
      t.isDeleted.equals(false) &
      t.isVideo.equals(false) &
      t.isUserHidden.equals(false) &
      (t.isHidden.equals(false) | t.isHiddenSuppressed.equals(true)) &
      t.lastPlayedAtMs.isBiggerThanValue(0);

  OrderingTerm _recentlyPlayedOrder(Tracks t) =>
      OrderingTerm(expression: t.lastPlayedAtMs, mode: OrderingMode.desc);

  /// Recently played smart list, one row per track, most recent first.
  Stream<List<Track>> watchRecentlyPlayed({int limit = 100}) {
    final query = select(tracks)
      ..where((t) => _recentlyPlayedWhere(t))
      ..orderBy([(t) => _recentlyPlayedOrder(t)])
      ..limit(limit);
    return query.watch();
  }

  /// One-shot recently-played read for boot-time queue restore.
  ///
  /// Uses the same visibility and ordering rules as [watchRecentlyPlayed] so
  /// hidden/video/deleted rows never reach the restored mini-player.
  Future<List<Track>> fetchRecentlyPlayed({int limit = 50}) {
    final query = select(tracks)
      ..where((t) => _recentlyPlayedWhere(t))
      ..orderBy([(t) => _recentlyPlayedOrder(t)])
      ..limit(limit);
    return query.get();
  }

  /// Scanner-hidden files (the "hidden vault"). These are shown on their own
  /// screen so the user can choose which ones rejoin the normal library.
  Stream<List<Track>> watchHiddenTracks() {
    final query = select(tracks)
      ..where(
        (t) =>
            t.isDeleted.equals(false) &
            t.isUserHidden.equals(false) &
            t.isHidden.equals(true) &
            t.isHiddenSuppressed.equals(false),
      )
      ..orderBy([
        (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
      ]);
    return query.watch();
  }

  Stream<int> watchHiddenFileCount() {
    final c = countAll();
    final q = selectOnly(tracks)
      ..addColumns([c])
      ..where(
        tracks.isDeleted.equals(false) &
            tracks.isUserHidden.equals(false) &
            tracks.isHidden.equals(true) &
            tracks.isHiddenSuppressed.equals(false),
      );
    return q.watchSingle().map((row) => row.read(c) ?? 0);
  }

  /// All rows removed via multi-select, for the per-song restore screen.
  Stream<List<Track>> watchUserHiddenTracks() {
    final query = select(tracks)
      ..where((t) => t.isDeleted.equals(false) & t.isUserHidden.equals(true))
      ..orderBy([
        (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
      ]);
    return query.watch();
  }

  /// Saves the user-editable MediaStore fields after the platform write
  /// succeeded. Only columns the scanner reads back are included, so a rescan
  /// cannot silently undo the edit.
  Future<void> updateTrackTags(
    int id, {
    required String title,
    required String artist,
    required String album,
    required int? year,
    required int? trackNumber,
  }) {
    return (update(tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(
        title: Value(title),
        artist: Value(artist),
        album: Value(album),
        year: Value(year),
        trackNumber: Value(trackNumber),
      ),
    );
  }

  Future<void> setTrackFavorite(int id, {required bool favorite}) {
    return (update(tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(
        isFavorite: Value(favorite),
        favoritedAtMs: Value(
          favorite ? DateTime.now().millisecondsSinceEpoch : 0,
        ),
      ),
    );
  }

  Future<void> setTracksFavorite(List<int> ids, {required bool favorite}) {
    if (ids.isEmpty) return Future.value();
    return (update(tracks)..where((t) => t.id.isIn(ids))).write(
      TracksCompanion(
        isFavorite: Value(favorite),
        favoritedAtMs: Value(
          favorite ? DateTime.now().millisecondsSinceEpoch : 0,
        ),
      ),
    );
  }

  /// Restores a scanner-hidden file to the normal feeds (or hides it again).
  Future<void> setHiddenSuppressed(int id, {required bool suppressed}) {
    return (update(tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(isHiddenSuppressed: Value(suppressed)),
    );
  }

  Future<void> restoreUserHiddenTrack(int id) {
    return (update(tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(isUserHidden: Value(false)),
    );
  }

  /// Aggregate listening stats for Settings → Listening stats.
  Future<ListeningStats> readListeningStats() async {
    final row = await customSelect(
      'SELECT COUNT(*) AS tracks, COALESCE(SUM(play_count), 0) AS plays, '
      'COALESCE(SUM(listened_ms), 0) AS listened_ms, '
      'COALESCE(SUM(duration_ms), 0) AS library_ms '
      'FROM tracks WHERE is_video = 0 AND is_deleted = 0',
      readsFrom: {tracks},
    ).getSingle();
    return ListeningStats(
      trackCount: row.read<int>('tracks'),
      totalPlays: row.read<int>('plays'),
      listenedMs: row.read<int>('listened_ms'),
      libraryMs: row.read<int>('library_ms'),
    );
  }

  /// Persists a manual playlist arrange by entry id. Only rows that are still
  /// members are touched; unknown ids are ignored.
  Future<void> reorderPlaylistEntries(
    int playlistId,
    List<int> orderedEntryIds,
  ) async {
    if (orderedEntryIds.isEmpty) return;
    await transaction(() async {
      for (var i = 0; i < orderedEntryIds.length; i++) {
        await (update(playlistEntries)..where(
              (pe) =>
                  pe.playlistId.equals(playlistId) &
                  pe.id.equals(orderedEntryIds[i]),
            ))
            .write(PlaylistEntriesCompanion(position: Value(i)));
      }
    });
  }

  /// Local-track compatibility wrapper used by older call sites/tests.
  Future<void> reorderPlaylistTracks(
    int playlistId,
    List<int> orderedTrackIds,
  ) async {
    if (orderedTrackIds.isEmpty) return;
    final rows = await (select(
      playlistEntries,
    )..where((pe) => pe.playlistId.equals(playlistId))).get();
    final byTrack = <int, int>{
      for (final row in rows)
        if (row.trackId != null) row.trackId!: row.id,
    };
    final orderedIds = orderedTrackIds
        .map((id) => byTrack[id])
        .whereType<int>()
        .toList(growable: false);
    await reorderPlaylistEntries(playlistId, orderedIds);
  }

  Future<void> setPlaylistCover(int id, String? path) {
    return (update(playlists)..where((p) => p.id.equals(id))).write(
      PlaylistsCompanion(coverPath: Value(path)),
    );
  }

  /// Returns all distinct albums that have an albumId, with a sample artist
  /// and track title.
  ///
  /// Used by the cover art backfill to find albums that might need art. Groups
  /// by `album_id` (the scanner's stable key) rather than the album text, so
  /// two artists' albums with the same name stay separate and the id written
  /// to the cache is the one the UI reads back.
  Future<List<AlbumInfo>> fetchAlbumsWithArtId() async {
    const where =
        'is_deleted = 0 AND (is_hidden = 0 OR is_hidden_suppressed = 1) '
        'AND is_user_hidden = 0 AND is_video = 0 AND album_id IS NOT NULL '
        'AND album_id > 0';
    final rows = await customSelect(
      'SELECT album_id AS album_id, MAX(album) AS album, '
      'MAX(artist) AS artist, MAX(title) AS sample_title '
      'FROM tracks WHERE $where GROUP BY album_id',
      readsFrom: {tracks},
    ).get();
    return rows.map(_readAlbumInfo).toList();
  }

  static AlbumInfo _readAlbumInfo(QueryRow row) => AlbumInfo(
    albumId: row.read<int>('album_id'),
    album: row.read<String>('album'),
    artist: row.read<String>('artist'),
    sampleTitle: row.read<String>('sample_title'),
  );

  // ── M8b: playlists ──────────────────────────────────────────────────────

  /// Playlists tab: every playlist plus its visible member count, in the
  /// tab's sort order. The LEFT JOIN keeps empty playlists (count 0).
  Stream<List<PlaylistWithCount>> watchPlaylists({required LibrarySort sort}) {
    final order = switch (sort) {
      LibrarySort.newest => 'p.created_at_ms DESC',
      LibrarySort.mostCount => 'cnt DESC',
      // aToZ and the track-oriented sorts fall back to the name — they're
      // never offered for this tab, but a stale persisted value must not
      // crash the stream.
      _ => 'p.name COLLATE NOCASE ASC',
    };
    return customSelect(
      'SELECT p.id AS id, p.name AS name, p.created_at_ms AS created_at_ms, '
      'p.cover_path AS cover_path, p.source_url AS source_url, '
      '(SELECT pe.thumbnail_url FROM playlist_entries pe '
      ' WHERE pe.playlist_id = p.id ORDER BY pe.position ASC, pe.id ASC LIMIT 1) '
      'AS first_thumbnail_url, '
      '(SELECT t.album_id FROM playlist_entries pe '
      ' JOIN tracks t ON t.id = pe.track_id '
      ' WHERE pe.playlist_id = p.id AND pe.track_id IS NOT NULL '
      ' ORDER BY pe.position ASC, pe.id ASC LIMIT 1) '
      'AS first_album_id, '
      'COALESCE(SUM(CASE WHEN pe.id IS NULL THEN 0 '
      'WHEN pe.track_id IS NULL OR (t.is_deleted = 0 AND t.is_user_hidden = 0) '
      'THEN 1 ELSE 0 END), 0) AS cnt '
      'FROM playlists AS p '
      'LEFT JOIN playlist_entries AS pe ON pe.playlist_id = p.id '
      'LEFT JOIN tracks AS t ON t.id = pe.track_id '
      'GROUP BY p.id ORDER BY $order',
      readsFrom: {playlists, playlistEntries, tracks},
    ).watch().map((rows) => rows.map(_readPlaylistWithCount).toList());
  }

  static PlaylistWithCount _readPlaylistWithCount(QueryRow row) =>
      PlaylistWithCount(
        id: row.read<int>('id'),
        name: row.read<String>('name'),
        createdAtMs: row.read<int>('created_at_ms'),
        count: row.read<int>('cnt'),
        coverPath: row.readNullable<String>('cover_path'),
        sourceUrl: row.readNullable<String>('source_url'),
        firstThumbnailUrl: row.readNullable<String>('first_thumbnail_url'),
        firstAlbumId: row.readNullable<int>('first_album_id'),
      );

  /// One playlist's unified local/online rows in display order — the detail
  /// screen's feed. Soft-deleted and user-removed local tracks drop out;
  /// scanner-hidden ones stay (the user added them on purpose). Online rows
  /// always stay: they are metadata snapshots that work offline.
  Stream<List<PlaylistEntry>> watchPlaylistEntries(int playlistId) {
    final query =
        select(playlistEntries).join([
            leftOuterJoin(tracks, tracks.id.equalsExp(playlistEntries.trackId)),
          ])
          ..where(
            playlistEntries.playlistId.equals(playlistId) &
                (playlistEntries.trackId.isNull() |
                    (tracks.isDeleted.equals(false) &
                        tracks.isUserHidden.equals(false))),
          )
          ..orderBy([
            OrderingTerm.asc(playlistEntries.position),
            OrderingTerm.asc(playlistEntries.id),
          ]);
    return query.watch().map(
      (rows) => rows.map((row) {
        final entry = row.readTable(playlistEntries);
        return PlaylistEntry(
          id: entry.id,
          playlistId: entry.playlistId,
          position: entry.position,
          sourceKey: entry.sourceKey,
          track: row.readTableOrNull(tracks),
          videoId: entry.videoId,
          title: entry.title,
          uploader: entry.uploader,
          durationMs: entry.durationMs,
          // Older imports stored the soft hqdefault still; upgrade on read so
          // existing playlists get the sharp master without a re-import.
          thumbnailUrl: youtubeMaxresArtwork(entry.thumbnailUrl),
        );
      }).toList(),
    );
  }

  /// Local-only compatibility feed used by older call sites/tests.
  Stream<List<Track>> watchPlaylistTracks(int playlistId) {
    return watchPlaylistEntries(playlistId).map(
      (entries) => entries
          .map((entry) => entry.track)
          .whereType<Track>()
          .toList(growable: false),
    );
  }

  /// Creates a playlist and returns its id (M8b add-songs can navigate
  /// straight into it; the tab list updates by itself through the stream).
  Future<int> createPlaylist(String name, {String? sourceUrl}) {
    return into(playlists).insert(
      PlaylistsCompanion.insert(
        name: name,
        createdAtMs: Value(DateTime.now().millisecondsSinceEpoch),
        sourceUrl: Value(sourceUrl),
      ),
    );
  }

  /// Creates an imported (or hand-built mixed) playlist in one transaction so
  /// a failed insert never leaves an empty playlist behind.
  Future<int> createPlaylistWithEntries({
    required String name,
    String? sourceUrl,
    required List<PlaylistEntryDraft> entries,
  }) {
    return transaction(() async {
      final id = await createPlaylist(name, sourceUrl: sourceUrl);
      await addPlaylistEntries(id, entries);
      return id;
    });
  }

  Future<void> renamePlaylist(int id, String name) {
    return (update(playlists)..where((p) => p.id.equals(id))).write(
      PlaylistsCompanion(name: Value(name)),
    );
  }

  /// Deleting a playlist takes its entries with it (Lark cascades the
  /// `playlist_media_table` rows).
  Future<void> deletePlaylist(int id) async {
    await (delete(
      playlistEntries,
    )..where((pe) => pe.playlistId.equals(id))).go();
    await (delete(playlists)..where((p) => p.id.equals(id))).go();
  }

  /// Appends entries that aren't already in the playlist, continuing after
  /// the current max position. Existing entries keep their spot — "Add
  /// songs" never reshuffles (Lark behaves the same). Returns how many were
  /// actually inserted.
  Future<int> addPlaylistEntries(
    int playlistId,
    List<PlaylistEntryDraft> entries,
  ) async {
    if (entries.isEmpty) return 0;

    final existing = await (select(
      playlistEntries,
    )..where((pe) => pe.playlistId.equals(playlistId))).get();
    final have = existing.map((e) => e.sourceKey).toSet();
    final fresh = <PlaylistEntryDraft>[];
    for (final entry in entries) {
      if (have.add(entry.sourceKey)) fresh.add(entry);
    }
    if (fresh.isEmpty) return 0;

    var pos = existing.isEmpty
        ? 0
        : existing.map((e) => e.position).reduce((a, b) => a > b ? a : b) + 1;

    await batch((b) {
      b.insertAll(playlistEntries, [
        for (final entry in fresh)
          PlaylistEntriesCompanion.insert(
            playlistId: playlistId,
            position: Value(pos++),
            sourceKey: entry.sourceKey,
            trackId: Value(entry.trackId),
            videoId: Value(entry.videoId),
            title: Value(entry.title),
            uploader: Value(entry.uploader),
            durationMs: Value(entry.durationMs),
            thumbnailUrl: Value(entry.thumbnailUrl),
          ),
      ]);
    });
    return fresh.length;
  }

  Future<int> addPlaylistTracks(int playlistId, List<int> trackIds) {
    return addPlaylistEntries(playlistId, [
      for (final trackId in trackIds) PlaylistEntryDraft.local(trackId),
    ]);
  }

  Future<void> removePlaylistEntry(int playlistId, int entryId) {
    return (delete(playlistEntries)..where(
          (pe) => pe.playlistId.equals(playlistId) & pe.id.equals(entryId),
        ))
        .go();
  }

  /// Local-track compatibility wrapper: removes every local row for [trackId].
  Future<void> removePlaylistTrack(int playlistId, int trackId) {
    return (delete(playlistEntries)..where(
          (pe) => pe.playlistId.equals(playlistId) & pe.trackId.equals(trackId),
        ))
        .go();
  }

  // ── Writes ───────────────────────────────────────────────────────────────

  /// Upserts a full scan result in one pass, then soft-deletes anything the
  /// device no longer reports. Incremental in effect: rows the user hasn't
  /// touched keep their identity, so play counts added in M2 survive rescans.
  Future<void> applyScan(List<TracksCompanion> rows) async {
    for (final row in rows) {
      await into(tracks).insertOnConflictUpdate(row);
    }

    final keep = rows.map((r) => r.id.value).toSet();

    // Anything still marked deleted that reappeared becomes visible again.
    if (keep.isNotEmpty) {
      await (update(tracks)..where((t) => t.id.isIn(keep))).write(
        const TracksCompanion(isDeleted: Value(false)),
      );
    }

    // Anything not in this scan is gone from the device.
    if (keep.isEmpty) {
      await (update(tracks)..where((t) => t.isDeleted.equals(false))).write(
        const TracksCompanion(isDeleted: Value(true)),
      );
    } else {
      await (update(tracks)
            ..where((t) => t.id.isNotIn(keep) & t.isDeleted.equals(false)))
          .write(const TracksCompanion(isDeleted: Value(true)));
    }
  }

  // ── M8c: user-hidden tracks (multi-select "delete") ─────────────────────

  /// Marks [ids] as removed from the library (or restores them). Writes ONLY
  /// `isUserHidden` — the scanner's `isHidden`, play counts and playlist
  /// memberships are untouched. Returns the number of rows changed.
  Future<int> setTracksUserHidden(List<int> ids, {required bool hidden}) {
    if (ids.isEmpty) return Future.value(0);
    return (update(tracks)..where((t) => t.id.isIn(ids))).write(
      TracksCompanion(isUserHidden: Value(hidden)),
    );
  }

  /// Settings' "Removed songs" count — live, so the row updates after a
  /// delete/undo without a manual refresh.
  Stream<int> watchUserHiddenCount() {
    final c = countAll();
    final q = selectOnly(tracks)
      ..addColumns([c])
      ..where(
        tracks.isDeleted.equals(false) & tracks.isUserHidden.equals(true),
      );
    return q.watchSingle().map((row) => row.read(c) ?? 0);
  }

  /// Restores every user-removed track. Scanner-hidden and soft-deleted rows
  /// are untouched.
  Future<int> restoreUserHiddenTracks() {
    return (update(tracks)..where((t) => t.isUserHidden.equals(true))).write(
      const TracksCompanion(isUserHidden: Value(false)),
    );
  }

  // ── M11 R5: recognition history ───────────────────────────────────────────

  /// Inserts a recognition record and prunes to the newest 100 rows in a single
  /// transaction. Returns the new row's id.
  Future<int> insertRecognition(RecognitionRecord record) {
    return transaction(() async {
      final id = await into(recognitions).insert(
        RecognitionsCompanion.insert(
          shazamKey: Value(record.shazamKey),
          title: record.title,
          artist: Value(record.artist),
          album: Value(record.album),
          artworkUrl: Value(record.artworkUrl),
          score: Value(record.score),
          matchedTrackId: Value(record.matchedTrackId),
          deviceLabel: Value(record.deviceLabel),
          clipMs: Value(record.clipMs),
          createdAtMs: record.createdAtMs,
        ),
      );

      // Prune to newest 100 by created_at_ms DESC, id DESC tie-break.
      await customStatement('''
        DELETE FROM recognitions
        WHERE id NOT IN (
          SELECT id FROM recognitions
          ORDER BY created_at_ms DESC, id DESC
          LIMIT 100
        )
      ''');

      return id;
    });
  }

  /// Returns recognition records, newest first (created_at_ms DESC, id DESC).
  /// [limit] defaults to 100 and is clamped to 1..1000.
  Future<List<RecognitionRecord>> listRecognitions({int limit = 100}) async {
    final clamped = limit.clamp(1, 1000);
    final rows =
        await (select(recognitions)
              ..orderBy([
                (r) => OrderingTerm(
                  expression: r.createdAtMs,
                  mode: OrderingMode.desc,
                ),
                (r) => OrderingTerm(expression: r.id, mode: OrderingMode.desc),
              ])
              ..limit(clamped))
            .get();
    return rows.map((row) => _mapRecognitionRow(row)).toList(growable: false);
  }

  /// Deletes all recognition rows and resets the sqlite_sequence so the next
  /// insert restarts at id = 1. Other tables are untouched.
  Future<void> clearRecognitions() async {
    await transaction(() async {
      await delete(recognitions).go();
      await customStatement(
        "DELETE FROM sqlite_sequence WHERE name = 'recognitions'",
      );
    });
  }

  /// Returns the most recent recognition for [shazamKey], or null when absent
  /// or when [shazamKey] is empty.
  Future<RecognitionRecord?> latestRecognitionForKey(String shazamKey) async {
    if (shazamKey.isEmpty) return null;
    final row =
        await (select(recognitions)
              ..where((r) => r.shazamKey.equals(shazamKey))
              ..orderBy([
                (r) => OrderingTerm(
                  expression: r.createdAtMs,
                  mode: OrderingMode.desc,
                ),
                (r) => OrderingTerm(expression: r.id, mode: OrderingMode.desc),
              ])
              ..limit(1))
            .getSingleOrNull();
    return row != null ? _mapRecognitionRow(row) : null;
  }

  RecognitionRecord _mapRecognitionRow(Recognition row) => RecognitionRecord(
    id: row.id,
    shazamKey: row.shazamKey,
    title: row.title,
    artist: row.artist,
    album: row.album,
    artworkUrl: row.artworkUrl,
    score: row.score,
    matchedTrackId: row.matchedTrackId,
    deviceLabel: row.deviceLabel,
    clipMs: row.clipMs,
    createdAtMs: row.createdAtMs,
  );
}

AppDatabase createDatabase() => AppDatabase();

// ── M4 group models ───────────────────────────────────────────────────────

/// One row of the Artists tab.
class ArtistGroup {
  const ArtistGroup({
    required this.artist,
    required this.count,
    required this.newestSec,
    required this.totalMs,
    required this.plays,
    required this.albumId,
  });

  final String artist;
  final int count;
  final int newestSec;
  final int totalMs;
  final int plays;

  /// Any albumId from the group — used to fetch representative row art.
  final int? albumId;
}

/// One row of the Albums tab.
class AlbumGroup {
  const AlbumGroup({
    required this.album,
    required this.count,
    required this.newestSec,
    required this.totalMs,
    required this.plays,
    required this.albumId,
  });

  final String album;
  final int count;
  final int newestSec;
  final int totalMs;
  final int plays;
  final int? albumId;
}

/// Lightweight album info for cover art backfill.
class AlbumInfo {
  const AlbumInfo({
    required this.albumId,
    required this.album,
    required this.artist,
    this.sampleTitle = '',
  });

  final int albumId;
  final String album;
  final String artist;

  /// One track title from the album, used for song-level cover lookups when
  /// the album name is missing or does not match the catalogs.
  final String sampleTitle;
}

/// One row of the Folder tab.
class FolderGroup {
  const FolderGroup({
    required this.path,
    required this.count,
    required this.newestSec,
    required this.totalMs,
    required this.plays,
    required this.albumId,
    required this.sampleTitle,
  });

  final String path;
  final int count;
  final int newestSec;
  final int totalMs;
  final int plays;
  final int? albumId;
  final String sampleTitle;

  /// "/storage/emulated/0/Music/Album" → "Album" (Lark shows the folder name).
  String get name {
    final i = path.lastIndexOf('/');
    return i >= 0 && i < path.length - 1 ? path.substring(i + 1) : path;
  }
}

/// One card on Lark's "Video folders" screen.
class VideoFolderGroup {
  const VideoFolderGroup({
    required this.path,
    required this.count,
    required this.newestSec,
    required this.totalMs,
    required this.plays,
    required this.sampleVideoIds,
  });

  final String path;
  final int count;
  final int newestSec;
  final int totalMs;
  final int plays;

  /// Up to two video ids, newest first — the preview strip on the card.
  final List<int> sampleVideoIds;

  /// "/storage/emulated/0/DCIM/Camera" → "Camera".
  String get name {
    final i = path.lastIndexOf('/');
    return i >= 0 && i < path.length - 1 ? path.substring(i + 1) : path;
  }
}

/// Identifies which group a detail screen lists.
sealed class GroupQuery {
  const GroupQuery();
}

class FolderTracks extends GroupQuery {
  const FolderTracks(this.path);
  final String path;
}

class ArtistTracks extends GroupQuery {
  const ArtistTracks(this.name);
  final String name;
}

class AlbumTracks extends GroupQuery {
  const AlbumTracks(this.name);
  final String name;
}

// ── M8b playlist models ───────────────────────────────────────────────────

/// One row of the Playlists tab (playlist + member count).
class PlaylistWithCount {
  const PlaylistWithCount({
    required this.id,
    required this.name,
    required this.createdAtMs,
    required this.count,
    this.coverPath,
    this.sourceUrl,
    this.firstThumbnailUrl,
    this.firstAlbumId,
  });

  final int id;
  final String name;
  final int createdAtMs;
  final int count;

  /// User-chosen cover copied into app storage, or null for the fallback.
  final String? coverPath;

  /// YouTube playlist this was imported from, or null for a hand-built list.
  final String? sourceUrl;

  /// First entry's thumbnail URL (online entries) — fallback cover when
  /// [coverPath] is absent.
  final String? firstThumbnailUrl;

  /// First entry's local track albumId — fallback cover for local playlists
  /// when [coverPath] and [firstThumbnailUrl] are absent.
  final int? firstAlbumId;
}

/// One unified playlist row. Local entries carry the joined [track] (null
/// only when the track vanished); online entries carry their cached metadata.
class PlaylistEntry {
  const PlaylistEntry({
    required this.id,
    required this.playlistId,
    required this.position,
    required this.sourceKey,
    this.track,
    this.videoId,
    this.title = '',
    this.uploader = '',
    this.durationMs = 0,
    this.thumbnailUrl,
  });

  final int id;
  final int playlistId;
  final int position;
  final String sourceKey;

  /// Joined library row for `local:` entries.
  final Track? track;

  /// YouTube id for `youtube:` entries.
  final String? videoId;

  final String title;
  final String uploader;
  final int durationMs;
  final String? thumbnailUrl;

  /// Soft `hqdefault` still for the same video — tried once when the sharp
  /// master does not exist for this upload.
  String? get thumbnailFallbackUrl => youtubeFallbackArtwork(thumbnailUrl);

  bool get isOnline => videoId != null && videoId!.isNotEmpty;

  bool get isPlayable => track != null || isOnline;

  String get displayTitle {
    final local = track;
    if (local != null && local.title.isNotEmpty) return local.title;
    return title.isEmpty ? sourceKey : title;
  }

  String get displayArtist {
    final local = track;
    if (local != null) return local.artist;
    return uploader;
  }

  int get displayDurationMs => track?.durationMs ?? durationMs;
}

/// DB-level input for adding one entry. Kept free of streaming types so the
/// database layer does not depend on the online feature.
class PlaylistEntryDraft {
  const PlaylistEntryDraft({
    required this.sourceKey,
    this.trackId,
    this.videoId,
    this.title = '',
    this.uploader = '',
    this.durationMs = 0,
    this.thumbnailUrl,
  });

  factory PlaylistEntryDraft.local(int trackId) =>
      PlaylistEntryDraft(sourceKey: 'local:$trackId', trackId: trackId);

  factory PlaylistEntryDraft.online({
    required String videoId,
    required String title,
    String uploader = '',
    int durationMs = 0,
    String? thumbnailUrl,
  }) => PlaylistEntryDraft(
    sourceKey: 'youtube:$videoId',
    videoId: videoId,
    title: title,
    uploader: uploader,
    durationMs: durationMs,
    thumbnailUrl: thumbnailUrl,
  );

  final String sourceKey;
  final int? trackId;
  final String? videoId;
  final String title;
  final String uploader;
  final int durationMs;
  final String? thumbnailUrl;
}

/// Aggregate numbers for the offline Listening stats screen.
class ListeningStats {
  const ListeningStats({
    required this.trackCount,
    required this.totalPlays,
    required this.listenedMs,
    required this.libraryMs,
  });

  final int trackCount;
  final int totalPlays;
  final int listenedMs;
  final int libraryMs;
}

/// One row of the Continue listening smart list: the track plus its saved
/// checkpoint. Kept together so the UI can draw a progress bar without a
/// second per-row query.
class ContinueListeningEntry {
  const ContinueListeningEntry({required this.track, required this.positionMs});

  final Track track;
  final int positionMs;
}

/// One "On this day" result: a track played on this month/day in a previous
/// year, with its most recent play time and total plays on this date.
class PlayOnThisDayRow {
  const PlayOnThisDayRow({
    required this.trackId,
    required this.playedAtMs,
    required this.title,
    required this.artist,
    required this.playCount,
  });

  final int trackId;
  final int playedAtMs;
  final String title;
  final String artist;
  final int playCount;

  /// How many years ago the most recent play on this date was.
  /// Returns 0 when played today.
  int get yearsAgo {
    final played = DateTime.fromMillisecondsSinceEpoch(playedAtMs);
    return DateTime.now().year - played.year;
  }

  /// Human-readable label: "Today", "1 year ago", "2 years ago", etc.
  String get yearsAgoLabel {
    final y = yearsAgo;
    if (y == 0) return 'Today';
    if (y == 1) return '1 year ago';
    return '$y years ago';
  }
}

/// One recent play row for the Stats screen — one row per play start,
/// newest first, with track metadata and context fields.
class RecentPlayRow {
  const RecentPlayRow({
    required this.id,
    required this.trackId,
    required this.playedAtMs,
    required this.listenedMs,
    required this.ctxKind,
    required this.ctxId,
    required this.ctxTitle,
    required this.ctxThumb,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.albumId,
  });

  final int id;
  final int trackId;
  final int playedAtMs;
  final int listenedMs;
  final String ctxKind;
  final String ctxId;
  final String ctxTitle;
  final String ctxThumb;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final int? albumId;
}

/// A single top song entry for ListenStats.
class TopSong {
  const TopSong({
    required this.trackId,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.albumId,
    required this.plays,
    required this.seconds,
  });

  final int trackId;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final int? albumId;
  final int plays;
  final int seconds;
}

/// A single top artist entry for ListenStats.
class TopArtist {
  const TopArtist({
    required this.artist,
    required this.plays,
    required this.seconds,
    required this.albumId,
    required this.trackId,
  });

  final String artist;
  final int plays;
  final int seconds;
  final int? albumId;
  final int? trackId;
}

/// Aggregate listening stats for a time range (Stats screen).
class ListenStats {
  const ListenStats({
    required this.plays,
    required this.listenedSeconds,
    required this.distinctSongs,
    required this.distinctArtists,
    required this.topSongs,
    required this.topArtists,
    required this.byDaySeconds,
    required this.byHourSeconds,
  });

  final int plays;
  final int listenedSeconds;
  final int distinctSongs;
  final int distinctArtists;
  final List<TopSong> topSongs;
  final List<TopArtist> topArtists;
  final List<int> byDaySeconds;
  final List<int> byHourSeconds;
}
