# M4 — Six tabs, sort, density, album art

Design contract for milestone M4 (PLAN.md §5: *"Videos / Folders / Artists / Albums all
populated + sort + density"*). Sources: Screen-Spec §1.3 / §2.4 / §2.5 / §3 / §3.7 and
`analysis\tabs_settings_behaviour.md` (Q1–Q3, Q5). Everything below is either taken from the
decompile or explicitly marked as a deviation.

## 1. Structure (1:1 from the decompile)

**One tab host, not six screens** — Lark's `MainFragment` is a single parameterized container
(`key_tab` switch), and so is ours.

```
MainScreen (/library route)
├─ MainHeadView            logo + wordmark · btn_sort · search · btn_setting   (§2.4)
├─ chip strip              scrollable, NO bottom nav anywhere (the minibar owns the bottom)
└─ PageView (neverScrollable)
   └─ Video · Music · Playlists · Folder · Artists · Albums   (Lark order; Music = default)
```

- Chip look: selected = accent fill, unselected = surface fill (Lark: `brand_main` +
  white text vs `overlay_tab`). **Deviation:** black text on our yellow accent (white on
  `#FFCD22` is unreadable) — same black-on-yellow the FAB/mini buttons already use.
- Video is the only chip with an icon (`ic_video` → `Icons.videocam`).
- No badges, no long-press reorder (CONFIRMED absence in `MainFragmentItem`).
- Back at a non-Music tab jumps to **Music** (Q5: `MainFragment L599-603`) — a `PopScope`
  INSIDE the route this time (MainScreen *is* inside a route; unlike the player shell,
  `ModalRoute.of` is non-null here).
- Shared list skeleton per tab (§3): RefreshIndicator → list/grid · empty state ·
  permission state · loading spinner. **The A–Z sidebar is deferred** (needs
  `scrollable_positioned_list`; polish for M8).

## 2. Data

The M1 `tracks` table already anticipated this milestone: `albumId`, `folderPath`, `isVideo`,
`isHidden` exist. M4 adds:

- **Schema v3:** `playCount` (int, default 0) → powers "Most played". Migration
  `addColumn` (1→2 drops the M0 placeholder; 2→3 is additive, non-destructive).
- **Video scan** joins the same rescan pass (`isVideo = true` rows). Video permission is
  separate on Android 13+ (`READ_MEDIA_VIDEO`), so: rescan scans video only *if granted*;
  the Videos tab shows Lark's `NoStoragePermissionView` equivalent + a grant button.
  One `applyScan` over audio+video keeps the soft-delete pass consistent.
- **Group queries** (drift `customSelect`, `readsFrom: tracks` → live):
  Artists = `GROUP BY artist`, Albums = `GROUP BY album`, Folders = `GROUP BY folder_path`,
  each with `COUNT`, `MAX(date_added_sec)`, `SUM(duration_ms)`, `SUM(play_count)` and a
  sample `album_id` for row art. Videos = normal select where `is_video`.
- **Play counting:** handler gets an `onTrackStarted(trackId)` callback, fired from the
  `currentIndexStream` listener with an index-change guard (advance = new play; pause/resume
  = not). Repository turns it into `play_count + 1`. v1 counts queue advances, not re-plays
  of the same track — documented simplification vs Lark's counter.

## 3. Sort (§3.7 table, ids kept for traceability)

`LibSort { newest(3), mostPlayed(8), aToZ(1), artist(5), mostCount(9), longestDuration(2) }`
— per-tab applicability exactly as decompiled:

| Tab | Options |
|---|---|
| Music | Newest · Most played · A to Z · Artist · Longest duration |
| Video | Newest · Most played · A to Z · Longest duration |
| Artists / Albums / Folder | Newest · Most played · A to Z · Most count |

"Manual arrange" (playlists only) is out — no playlists yet. Per-tab choice lives in an
in-memory map (MMKV persistence lands with M8's settings work).

## 4. Density ("view style")

Lark's `su2.switchViewStyle`: small / medium / big, global, separate from sort. Ours:
`ListDensity` in a Riverpod notifier (in-memory, M8 persists). Entry point: **the bottom of
the sort sheet** (Lark's switch has no on-screen entry we could confirm — deviation, noted).
Affects: song row height/art size, group row height, video grid columns (3/2/1).

## 5. Album art

- Kotlin gains `albumArt(albumId)` → bytes from
  `content://media/external/audio/albumart/{id}`, and `videoThumb(videoId)` → MINI_KIND
  thumbnail (Q+ `loadThumbnail` fallback), both off the main thread, `null` on miss.
- Dart: `ArtCache` — app-lifetime provider memoizing the *futures* (dedupes in-flight
  loads, caches misses too; simple insertion-order eviction at 300 entries).
- `AlbumArt` widget: placeholder (accent tint + icon) until bytes arrive. Used by song
  rows, group rows, folder rows; `VideoThumb` wraps the same pattern.
- **Player covers (session 25 fix):** the M3 morph cover was never switched over
  and stayed a hardcoded note glyph. It now renders the same `AlbumArt`; because
  the shell only sees the queue `MediaItem`, `_toMediaItem` carries the DB
  `albumId` in `extras`. The optional `borderRadius` keeps the player's rounded
  square while library rows stay circles.
- **Cover shape (session 26):** the sort sheet gains a "Cover shape" pair —
  Circle (default) or Squircle — persisted at `settings.coverShape`. `AlbumArt`
  follows it whenever no explicit radius is passed, so song/artist/album rows
  and the detail lists update live. The player's morph square, folder glyphs
  and video thumbnails keep their own shapes.
- **Playing wave (session 26):** the active row's static `graphic_eq` glyph is
  replaced by `PlayingWave` (four accent bars, 900 ms loop). It animates only
  while the transport is playing; a paused player freezes the bars. The queue
  panel's current row uses the same widget.
- **Rebuild note:** Kotlin changes ⇒ one full `flutter run` for M4 (Dart-only hot reload
  will NOT pick these up).

## 6. Detail screens & playback

Tap Artist/Album/Folder → push `/artist?name=` / `/album?name=` / `/folder?path=` —
one shared `GroupTracksScreen` (title, play-all + shuffle actions, SongTile list; header
art for artist/album). `groupTracksProvider` family on a sealed `GroupQuery`. `playTracks`
gains `{shuffle}` → handler shuffle before queue load. Video tap = pill "video player
arrives in M7" (playback is M7's media_kit work). Long-press multi-select stays M8.

## 7. Explicitly deferred

A–Z sidebar, nested preview strips (`rv_medias`), sort persistence, Playlists tab content
(needs favorites schema — M8), search (M8), video playback (M7), "Most played" precision.
