# M8 — Polish milestone (phased)

_Status: M8a shipped (analyze clean, 88/88 tests, commit in Session 17);
M8b–M8e pending._
All-Dart milestone (no Kotlin/Gradle changes) — verifiable in the same
device run as M7.

## Phases

| Phase | Scope | Notes |
|---|---|---|
| **M8a** | Settings cluster: sort + density persistence, theme picker (mode + accent), sleep timer (§10), settings hub rebuilt to Lark §11.1 sections | Everything persists to the v4 `app_settings` kv table |
| **M8b** | Playlists: schema v5 (`playlists` + `playlist_tracks`), Playlists tab (§17.2 create dialog), detail screen (§17.1), add-songs flow, play/shuffle wiring | Lark: `playlist_table` + `playlist_media_table` — same shape |
| **M8c** | Multi-select (§17.3: long-press → "N selected" toolbar, batch add-to-playlist + hide) + A–Z rail (`scrollable_positioned_list`, spec L1660) on Songs/Artists/Albums | Delete = hide (isHidden); MediaStore delete needs Kotlin → M9 |
| **M8d** | Lyrics fetch (the M5b deferral): keyless chain LRCLIB → Lyrics.ovh, optional Genius via `--dart-define GENIUS_ACCESS_TOKEN`, LRC cache reuse, settings toggle | **Groq Whisper BYOK → v1.1** (needs key-entry UI + audio extraction). Notification like-button needs custom Kotlin → M9 |
| **M8e** | Video deferred bits: Rotate button, more-sheet (aspect ratio), double-tap seek + arc ripples | Deferral list in M7 doc §3 |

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
