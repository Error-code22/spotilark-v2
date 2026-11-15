# M10 — Playlists (local + YouTube)

Status: implemented, tests pass; device verification pending.

Playlists stop being local-only. One playlist can hold library tracks and
YouTube videos in any order, imported YouTube playlists are stored as metadata
snapshots, and the whole list plays continuously without resolving every
stream up front. The library and offline v1 flows still never require network.

## UI contract

- **Search → YouTube** gains a playlist-import button (`playlist_add`) next to
  the existing paste-link button.
- Import opens a one-field dialog for a YouTube / YouTube Music playlist URL
  (bare playlist ids are accepted too). Success opens the new playlist detail.
- Every YouTube search result has an ellipsis (`more_vert`) in place of the
  old play icon. The action sheet offers **Play audio**, **Add to playlist**
  and **Copy link**; rows inside a YouTube playlist also offer **Remove from
  playlist**.
- **Add to playlist** reuses the shared playlist picker: pick an existing
  playlist or create one, then the row is appended. Duplicate videos are
  rejected with a readable message.
- Playlist detail renders mixed rows in one layout: local tracks keep album
  art through `albumId`, online rows show their cached YouTube thumbnail;
  a failed image falls back to the same placeholder.
- Play all, Shuffle and row taps work for mixed lists. Pure-local playlists
  keep the original one-queue `playTracks` path.
- Arrange mode reorders by per-entry id, so local and online rows move
  together and removals target the exact row tapped.

## Data model (schema v10)

`playlist_tracks` is replaced by `playlist_entries`:

| Column | Purpose |
|--------|---------|
| `id` | Per-row id — reorder/remove target for mixed lists |
| `playlist_id` | Owning playlist |
| `position` | Display order |
| `source_key` | `local:<trackId>` or `youtube:<videoId>`; UNIQUE per playlist |
| `track_id` | Nullable local reference (no FK cascade surprise for online rows) |
| `video_id`, `title`, `uploader`, `duration_ms`, `thumbnail_url` | Cached online metadata |
| `added_at_ms` | Insert time |

`playlists.source_url` stores the canonical
`https://www.youtube.com/playlist?list=…` of an imported playlist. It is
informational for now: there is no automatic re-sync, only a future
"Refresh from YouTube".

Migration v5→v10 and v9→v10 copy existing memberships into entries preserving
position and drop the old table. Local-only rows become `local:<trackId>`.

## Import

```
playlist URL
   │ validate + canonicalize (normalizeYouTubePlaylistUrl)
   ▼
OnlinePlaylistImporter (platform backend)
   ├─ Android: YtExtractorPlaylistImporter  (NewPipe getPlaylist + loadMore)
   └─ Desktop: YtDlpPlaylistImporter        (yt-dlp -J --flat-playlist)
   │ title, sourceUrl, List<OnlineTrack>
   ▼
PlaylistController.importOnlinePlaylist
   └─ createPlaylistWithEntries (one transaction)
```

- Both mappers share `appendOnlinePlaylistTracks`: reject anything that is not
  an 11-character YouTube id, drop duplicates, stop at
  `maxImportedPlaylistEntries` (500).
- Android pages through `loadMore` (max 50 pages) until the cap is reached.
- Desktop uses one flat-playlist call; thumbnails fall back to
  `i.ytimg.com/vi/<id>/mqdefault.jpg`.
- The snapshot holds ids and display metadata only — **never signed stream
  URLs**. A stream is minted when the row is about to play, through
  `StreamResolver`'s 6-hour cache.

## Continuous playback

`playPlaylistEntries(entries, startIndex, shuffle)`:

1. Filters rows without identity, optionally shuffles, and slices from the
   tapped index.
2. Resolves the first playable row. If it is an online row that fails, the
   next row is tried; only a playlist with no startable row throws.
3. Calls `setQueueAndPlay([first])` — the first note does not wait for the
   rest.
4. A background filler walks the remaining rows, keeping at most two entries
   queued ahead of the live index (`_queueLookahead = 2`). Local rows append
   immediately; online rows resolve one at a time, only when they enter that
   window. A dead video is skipped instead of stopping the playlist.
5. The filler captures the handler, resolver and queue session before the
   screen can be disposed, so navigation never touches a disposed `WidgetRef`.

A queue-session generation token invalidates the filler whenever an explicit
play happens (`playTracks`, tapping another search result, another playlist
play). Skipping, natural advancement and queue edits all wake the filler
through `PlaybackHandler.currentIndexStream`; with no consumer left it gives
up after 14 minutes.

## Backup

`BackupService.version` stays `1` — the JSON only gained optional fields.

- Export writes unified `entries` (position, source key, ids, cached online
  metadata) plus `sourceUrl`, and keeps `trackIds` for older builds.
- Restore prefers `entries`; a pre-v10 backup with only `trackIds` is restored
  as local entries in the original order.
- Online entries still carry no URLs, so a restored playlist re-resolves on
  play.

## Deliberately deferred

- **Play video** — needs online video playback (M1 resolves video renditions;
  no video surface exists for YouTube yet).
- **Send to PC for download** — needs the Connect/pairing layer
  (`CONNECT_DESIGN.md`); no pairing exists in this app.
- **Refresh from YouTube** — `sourceUrl` is stored, but importing again is
  manual for now; no merge/re-sync policy is defined.
- **Downloads/offline saves** of online rows.
- **Favorites/lyrics/media-info for online rows** — they have no library track
  id, so local-only actions remain unaffected no-ops.
- **True 256 kbps** — limited by `yt_extractor` 0.1.0.

## Files

| File | Responsibility |
|------|----------------|
| `lib/core/db/app_database.dart` | Schema v10, `PlaylistEntries`, migration, mixed queries, entry drafts |
| `lib/features/library/data/library_repository.dart` | Playlist/entry persistence |
| `lib/features/library/data/library_providers.dart` | `playlistEntriesProvider`, import/add/remove/reorder controller methods |
| `lib/features/streaming/online_playlist.dart` | URL validation, cap, dedupe rules, importer interface |
| `lib/features/streaming/yt_extractor_online_playlist.dart` | Android NewPipe importer |
| `lib/features/streaming/yt_dlp_online_playlist.dart` | Desktop importer + flat-playlist parser |
| `lib/features/streaming/playlist_playback.dart` | Progressive queue and cancellation |
| `lib/features/library/presentation/playlist_detail_screen.dart` | Mixed rows, arrange, continuous play |
| `lib/features/library/presentation/widgets/song_tile.dart` | Shared row layout with remote `artUrl` |
| `lib/features/library/presentation/widgets/online_track_action_sheet.dart` | YouTube row actions |
| `lib/features/library/presentation/widgets/playlist_picker.dart` | Shared add-to-playlist picker |
| `lib/features/search/presentation/search_screen.dart` | Import entry point + result ellipsis |
| `lib/features/settings/data/backup_service.dart` | Unified entry export/restore + legacy fallback |

## Verification

```powershell
flutter analyze
flutter test test\db_migration_test.dart test\backup_service_test.dart `
  test\online_playlist_test.dart test\playlist_playback_test.dart `
  test\playlists_screen_test.dart test\search_screen_test.dart
```

Full suite passes (237 tests, 2026-11-15) and `flutter analyze` reports only
the project-wide `deprecated_member_use` infos for `package:flutter/material.dart`.
Device verification of import, mixed-row rendering and continuous online
playback is pending.
