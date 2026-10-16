# M1 — Library: design note (pre-implementation)

> Written during M0 while the user's `flutter run` builds. **Nothing here is in `lib/` yet.**
> This is the spec the M1 code will follow. Source: Lark teardown + extracted layout trees +
> old Spotilark `Track` model, cross-checked.

## What M1 delivers
MediaStore scan → real drift schema → the device's audio files appear in a scrolling library list.
Replaces the M0 placeholder `LibraryScreen`.

## Data model — `tracks` table (real schema, replacing the M0 `LibraryItems` placeholder)

Derived from the **song row layout** (layout_trees lines 300–301) and **group row** (336–337),
plus the fields the old `Track` model and MediaStore both expose.

| Column | Type | Why / where it's shown |
|---|---|---|
| `id` | int PK (MediaStore `MediaStore.Audio.Media._ID`) | Stable identity; lets us build content URIs `content://media/external/audio/media/{id}` without storing them |
| `title` | text | `tv_title` in the row |
| `artist` | text default `''` | `tv_artist` in the row (Lark: `label_enable_text_color`, 1 line, ellipsize) |
| `album` | text default `''` | Albums tab grouping |
| `albumId` | int nullable | Join key for album art (`content://media/external/audio/albumart/{albumId}`) |
| `albumArtist` | text nullable | Album-artist vs track-artist distinction (compilations) |
| `durationMs` | int | Row / player; sort by duration |
| `trackNumber` | int nullable | Album ordering |
| `year` | int nullable | Sort/metadata |
| `genre` | text nullable | Genres tab (Lark browses genres) |
| `sizeBytes` | int | Sort by size; storage views |
| `dateAddedSec` | int | "Recently added" smart playlist + sort |
| `dateModifiedSec` | int | Rescan diffing |
| `mimeType` | text | Audio vs video discrimination |
| `isVideo` | bool | Splits the **Videos** tab from **Songs** (Lark's 6-tab split) |
| `folderPath` | text | **Folders** tab — the directory the file lives in |
| `fileName` | text | Folders tab leaf display + duplicate detection |
| `bitrate` | int nullable | Optional metadata |
| `isHidden` | bool default false | Lark's hidden-files **vault** (`HiddenMediaFetcher`) |
| `isDeleted` | bool default false | Soft-delete so removed files vanish but rows survive a rescan |

**Indexes:** `title`, `album`, `artist`, `folderPath`, `isVideo` + a composite for grouping.
**FTS5 virtual table** `tracks_fts(title, artist, album)` for M9's local search (PLAN §4.1 row 9).

### Deliberately NOT stored (yet)
- **Cover art bytes** — fetched on demand via `albumId` content URI, cached to disk not DB
  (the old app's per-track `palette_generator` on the main isolate is banned — PLAN §2.4).
- **Lyrics** — separate table in M5, not a column (1 track : N lyric lines).

## Scan strategy (PLAN §6b risk #2: scoped storage)
1. **MediaStore first** — `MediaStore.Audio.Media.EXTERNAL_CONTENT_URI` + `ContentResolver.query`.
   Permission: `READ_MEDIA_AUDIO` (13+) / `READ_EXTERNAL_STORAGE` (≤32). Already in the manifest.
2. **Videos** — `MediaStore.Video`, feeds the Videos tab.
3. **Folder** tab derived from `folderPath` (MediaStore doesn't expose folder as a first-class
   concept — compute from `DATA`/`file_path` column).
4. **Incremental** — compare `dateModifiedSec`; insert new, soft-delete missing. Show progress.
5. **`MANAGE_EXTERNAL_STORAGE`** only if the user opts into "all folders" mode (hidden dirs),
   matching Lark's hidden-vault. Not requested by default.

## Row UI (from layout trees)
- **Song row:** `iv_cover` (centerCrop, rounded) + `tv_title` (1 line, ellipsize) +
  `tv_artist` (1 line, ellipsize, weaker colour) [+ optional right-side duration].
- **Group row** (album/artist/folder): `tv_title` + right-aligned `tv_content` (count) + `iv_arrow`.
- All lists are `ListView.builder` (PLAN §3.3) — never eager `ListView`.

## The 6 tabs (PLAN §3.7) — M1 ships Songs + Videos, M4 fills the rest
Videos · Songs · Playlists · Folders · Artists · Albums — **top chip TabLayout + pager**, no bottom nav.

## Open questions for the user (non-blocking, decide during M1)
- Show **Videos** tab in M1 or defer all non-audio to M4? (Proposal: M1 = audio only, video tab M4/M7.)
- Scan scope default: whole device Music folder, or ask on first run? (Proposal: whole device,
  hidden dirs behind an opt-in toggle.)
