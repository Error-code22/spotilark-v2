# M8 — Polish milestone (phased)

_Status: M8a–M8f shipped (analyze clean, 145/145 tests, commits in Sessions
17–23) — **M8 is complete**. M8f was carved out by the Session-19 scope audit
(items that were promised for M8 in PLAN.md but appear in no planned phase);
M8e closed the M7 video deferral list._
M8a–M8e are all-Dart; M8f adds two small Kotlin system calls (battery
exemption + POST_NOTIFICATIONS), so it needs a full rebuild rather than a hot
restart.

## Phases

| Phase | Scope | Notes |
|---|---|---|
| **M8a** | Settings cluster: sort + density persistence, theme picker (mode + accent), sleep timer (§10), settings hub rebuilt to Lark §11.1 sections | Everything persists to the v4 `app_settings` kv table |
| **M8b** | Playlists: schema v5 (`playlists` + `playlist_tracks`), Playlists tab (§17.2 create dialog), detail screen (§17.1), add-songs flow, play/shuffle wiring | Lark: `playlist_table` + `playlist_media_table` — same shape. **SHIPPED** (Session 18) |
| **M8c** | Multi-select (§17.3: long-press → "N selected" toolbar, batch add-to-playlist + hide) + A–Z rail (`scrollable_positioned_list`, spec L1660) on Songs/Artists/Albums | Delete = user-hide (`isUserHidden`, schema v6 — NOT the scanner's `isHidden`, which a rescan rewrites); MediaStore delete needs Kotlin → M9. **SHIPPED** (Session 20) |
| **M8d** | Lyrics fetch (the M5b deferral): keyless chain LRCLIB → optional Genius → Lyrics.ovh, LRC cache reuse, auto-fetch on an empty lyrics page, settings toggle | Genius only via `--dart-define GENIUS_ACCESS_TOKEN` (no secrets in the repo); INTERNET declared in the MAIN manifest (release builds don't inherit debug's). **SHIPPED** (Session 21). **Groq Whisper BYOK → v1.1** (needs key-entry UI + audio extraction). Notification like-button needs custom Kotlin → M9 |
| **M8e** | Video deferred bits: Rotate button, more-sheet (aspect ratio), double-tap seek + arc ripples | **SHIPPED** (Session 23). See the M8e design section at the end of this doc |
| **M8f** | **Carried original-M8 scope** (Session-19 audit — none of it is in M8a–M8e): local **search** (`/search`, songs only), **battery-optimization** prompt ("Prevent music stop"), runtime **POST_NOTIFICATIONS** request on first play. Settings back-stack fix landed in M8c (Session 20) | **SHIPPED** (Session 22). Two Kotlin system calls → full rebuild. See the M8f design section at the end of this doc |

## M8a design

### Persistence (kv helper `AppSettingsStore`)
One tiny drift wrapper (`core/db/app_settings_store.dart`) — get/set/delete
over `app_settings` — used by every M8+ feature (the EqController keeps its
own inline access; not refactored to avoid churn in shipped M6 code).

Keys:
- `settings.theme.mode` → `system|light|dark`
- `settings.theme.accent` → accent NAME (never a hex — Lark lesson: names
  survive redesigns; also rebrands stay cheap)
- `settings.sort.<tab>` → `LibrarySort` name (per-tab, Lark persists all six)
- `settings.density` → `ListDensity` name
- `sleep.timer` → `{deadlineUtcMs, endOfTrack}` (Lark scheme key `SLEEP_TIMER`)

Pattern (proven in M6): Notifier stays synchronous with defaults; `build()`
kicks a fire-and-forget `_restore()`; `set()` writes through. A slow/failed
restore = defaults, never a crash.

### Theme picker (Lark §11.1 `theme_layout` + §13 trim)
`accentProvider` (Notifier<String name>) + persisted `themeModeProvider`.
`AppTheme.light/dark(accent)` take the runtime accent; `SpotilarkApp`
watches both. UI: Settings → Theme row (shows "System · Lark Yellow") →
bottom sheet: mode segmented row + accent swatch grid (Lark Yellow factory
default + Sky/Mint/Coral/Rose/Violet/Crimson). Deviation: Lark has a whole
online Theme Store (§13) — out of scope, documented.

### Sleep timer (Lark §10)
`SleepTimerController` (Notifier):
- State: `{endOfTrack, deadlineUtcMs, remainingMs}` — remaining ticks via a
  1s `Timer.periodic` only while a deadline is set (same pattern as the
  existing `positionTickerProvider`; watchers are just the settings row).
- Presets Off/15/30/45/60/90 + Custom (hour/min steppers) + **End of track**
  (subscribes `mediaItemProvider`; a NEW item starting = the selected track
  ended → pause + clear).
- Expiry → `audioHandlerProvider.pause()` (Lark: pause + AudioStopEvent; the
  predecessor did the same). No fade (documented deviation).
- Deadline persisted; restore-on-boot resumes the countdown if still future,
  silently clears if passed.

### Settings hub (Lark §11.1)
Personalize section (Theme, Sleep timer with live `tv_time` countdown) +
About. Cloud/hidden-files/language rows are v2+/M9 or absent — honest
absence over fake rows (project rule).

## M8a tests
- kv persistence round-trips: sort/density/mode/accent (real in-memory
  drift, container overrides — eq_controller_test harness).
- sleep timer: preset sets deadline + ticks; expiry pauses the (fake)
  handler and clears; end-of-track pauses on the next mediaItem; restore
  resumes / expired restore clears.
- settings widget test: theme sheet changes mode + accent live; sleep dialog
  arms a timer and the row counts down.

## M8b design (Session 18 — playlists)

### Schema v5
- `Playlists` (autoinc id, name, createdAtMs) + `PlaylistTracks`
  (composite PK `{playlistId, trackId}`, `position`). **No FK constraints on
  purpose** — tracks are soft-deleted (a file leaving the device keeps its
  row) and a playlist insert must never be rejected by an id the scanner
  hasn't written yet. Membership uniqueness without a row-id; duplicates in
  one playlist are a documented v1 deferral.
- Migration: `if (from < 5) { createTable(playlists); createTable(playlistTracks); }`
  in the additive branch. Codegen gate: `dart run build_runner build`
  (allowed — no Gradle).

### Data layer
- `watchPlaylists({sort})` — `customSelect` LEFT JOIN + COUNT (empty
  playlists survive), readsFrom both tables. Orders: newest → `created_at_ms
  DESC`, mostCount → `cnt DESC`, default/fallback → `name NOCASE` (a stale
  persisted sort never offered here must not break the stream).
- `watchPlaylistTracks(id)` — innerJoin, `ORDER BY position`; soft-deleted
  rows dropped, **hidden rows kept** (the user added them on purpose).
- `addPlaylistTracks` — dedupes against current members, positions continue
  after the current max (append-only order), one `batch` insert.
- `deletePlaylist` — explicit membership delete, then the playlist (no FKs).
- `renamePlaylist` / `removePlaylistTrack` — single-row writes.
- Repository passthroughs + `PlaylistController` (plain Provider-held
  service; every mutation swallows failures — the drift streams stay the
  truth, a tap never red-screens).
- Playlists tab sort options: Newest / Most count / A to Z. Manual arrange
  (Lark §17.1 sort icon) deferred with the reorder UI.

### UI
- **Head `+`** — only while the Playlists tab is selected (Lark §3.3).
  Opens the §17.2 dialog: "New playlist" / name field ("Playlist name") /
  Cancel + Create. Create stays disabled while the name is empty.
- **Playlists tab** — rows of placeholder tile + name + "N songs"; tap opens
  the detail; long-press → sheet with Rename / Delete playlist; empty state
  with a create CTA. Lark's "Recent played"/"Favorites (Liked)" rows are a
  documented deferral (favorites needs a column of its own).
- **Detail (§17.1)** — app bar (back, name, more menu: Rename / Add songs /
  Delete playlist; delete pops the screen), header card (cover + name +
  count + Play all / Shuffle — the `*_header_playlist` shape), members as
  `SongTile` (tap plays the playlist from that index; long-press → remove
  sheet with cover+title), list-end "Add songs" row, empty state CTA.
- **Add songs (§17.1 `fragment_add_songs`)** — every library song with a
  checkbox, bottom "Add N" button; re-picking an existing member is a
  dedupe no-op; pops back on add; missing-playlist guard.
- **Router** — `/playlist/:id` with child `/playlist/:id/add`; a bad id
  renders the not-found state (no crash).
- `SongTile`: gained `onLongPress` + `trailing` in the factory (M8c reuses
  both).

### Deferrals (documented, not silent)
Dynamic playlist covers (first member art) · duplicate members · manual
arrange/reorder · sort inside the detail screen · manage/multi-select icon
(§17.3 → M8c) · Recent played / Favorites rows · device-side song delete
(Kotlin → M9).

### M8b traps (cost real debugging time)
1. **Never `await driftStream.first` inside `testWidgets`.** Drift stream
   emissions can be TIMER-scheduled; fakeAsync never fires them without a
   pump, so the await hangs forever — and a hanging test body blocks the
   package:test timeout too (no rescue output). Read via `listen` +
   `tester.pump` + `sub.cancel().ignore()` (helpers in the test file).
2. **`UncontrolledProviderScope` does NOT dispose its container on
   unmount** (verified in `provider_scope.dart`). Unmounting leaves every
   provider subscribed, so `db.close()` waits on drift cancellation chains
   that need pumps → deadlock. Teardown order: unmount → `container.dispose()`
   → pump → `db.close()` → pump → await.
3. **`tester.tap` hits the element tree from the last build** — after
   `enterText`, the enabled-state rebuild needs `await tester.pump()` BEFORE
   tapping Create/Save, or the tap lands on the still-disabled button.
4. **Covered routes stay in the widget tree** — pushed screens duplicate
   texts with the tab underneath ("3 songs" on the row + in the header).
   Scope finders by screen type (`_onDetail`) and dialogs (`_inDialog`).
5. **Head Row overflow** — with the Playlists `+` the head overflowed by
   46px at ~400dp (Ahem's square glyphs exaggerate, but four 48dp buttons +
   wordmark is genuinely tight at 393dp). Fix: Flexible + ellipsis wordmark.
6. **Joined query `orderBy` takes `List<OrderingTerm>` directly** — the
   lambda form belongs to the plain `Selectable` API, not `..join(...)`.
7. **Companion defaults need `Value(...)`** — `position: Value(++pos)`,
   not a raw int, for columns with defaults.
8. **Riverpod 3 has no `valueOrNull`** — use `.value`.

### M8b tests (~new: 15)
- repository (7): create/list count · append+dedupe positions · order +
  soft-delete drop · remove · rename · cascade delete · three sorts.
- widget (8): head `+` playlists-only + create · empty-state create ·
  detail play-all/shuffle/row-tap queue · add-songs tick+append · long-press
  remove · long-press rename · more-menu delete+pop · bad deep link.

## M8c design (Session 20 — multi-select + A–Z rail)

### Schema v6 — why a new column, not reuse
`applyScan` upserts with `insertOnConflictUpdate`, and the scanner reports
`isHidden` from the FILESYSTEM (`isHiddenPath` — dot-files). Reusing that
column for "user deleted this song" meant **every pull-to-refresh would
resurrect every deleted song**. v6 adds `isUserHidden` (default false):

- `applyScan` never writes it (its companions omit the field), so deletions
  survive rescans.
- Every feed filters BOTH flags: songs, videos, groups (SQL `_groupWhere`),
  group detail, playlist detail, counts.
- Migration: `if (from < 6) addColumn(tracks, isUserHidden)`; existing rows
  default to false, so nothing disappears on upgrade.

### Multi-select (§17.3, trimmed to what v1 can honestly do)
- `selectionProvider` is a `Set<int>`; **empty = mode off** (no second flag
  to desync). Long-press starts it, tap/long-press toggles while active,
  deselecting the last row exits.
- The whole head is replaced: close · "N selected" · select-all; the tab
  strip is hidden (Lark's selection screen is modal) and system back exits
  selection first (`PopScope`).
- Operation bar above the minibar inset: **Add / Delete / Info**.
  - **Add** opens a playlist sheet (existing rows or "New playlist" → the
    §17.2 dialog), then confirms and clears the selection.
  - **Delete** sets `isUserHidden`, shows "N songs removed · Undo", and
    Settings → Library → "Removed songs" restores all (the only path after
    the snackbar expires).
  - **Info** is single-selection only: title/artist/album/duration/year/
    track/genre/file/folder/type/bitrate/size/play count.
- Deferred: Share / Ringtone (platform intents), multi-select on
  artists/albums/videos, per-item "play next / queue" panel, a full
  Recently-deleted list (the flag is already there).

### A–Z rail
- New dependency `scrollable_positioned_list 0.3.8` (Dart-only; already in
  the pub cache). A keyed lazy `ListView` cannot jump to a section outside
  the viewport, and offset estimation breaks with density/text-scale.
- `AlphabetList<T>` flattens sections into header/row entries, renders the
  rail (tap = animated jump, drag = scrub, letter bubble), and is used on
  **Songs, Artists, Albums only while the sort is A to Z** — grouping by
  title letter under "Newest"/"Most played" would lie about the order.
  `#` (digits/symbols/non-Latin starts) sorts after Z.
- Group headers are plain `labelLarge` in the hint colour; the rail sits in
  the last 28 dp of the list.

### M8c traps
1. **The rescan-resurrection bug** above — the reason for schema v6. Caught
   by reading `applyScan` before building UI on `isHidden`.
2. **`ref` after unmount**: the Delete snackbar's Undo action outlives the
   selection bar (clearing the selection unmounts it) → capture the
   repository/notifier/messenger BEFORE the await. Riverpod throws "Using
   ref when a widget is about to or has been unmounted".
3. **Riverpod 3 rejects duplicate overrides**: `ProviderScope(overrides:
   [x, ...extra])` with `x` also overriding the same provider throws
   "Tried to override a provider twice". Harness parameters must REPLACE.
4. **Drift streams in a fakeAsync settings test** leave a cache timer →
   "A Timer is still pending" and a hung `db.close()` in tearDown. The
   harness overrides `hiddenCountProvider`; DB verification uses a DIRECT
   query (safe in `testWidgets`), not a second subscription.
5. **`Ahem` + rail**: all letters are square glyphs and equal height, so the
   rail renders fine in tests; the bubble uses `inverseSurface` and was
   checked at the 400×900 phone viewport.
6. **RefreshIndicator over ScrollablePositionedList** compiles and renders;
   pull-to-refresh on the alphabetised tabs still deserves a device check
   (the empty-state Rescan button is the fallback).

### M8c tests (12 new, 103 → 115)
- DB (6): hide/count, **rescan does not resurrect**, scanner-hidden ≠
  removed, restore-all, playlist membership survives, group counts drop.
- Host widget (2): long-press → count → select-all → delete → undo;
  selection → add to a newly created playlist (pumped drift read).
- Rail (3): grouping rules ×2, far jump to Z + rail absent on "Newest".
- Settings (1): "Removed songs" row restores and the DB agrees.

## M8d design (Session 21 — online lyrics fetch)

### Source chain (best quality first)
`LyricsFetcher.fetch(Track)` (`lib/features/lyrics/lyrics_fetcher.dart`):

1. **LRCLIB** — `/api/get?artist_name&track_name&album_name&duration` when
   album + duration are known (whole seconds), else `/api/search?q=`. The only
   keyless source that returns SYNCED LRC, so it gets first refusal. Search
   prefers the first entry with `syncedLyrics`, then any `plainLyrics`;
   `instrumental: true` counts as "no lyrics".
2. **Genius** — only compiled in with
   `--dart-define GENIUS_ACCESS_TOKEN=…`. Search API → first hit's URL →
   scrape the `data-lyrics-container` blocks down to plain text (the API
   itself serves no lyrics). Brittle by nature, so it can never make the
   whole fetch fail; no key material ever lives in the repo (the reference
   APK's `GENIUS_*` values are treated as leaked and rotate separately).
3. **Lyrics.ovh** — plain text, last resort.

All HTTPS, 8 s per request, `User-Agent: Spotilark/0.1`. Each source returns
null for "no match"; transport errors are caught per source. Result states:
`found` (document + source + raw text), `notFound` (someone answered, nobody
has it), `failed` (nothing answered). The page words the last two
differently.

### Persistence + UI
- A hit is written to `<appDocuments>/lyrics/<trackId>.lrc` — the resolver's
  FIRST candidate since M5 — and `lyricsForTrackProvider` is invalidated, so
  the inline player line, the page and any later open all update at once.
- `LyricsPage`: local resolution wins; when it settles empty and Settings →
  Lyrics → "Search lyrics online" is ON (default — Lark fetches unprompted,
  and local `.lrc` always wins so the network is only used for lyric-less
  songs), the page auto-fetches ONCE per track and shows "Searching online…".
  The fetched doc is also held in page state, so a failed cache write still
  renders for the session.
- Empty state distinguishes idle ("Search online"), `notFound` ("Nothing found
  online for this song." + Try again) and `failed` ("Couldn't reach the lyrics
  services…" + Try again). Toggle off → says where to enable it, still points
  at the `.lrc` sidecar convention.
- Settings gained a Lyrics section; the switch persists as
  `settings.lyrics.online` in the kv table (default ON).

### Release landmine fixed here
The main `AndroidManifest.xml` had **no INTERNET permission**. Debug/profile
builds inherit it from their own manifests, so `flutter run` would fetch fine
while a RELEASE APK silently failed. Declared it in main — M8d needs it, and
M9 would otherwise have shipped "lyrics only work in debug".

### M8d tests (15 new, 115 → 130)
- `lyrics_fetcher_test` (9, MockClient — no live network): exact synced hit +
  short-circuit; exact 404 → search preferring synced; plain-only hit;
  Lyrics.ovh fallback; all-answer-no-match = `notFound`; all-throw = `failed`;
  instrumental; Genius scrape with a token (Lyrics.ovh never called); no token
  → Genius never contacted.
- `lyrics_fetch_ui_test` (4): auto-fetch → render + resolver invalidation;
  toggle off → zero requests + hint; dead network → message → Try again
  succeeds; all-404 → notFound wording.
- `settings_screen_test` (1): the switch flips and writes `0` to kv.
- `settings_persistence_test` (1): the toggle round-trips across containers;
  the no-database degradation test covers it too.

### M8d traps
1. **Auto-fetch leaks into render-only harnesses** — `player_shell_test` and
   `lyrics_page_test` stub the resolver with null; with the real toggle
   (default ON) the page would begin a fetch into the real DB, path_provider
   and network under fakeAsync. Both harnesses now force
   `lyricsOnlineProvider` OFF. Every future page harness must do the same.
2. **`decoded is Map ? … : null`** parses that `?` as a nullable type here
   (analyzer: "Conditions must have a static type of 'bool'"). Use an early
   `if (decoded is! Map) return null;`.
3. **SnackBar timer** — "Lyrics found · LRCLIB" keeps a 4 s timer; UI tests
   unmount before the pending-timer check (same lesson as S20).
4. **Request timeouts** — every request uses `.timeout(8s)`; MockClient
   completes immediately so the timer is cancelled, but a hanging double
   would leave a pending timer.
5. **INTERNET permission** above — debug ≠ release.

## M8f — carried M8 scope (Session-19 audit)

Found while the first full v5 run was on the phone: three things PLAN.md
promises for M8 exist in no planned phase, plus one navigation bug.

| Item | Today | Fix |
|---|---|---|
| **Local search** | Head search icon shows a "Search arrives in M8" snackbar | Search screen: one field over the in-memory song list (title / artist / album), tap → play in the results context. Lark has a tabbed search (songs/artists/albums); v1 can ship songs only. |
| **Battery optimization** | Nothing — no intent, no row, no permission | Settings → new Playback section: "Prevent music stop" row (`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` + `PowerManager.isIgnoringBatteryOptimizations` for state) and copy explaining why Android kills background audio. PLAN.md §4 risk 1. |
| **POST_NOTIFICATIONS (Android 13+)** | Declared in the manifest, never requested at runtime | Request at first play. audio_service 0.18 does not do it for us — small MethodChannel (or `permission_handler`). No-op on Android ≤12 (the test phone). |
| **Settings back-stack** | `context.go('/settings')` on a flat route table replaces the stack: no back arrow, system back exits the app | `context.push('/settings')`. Audit any other `go` that is used as "open a page". |

M8f is **v1 scope**, not polish: without the notification request a 13+ phone
shows no media controls, and without the battery prompt background playback is
killed. Provisional order: M8c → M8d → M8f → M8e (M8e is the most deferrable).

Deliberately **not** in M8f (v1.1+): Favorites / Recent-played playlist rows,
dynamic covers, duplicate members, manual arrange, the full Lark §11.1 settings
tree (playback/storage/scan/legal), cloud/auth/YouTube, device-side delete.

## M8f design (Session 22 — search, battery prompt, notifications)

### Local search (`/search`)
- The head magnifier now does `context.push('/search')` (no more "arrives in
  M8" snackbar). `SearchScreen` = AppBar `TextField` (autofocus) + results over
  `sortedTracksProvider` — the already-loaded library, so no query latency and
  no network.
- `searchSongs(tracks, query)` (pure, `features/search/data/song_search.dart`):
  every whitespace token must appear in title / artist / album,
  case-insensitive, order-independent ("queen opera" = "opera queen"). Blank
  query returns nothing → the screen shows "Search your library" instead of
  dumping the whole library.
- Rows reuse `SongTile`; a tap calls `playTracks(ref, results, startIndex)`, so
  the queue is the RESULTS list — searching then playing is one context.
- Songs only (v1): Lark's tabbed songs/artists/albums search would need grouping
  UI the milestone doesn't carry. Documented deferral, not an omission.
- Clear button restores the hint state; "No matches" quotes the query.

### Battery optimization ("Prevent music stop")
- Kotlin (`spotilark/system`): `isIgnoringBatteryOptimizations` (PowerManager),
  `requestIgnoreBatteryOptimizations` (`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`
  with the `package:` URI, falling back to the optimization LIST on OEMs that
  remove the dialog). Manifest gains `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
- Settings → Playback row mirrors the state ("Tap to allow" vs "Allowed — …")
  and opens the dialog. The row is a `StatefulWidget` with a
  `WidgetsBindingObserver`: the dialog is a separate activity, so the state is
  re-read on `AppLifecycleState.resumed` (and after the request returns, for
  OEMs that answer synchronously).

### POST_NOTIFICATIONS (Android 13+)
- Declared since M0 but never requested → on a 13+ phone the media notification
  silently never appears. `playTracks` now fires
  `notificationPromptProvider.maybeRequest()` **without awaiting** after the
  queue starts: audio must never wait on a system dialog.
- Asked **once per install**: kv `settings.notifications.asked`. Already
  granted → silent. After a denial (including "don't ask again") Settings →
  Playback → "Playback notifications" is the retry path; if the OS refuses
  again the snackbar offers "Open" → app notification settings. Below Android
  13 the Kotlin side reports granted and the request is skipped.

### Kotlin surface
`spotilark/system` (same style as the MediaStore channel):
`isIgnoringBatteryOptimizations`, `requestIgnoreBatteryOptimizations`,
`notificationsGranted`, `requestNotifications`, `openNotificationSettings`.
Every Dart wrapper catches platform errors and returns false — a missing OEM
API degrades the rows, never the app. The notification request shares the
existing `onRequestPermissionsResult` plumbing (request code 4244).

### M8f tests (12 new, 130 → 142)
- `song_search_test` (4): blank query; title/artist/album fields; multi-token
  AND in either order; case-insensitivity.
- `system_channel_test` (4): every method maps to the Kotlin name + the
  platform-error fallbacks; `NotificationPrompt` asks once and records it;
  silent when already granted.
- `search_screen_test` (2): head magnifier pushes the screen; live filtering;
  a tap plays the results list at the tapped row; multi-token miss wording;
  clear restores the hint.
- `settings_screen_test` (2): the battery row requests and flips to allowed;
  the notifications row requests and flips.

### M8f traps
1. **`playTracks` is called in many harnesses** — the new fire-and-forget
   prompt touches the kv store + the system channel on every play. Keep it
   fully guarded (try/catch over the whole body) and fake `systemChannelProvider`
   in harnesses that tap rows; an unmocked channel never answers under fakeAsync.
2. **Battery state is another activity** — never trust the state you had before
   `startActivity`; re-read on resume or the row lies until the next launch.
3. **One prompt, not one per play** — Android stops showing the dialog after two
   denials; a per-play prompt is both useless and hostile. The kv flag makes
   the Settings row the only retry path.
4. **Kotlin means a full rebuild** — hot reload/restart cannot add a MethodChannel
   or a manifest permission. (Same rule as M8d's INTERNET: debug manifests are
   not release manifests.)
5. **Token matching must include the album** — "queen" legitimately matches
   "Dancing Queen" by TITLE; test data must not assume artist-only matching
   (this cost one test run).

## M8e design (Session 23 — video extras)

Closes the M7 deferral list (§3 of `M7-video-design.md`) without touching the
music engine: the whole milestone rides on the existing `VideoEngine` seam.

### Rotate (`ll_switch_orientation`)
- Head-bar `screen_rotation` button toggles `SystemChrome
  .setPreferredOrientations` between the M7 landscape pair and `portraitUp`.
- Portrait is letterboxed by the same `Stack`/surface: the gesture zones are
  percentage-based (edges 25%, double-tap 40/20/40), so no portrait-only layout
  was needed after all — the M7 note that it would be was conservative.
- `dispose()` still forces portrait + manual system UI for the library route.

### More sheet (`iv_more`) + aspect ratio
- `showVideoMoreSheet` = a dark bottom sheet with Fit / Fill / Stretch mapped
  to `BoxFit.contain / cover / fill`; the active mode carries a check mark,
  and picking one applies immediately and closes (the video is the feedback).
- `VideoEngine` gained `BoxFit get fit` / `setFit`; the production engine just
  rebuilds media_kit's `Video` with the new fit (no controller restart, no
  seek, no audio gap). The default stays `contain` — Lark's source-ratio
  letterbox.
- `_openMore` cancels the 4 s auto-hide timer while the sheet is open and
  re-arms it on close (otherwise the controls vanish behind the sheet).

### Double-tap seek + arc ripple
- `onDoubleTapDown` records the position; `onDoubleTap` routes: left 40% =
  −10 s, right 40% = +10 s, middle 20% = play/pause (M7 behaviour preserved).
  The seek is clamped to `[0, duration]` by the existing `_seekTo`.
- Ripple = `_SeekRippleOverlay` (550 ms `AnimationController`): an expanding
  ~270° arc (`_ArcPainter`) + `fast_rewind/fast_forward` + `-10s`/`+10s`,
  aligned to the tapped side, `IgnorePointer` so the surface stays usable.
  Keyed by a monotonic `seq` so a second double-tap restarts the animation.
- Deliberate deviation kept from M7: no press-hold 5 s seek (Lark's gesture) —
  double-tap ±10 s is the shipped interaction.

### M8e tests (3 new, 142 → 145, all in `video_player_screen_test.dart`)
1. More sheet: opens, lists Fit/Fill/Stretch, picking Fill sets `engine.fit =
   cover`, the sheet closes, reopening shows the check on the active mode.
2. Rotate: toggles to `portraitUp`, then back to the landscape pair through
   the captured `SystemChannels.platform` calls.
3. Double-tap: left edge → `seek:50000` + `-10s` ripple that auto-hides; right
   edge → `seek:60000` + `+10s`; middle → pause once the controls are hidden.

### M8e traps
1. **`pumpAndSettle` never settles while the loading spinner runs** — emit a
   duration first (M7 tests all used single pumps; the sheet test needs
   settling for the modal animation).
2. **The centre double-tap has to hide the controls first** — the transport
   play button sits exactly at the centre; a single tap in the clear band under
   the head hides the overlay (wait out the 300 ms double-tap timeout), then
   the centre tap reaches the gesture surface.
3. **`BoxFit` stays engine-side** — the screen never touches media_kit types;
   the fit is a plain Flutter enum on the seam, so the fake engine can assert
   it.
