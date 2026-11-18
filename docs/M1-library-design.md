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

## Desktop: the same library, from folders (Session 46)

MediaStore is an Android concept. The desktop build reaches the same library
through a **seam** instead of a platform branch:

```
LibraryScanner            ← the only thing that knows the platform
├─ MediaStoreLibraryScanner   (Android — the channel above)
└─ FileSystemLibraryScanner   (Windows/Linux — pure Dart)
```

| | Android | Desktop |
|---|---|---|
| Where the music is | the whole device (MediaStore) | the default music folder + the folders the user adds |
| Track id | MediaStore `_ID` | path hash (FNV-1a, masked to 53 bits) |
| Album id | MediaStore album id | hash of `"<albumArtist>\0<album>"`, else the folder name |
| Playback source | `content://media/external/audio/media/<id>` | `file://<folder>/<name>` |
| Cover art | MediaStore, by album id | extracted from the tags, cached in the **app data** dir |
| Tag editing | **yes** (MediaStore write-back) | **no** — the editor says so instead of pretending |
| "Set as ringtone" | **yes** | **not offered** |

Rules that hold on every platform:

- The scan **never throws**. One unreadable file is skipped; it does not lose
  the library.
- The rows are **deterministic** (sorted by absolute path) so a rescan cannot
  shuffle the list.
- Spotilark **never writes into the user's music folders** — the cover cache
  lives in the app's data directory.
- The folder list is persisted in `app_settings` under
  `settings.library.scanRoots` and edited in **Settings → Library → Music
  folders**.
- With no folder configured the library shows **"No music folders"** — an
  honest state, not a red "Scan failed" card.

### Reading the tags without a plugin

`audio_metadata.dart` parses the containers in pure Dart: ID3v2.3/2.4
(`TIT2`, `TPE1`, `TALB`, `TPE2`, `TDRC`, `TRCK`, `TCON`, `APIC`), MP4/M4A
(`moov/udta/meta/ilst` + `mvhd` for the duration), FLAC (`STREAMINFO`,
`VORBIS_COMMENT`, `PICTURE`) and Ogg/Opus (Vorbis comments + the last page's
granule position). Anything unrecognised falls back to the file name
(`"01 - Artist - Title"`), so a row is never blank.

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
