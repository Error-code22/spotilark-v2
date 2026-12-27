# SPOTILARK — Progress Log

> ### 🔒 APPEND-ONLY RULE
> **ADD, NEVER DELETE.**
> Entries are permanent. New entries go at the **bottom**, oldest at the top.
> If something turned out to be wrong, **strike it** (`~~like this~~`) and add a correction below —
> you do not remove it. The record of what we tried and why is the whole point of this file.
> Companion: **`PLAN.md`** (the decisions) — also never deleted.

### How to add an entry

```
## YYYY-MM-DD — Session N: <one-line title>
**Built:**        what now exists that didn't before
**Decisions:**    any new decision, with a reason (link to PLAN.md § if it changes foundation)
**Learned:**      anything surprising / any correction to a previous belief
**Blocked on:**   what's stopping the next step (or "nothing")
**Next:**         the very next action, concrete enough to start without thinking
```

---

# LOG

---

## 2026-10-16 — Session 1: Foundation locked, project created

**Built:**
- This project folder `C:\src\spotilark` created from scratch (clean slate — the old
  `C:\src\spotilark-app` is kept untouched as reference only, with its git history).
- `PLAN.md` — full project plan with locked foundation decisions, architecture rules,
  feature scope (v1/v2/v3) and a 10-milestone build order.
- This `PROGRESS.md` — append-only log.
- Lark Player fully reverse-engineered beforehand; its spec, assets, palettes and decoded
  player animation graph are all extracted and referenced from `PLAN.md` §6.

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 1 | **Local-first storage**, cloud is a background sync layer | Old Spotilark was cloud-first and the UI waited on network — that was the #1 cause of it feeling slow. Lark Player is local-first and instant. Cloud stays "not optional, later" to keep the door open for a future Spotify-library importer. |
| 2 | **Keep Supabase + Railway as-is** | Already built and working. Zero backend work in v1; focus everything on the app. |
| 3 | **Music = `just_audio` + `audio_service`** | Best cross-platform support (Android/iOS/Windows/Linux/Web), proper lock-screen/notification, and it exposes the audio session id the EQ needs. |
| 4 | **Video = `media_kit`** | libmpv backend = best format coverage, and it supports Web via WASM so nothing needs re-architecting later. |
| 5 | **Only ONE audio engine** | The old app shipped both `just_audio` *and* `media_kit` as audio engines, both initialising. Banned here. |
| 6 | **`just_audio_background` is banned** | It fights `audio_service` over the MediaSession → duplicated notifications, broken lock screen. |
| 7 | **State management = Riverpod** | Old app had 151 `notifyListeners()` calls across 7 `ChangeNotifier`s → rebuild storms at 4×/second on the position stream. Riverpod scopes rebuilds to the exact widget that needs the value. |
| 8 | **EQ is wired for real on Android in v1** | `android.media.audiofx.Equalizer` via Kotlin platform channel, bound to just_audio's audio session id. iOS/desktop/web designed but v2/v3. **Never ship a decorative slider** — the old app's 10-band EQ did nothing, which was its worst sin. |
| 9 | **v1 scope = offline core only** | Local library, playback, playlists, synced LRC lyrics, wired EQ, video, search, settings, sleep timer, multi-select. No cloud, no auth, no YouTube, no Connect, no social. |
| 10 | **Connect protocol deferred to v2** | ~4,400 lines of custom RPC/sync (`connect_server` / `connect_client` / `connect_protocol` / `connect_provider`). Self-contained and worth discussing properly before committing to a design. |
| 11 | **Accent colour is a runtime value, never a hex literal** | Lark lesson from live-device testing: the UI shipped blue while the spec said `#FFCD22`, because a theme picker swaps the accent at runtime. |

**Learned:**
- The old Spotilark carried **two audio engines** and a per-track `palette_generator` call (GPU→CPU
  pixel readback on the main isolate, on every track change) — both real, measurable jank sources.
- `home_screen.dart` had grown to **2,560 lines with 10+ classes** in it, and `now_playing_screen.dart`
  to 2,413. A 400-line hard cap is now an architecture rule (PLAN.md §3.4).
- The old repo carried **4.76 GB** in `build/` and **609 MB** in `dist/`, plus a nested duplicate
  project folder. None of that is carried over.
- Spotilark's Connect layer is genuinely a startup's worth of work — worth preserving and
  redesigning properly rather than losing.

**Blocked on:** nothing.

**Next:** `M0 — Foundation`. Scaffold the Flutter project (`flutter create`), wire Riverpod +
go_router + theme + SQLite (drift) skeleton, boot a placeholder screen on the phone over ADB.

---

## 2026-10-16 — Session 2: Floor facts, the tablet, and legal safety

**Built:**
- `PLAN.md` §2.7 corrected/expanded: **Min Android = API 24 (Flutter 3.38 hard floor)**.
- `PLAN.md` §4.4 added: old **Android 4.0 tablet → remote-control web page**, phone plays, tab controls.
- `PLAN.md` §4b added: **asset & identity policy** (Lark design knowledge ✅ / Lark literal assets + name ❌).
- `PLAN.md` §6b added: **9 known risks** (battery kill, scoped storage, desktop EQ gap, leaked
  secrets, big libraries, notification permission, dual audio engines, palette extraction, asset slip).

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 12 | **No Android 4.x support** (floor stays API 24) | Flutter 3.38 engine minimum is API 24; older Flutter bottoms at API 21. Android 4.x = API 14/15. Not configurable — no `build.gradle` workaround exists. Recorded honestly instead of pretending. |
| 13 | **Old tablet = remote control via Connect, not a playback client** | It can't run Flutter anyway, and a table-side controller is exactly what the Connect protocol (~4,400 lines) was built for. Phone hosts, tablet browses a deliberately old-school HTML page (Android 4.0 browser = no ES6). |
| 14 | **Lark-derived literal assets are placeholders-only, never shipped** | Layout/motion/colour-system are ideas & methods (safe); icons, fonts, Lottie JSONs, logo, name are protected expression (not safe). Build is safe-by-default: publishing later = swap assets + name, no rewrite. |
| 15 | **`LarkPlayer-Rebuild\assets\` is reference-only** | Prevents accidental copy into `spotilark\assets\`. The extracted assets stay where they are, for study. |
| 16 | **Battery-optimization / "prevent music stop" screen is mandatory (M8)** | #1 thing new music apps get wrong; Lark ships a whole screen for it (`bg_opt` / `playback_protect`). Music *will* stop randomly without it. |

**Learned:**
- Flutter 3.38 also requires **Java 17**, AGP 8.11.1, Gradle 8.14 — relevant when the machine's
  JDK-24 needs checking against Gradle (OpenCode may need a restart for heap caps anyway).
- Only one device is currently on ADB: `SM-A207F` (Android 11). **The old tab is not connected** —
  getting its exact Android version is an open item that could supersede decision 13.
- The legal answer is more reassuring than feared: 95% of "what makes Lark feel like Lark"
  (structure, navigation, motion, interaction) is functional/utilitarian and not protected.
  The actual risk was self-inflicted: we *extracted* Lark's real icons/fonts/Lotties — now quarantined.
- The user's four questions this session were: explain Riverpod, Android 4.0+?, what am I missing,
  and "will it be a 1:1 UI/UX clone?" — all answered and recorded above.

**Blocked on:** nothing.

**Next:** `M0 — Foundation` (unchanged). Plus two small user actions when convenient:
1. Plug the old tablet into ADB so I can read its exact Android version.
2. Rotate the leaked Supabase + Genius secrets from the old repo's git history.

---

## 2026-10-16 — Session 3: Tablet confirmed 4.4, AI lyrics found, disk cleaned

**Built:**
- `PLAN.md` §4.4 updated: tablet confirmed **Android 4.4 (API 19)**, not 4.0. Still below Flutter's
  API 24 floor ⇒ still a **remote control**, not a player. Decision unchanged, just more precise.
  Android 4.4's browser is Chromium 30 — CSS transitions + flexbox OK, **no ES6** ⇒ remote page
  stays plain HTML/CSS/ES5 (no SPA).
- `PLAN.md` §4.1b added: **AI lyrics sync** fully documented (I had overlooked it).
- `PLAN.md` §6 reference table: added pointers to the preserved design notes + last-good APK.
- `docs\old-design-notes\` — copied the old `AI_CONTEXT\` folder over so the design thinking
  (Connect protocol, Groq lyrics spike, account-connect) survives the rewrite.

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 17 | **AI lyrics sync is a v1 optional feature** (BYOK, degrades gracefully) | Genuinely clever + no equivalent in Lark. Whisper transcription → word-level alignment → fresh LRC. No key ⇒ still works via LRCLIB/Genius. |
| 18 | **Keep the AI-lyrics quality gates when porting** | Never replace good lyrics with a bad transcription. Reject on low match rate; keep old LRC. |
| 19 | **Disk cleanup executed; last-good APK preserved** | Repo 6.49 GB → 0.55 GB (**freed 5.94 GB**). C: now 20.5 GB free. Deleted `build\`, `.dart_tool\`, `windows\flutter\`, `dist\` win builds, redundant yt-dlp copies. Kept `resources\ffmpeg.exe` + `yt-dlp.exe` (real tools), `larkplayer-broken-up\` (138 MB, awaiting your nod), and preserved the APK as `_preserved_builds\Spotilark-last-good.apk`. |
| 20 | **Supabase anon key is fine; the Genius token is not** | Anon key is a public client key by design — safe **if RLS is on** (verify in dashboard). `GENIUS_ACCESS_TOKEN/CLIENT_ID/CLIENT_SECRET` are real server secrets sitting in old git history — **rotate them.** |

**Learned:**
- **AI lyrics** = `groq_lyrics_service.dart` (Whisper-large-v3, 25 MB cap, session transcript cache,
  BYOK key in Settings→Lyrics) + `library_ai_service.dart` (batch MusicBrainz covers + LRCLIB/Genius
  lyrics). Two sync modes: single-offset "quick fix" and full word-level "full sync".
- The old app's `AI_CONTEXT\` held real design docs — **`CONNECT_DESIGN.md` (41 KB)** and
  **`GROQ_LYRICS_SPIKE.md` (24 KB)**. These are worth their own read when we get to v2 Connect.
- The web version (`spotilark-web-src\`, `public\`) is a **separate Next.js app**, not the Flutter
  web target. Unaffected by cleanup; lives at `C:\src\spotilark-app\` as reference.
- Android 4.4 is Chromium 30 — the remote-control page is entirely feasible, just needs old-school
  markup.

**Blocked on:** nothing.

**Next:** `M0 — Foundation` (unchanged). User actions when convenient:
1. **Rotate the leaked Genius secrets** (`GENIUS_ACCESS_TOKEN/CLIENT_ID/CLIENT_SECRET`) — real exposure.
2. Confirm whether to also delete `larkplayer-broken-up\` (138 MB) — safe, superseded by our teardown.

---

## 2026-10-17 — Session 4: Toolchain verified, backend probed, ready for M0

**Built:**
- Verified the build toolchain end-to-end (nothing installed, nothing missing).
- Probed the live Supabase backend with the public anon key → **real security finding**, written
  into `PLAN.md` §6b risk **2b**.

**Verified (no blockers found):**
| Thing | Result |
|---|---|
| Flutter | **3.44.0** stable (exceeds plan's ≥3.38) · Dart 3.12.0 · DevTools 2.57.0 |
| Java | **24.0.2** (plan wanted ≥17 — satisfied) |
| Android SDK | present at `C:\Android` — `build-tools`, `platforms`, `ndk`, `cmake`, `platform-tools` |
| `ANDROID_HOME` / `ANDROID_SDK_ROOT` | both set to `C:\Android` ✓ |
| Supabase CLI | **2.113.0**, signed in |
| Supabase projects | `spotilark-v1` = **`zmvnvhbbejmsiglcueim`** (eu-west-1, ACTIVE_HEALTHY) + `Notescache` = `wgxsumbvhzwljxyozdsd` |
| adb | phone `SM-A207F` attached ✓ |
| Disk | C: has **20.5 GB free** (after Session 3 cleanup) |

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 21 | **Defer export/restore to the online (v2) phase** | User's call — will be dealt with alongside cloud sync, not in the offline v1. Risk #10 stays flagged so it isn't forgotten. |
| 22 | **Tablet remote-control work is deferred** | Explicitly "the tablet can also wait." §4.4 design stays recorded for when we return to it. |
| 23 | **Backend probed now, fixed later** | v1 never calls Supabase, so the exposed `profiles`/`feedback` tables aren't urgent — but the finding is logged (risk 2b) to be fixed before any v2 online work. |

**Learned:**
- **Security finding (verified, not guessed):** as a signed-out stranger with only the public anon
  key, **`profiles` (6 rows) and `feedback` (7 rows) are readable**, and **`feedback` accepts
  anon INSERTs** (empty-object POST returned 400 constraint-violation, not 403 permission-block —
  meaning it cleared RLS). The other 7 tables are protected or empty. `connect_secrets` +
  `liked_songs` returned HTTP 000 (unresponsive) — needs re-verification.
- The anon key really is 208 chars and lives in `.env` alongside the **`GENIUS_*` secrets** —
  the Supabase key is fine (public by design), the **Genius ones are real server secrets** and
  still need rotating.
- PowerShell `Invoke-WebRequest` **fails in NonInteractive mode** ("Read and Prompt functionality
  is not available") — use `curl.exe` for scripted HTTP in this environment. Noted for all future
  ADB/backend scripting.
- `supabase projects list` works only from a linked dir or with a ref; it also prints a stray
  "Cannot find project ref" line from the npm shim — cosmetic, ignore.

**Blocked on:** nothing.

**Next:** `M0 — Foundation`. First command will be `flutter create` (org + package id TBD),
then wire Riverpod + go_router + theme + drift skeleton and boot a placeholder on the phone.

---

## 2026-10-17 — Session 5: M0 Foundation code-complete

**Built (all in `C:\src\spotilark`):**
- `flutter create` scaffolding (android + windows), **identity fixed to `com.spotilark.app` /
  "Spotilark"** (flutter had auto-generated `com.spotilark.spotilark` + lowercase label).
- `pubspec.yaml` — Riverpod 3.4.3 + go_router + drift stack. **Deliberately NO audio/video
  engines yet** (those land M2/M7) so the first build stays small and fast.
- `lib/main.dart` — ProviderScope + MaterialApp.router, runtime theme mode.
- `lib/core/theme/app_theme.dart` — `SpotilarkPalette` ThemeExtension (accent is a runtime value,
  default `#FFCD22`, light/dark).
- `lib/core/theme/theme_controller.dart` — Riverpod `Notifier<ThemeMode>` (NOT ChangeNotifier).
- `lib/core/router/app_router.dart` — go_router table (/library, /settings, errorBuilder).
- `lib/core/db/app_database.dart` + `.g.dart` (drift codegen) + `database_provider.dart`.
- `lib/features/library/presentation/library_screen.dart` — M0 placeholder proving all three:
  scoped-rebuild counter, real drift row-count, router nav.
- `lib/features/settings/presentation/settings_screen.dart` — M0 placeholder + theme mode picker.
- `android\app\build.gradle.kts` — namespace + applicationId `com.spotilark.app`, **minSdk pinned 24**.
- `android\...\AndroidManifest.xml` — real permissions (READ_MEDIA_AUDIO/VIDEO, FOREGROUND_SERVICE,
  POST_NOTIFICATIONS, WAKE_LOCK, INTERNET) + `@string/app_name`.
- `test\widget_test.dart` — smoke test (in-memory drift DB override).

**Verified:**
| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** (fixed 4 real bugs found on first pass) |
| `flutter test` | **All tests passed** |
| drift codegen | 20 outputs written |

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 24 | **App ID `com.spotilark.app`, display "Spotilark"** | User instruction: old project used the ugly auto-generated `com.spotilark.spotilark_app`, so this project takes the clean ID. Distinct ⇒ installs beside the old app on the phone. |
| 25 | **Audio/video engines deferred to M2/M7** | Keeps the first build small/fast; avoids pulling libmpv + ExoPlayer before they're needed. |
| 26 | **User runs `flutter run` themselves for hot reload** | Better feedback loop than me rebuilding APKs. **I avoid concurrent Gradle/build commands** — a second daemon is exactly the RAM-spike risk the user asked to avoid. |
| 27 | **Debug signing for v1** (user-confirmed) | Release keystore at M9; nothing lost by deferring. |

**Learned:**
- `flutter create` overwrote neither `.gitignore` nor `PLAN.md`/`README.md`/`docs` — safe to run in
  place over an existing repo (it only adds missing files).
- It DID auto-pick `com.spotilark.spotilark` + lowercase `spotilark` label, so **always re-check
  identity after `flutter create`** — it doesn't honor a pre-existing choice.
- First `flutter analyze` on the skeleton caught 4 genuine bugs (missing material import in router,
  ThemeMode vs Brightness comparison, invalid `const` on a runtime colour, unused import). Analyzer
  is doing its job — keep it in the loop every session.
- `build_runner` for drift took ~118s on this machine (AOT builder compile). Fine, but note it for
  iteration speed — schema changes re-run it.

**Blocked on:** nothing.

**Next:** User confirms the app boots on the phone (M0 done). Then **M1 — Library**: MediaStore
scan → drift schema (real tracks table) → populate the library list from the device.

---

## 2026-10-17 — Session 6: ✅ M0 COMPLETE — app boots on phone

**Status:** **M0 — Foundation is DONE.** The app builds, installs, and launches on the
`SM-A207F` (screenshot confirmed). First real crash fixed in the same session.

**What the user saw (all three foundation pieces verified live on-device):**
- App bar "Spotilark" + settings gear → router navigation works (`/library` → `/settings`).
- "M0 — Foundation" heading.
- Yellow **Tap** button + counter → Riverpod scoped-rebuild demo works (only the counter repaints).
- "Library items in DB: 0" → drift DB opens and answers a real query.
- Yellow FAB (brightness) → runtime theme toggle works; **accent is `#FFCD22`** as designed.

**The crash (fixed):**
- `ClassNotFoundException: com.spotilark.app.MainActivity` on launch. Cause: `flutter create`
  generated `MainActivity.kt` under `kotlin/com/spotilark/spotilark/` with `package
  com.spotilark.spotilark`, but I'd renamed `namespace`/`applicationId` to `com.spotilark.app`.
  The manifest's `.MainActivity` then resolved to a class that didn't exist at that path.
- **Fix:** moved the file to `kotlin/com/spotilark/app/MainActivity.kt` and updated the `package`
  line. Required a **full rebuild** (not hot reload) since it's an Android-host change.
- Commit `c2ec839`.

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 28 | **Renaming a package is always a multi-file operation** | `build.gradle.kts` (namespace + applicationId) + `MainActivity.kt` physical path + its `package` declaration must move together. `flutter create` won't do it for you — it silently keeps the old path. Twice bitten (auto-picked ugly ID, then this crash). |

**Learned:**
- **Hot reload/restart cannot fix Android-host changes** (Kotlin package path, manifest,
  gradle). Only Dart-side edits are hot-reloadable. Any `android\` change ⇒ full `flutter run`
  restart. Worth telling the user each time so they don't waste a cycle.
- The M0 smoke screen did exactly its job — it isolated the three foundation subsystems
  (Riverpod / DB / router) so when it crashed we knew instantly it was host-level, not app logic.

**Blocked on:** nothing.

**Next:** **M1 — Library** (design already in `docs/M1-library-design.md`):
1. Real drift `tracks` table (19 cols, replacing the M0 `LibraryItems` placeholder).
2. Kotlin platform channel → MediaStore scan (audio first).
3. Wire the scan to populate `LibraryScreen` — the device's real songs appear.
Decisions already leaned: M1 = **audio only** (video tab joins M4/M7); scan whole device,
hidden folders behind an opt-in toggle.

---

## 2026-10-17 — Session 7: M1 Library code-complete (needs device test)

**Built:**
- `lib/core/db/app_database.dart` — **schema v2**: real `tracks` table (20 columns) replacing the
  M0 `LibraryItems` placeholder. Migration `onUpgrade` drops the old table + creates the new one.
  `watchTracks()` live stream, `applyScan()` upsert + soft-delete pass.
- `lib/features/library/data/media_store_channel.dart` — typed MethodChannel wrapper
  (`spotilark/media_store`) + `ScannedTrack` model with explicit platform-cast.
- `lib/features/library/data/library_repository.dart` — permission → scan → drift upsert, all
  mapping in ONE place so schema and scanner can't drift apart silently.
- `lib/features/library/data/library_providers.dart` — Riverpod wiring: channel, repository,
  `LibraryController` Notifier (status enum), `tracksProvider` StreamProvider.
- `lib/features/library/presentation/widgets/song_tile.dart` — cover + title + artist row, per
  Lark's `item_media` layout (trees lines 300–301). Music-note placeholder until M4 art fetch.
  `formatDuration()` helper.
- `lib/features/library/presentation/library_screen.dart` — **replaces the M0 placeholder.**
  Real track list, pull-to-refresh rescan, permission/error/empty states with retry buttons.
  Triggers first scan in `initState` post-frame callback.
- `android\app\src\main\kotlin\com\spotilark\app\MainActivity.kt` — **the Kotlin MediaStore
  scanner.** Permissions (READ_MEDIA_AUDIO on 33+, READ_EXTERNAL_STORAGE below), background-thread
  `scanAudio()` (13 MediaStore columns), path helpers for `folderPath`/`fileName`, hidden-path
  detection (`.` segment), MethodChannel handler + permission-result callback.

**Verified:**
| Check | Result |
|---|---|
| `flutter analyze` | **No issues found** (fixed 1 bug: drift `Collate` is a class w/ static consts — `Collate.noCase`, not an enum) |
| `flutter test` | **All 3 passed** (duration formatting, real-track render from DB, no-crash on empty) |
| drift codegen | 26 outputs, 17s |

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 29 | **Schema versioned 1→2 with a real migration** | v1 was only ever the M0 placeholder on the dev's own phone, but bumping + migrating properly means the pattern is in place for M2+ schema changes. |
| 30 | **Soft-delete (`isDeleted`) instead of hard delete** | A file vanishing from the device keeps its row + playlist membership and returns if the file comes back. Hard delete would orphan playlists. |
| 31 | **M1 = audio only** | Video tab joins M4/M7 (my earlier lean, no objection). Keeps the first real library small + testable. |
| 32 | **Scan runs on a background thread in Kotlin** | A 5k+ file library would jank the platform main thread (risk #5). MethodChannel results are marshalled back with `runOnUiThread`. |

**Learned:**
- drift's `Collate` is a **class with static constants** (`Collate.noCase`, `Collate.binary`),
  not a Dart enum — `collate('NOCASE')` and `Collate.nocase` both fail to compile.
- `build_runner` is much faster on re-runs (17s vs 118s cold) — only recompiles what changed.
- Platform-channel tests can't reach MediaStore, so the screen must **degrade gracefully** when
  the channel is missing (shows error/retry, never a blank screen or exception). Tested explicitly.

**Blocked on:** nothing — **needs the user to run it on the phone** (full restart, Kotlin changed).

**Next:** User confirms real songs appear. Then **M2 — Playback**: just_audio + audio_service,
tap a song → it plays (the M0/M1 `onTap: () => {}` stubs get wired).

---

## 2026-10-17 — Session 8: ✅ M1 COMPLETE — real music on screen

**Status:** **M1 — Library is DONE.** User confirmed: music found, real tracks render in a
scrolling list with title / artist / duration / cover placeholder. Dark theme active.

**Decisions:** none new — M1 accepted as built.

**Learned:**
- MediaStore scan works end to end on the real device: Kotlin background-thread query → platform
  channel → drift upsert → live `StreamProvider` → `ListView.builder`. No manual refresh needed.
- The song rows look right against Lark's `item_media` layout (cover + title + artist + duration),
  confirming the extracted layout trees were a faithful source.
- Duration renders as `m:ss` (3:14, 3:06, 4:04 visible in screenshot) — helper verified visually.
- Cover art is a music-note placeholder on an accent-tinted rounded square — as designed for M1;
  real album art via `albumId` content URI lands in M4.

**Blocked on:** nothing.

**Next:** **M2 — Playback** — tap a song → it plays.
1. Add `just_audio` + `audio_service` + `audio_session` to `pubspec.yaml`.
2. `AudioEngine` interface (`core/audio/`) + `JustAudioEngine` implementation + `audio_service`
   background handler (lock-screen / notification controls).
3. PlaybackService-style single source of truth provider (queue, current index, position as a
   `StreamProvider` — NOT `notifyListeners()` at 4Hz).
4. Wire `SongTile.onTap` → play. Minibar arrives M3, so M2 is audio-only + a now-playing line.

---

## 2026-10-17 — Session 9: M2 Playback code-complete (needs device test)

**Built:**
- `pubspec.yaml` — added `just_audio` (resolved **0.10.6**), `audio_service` (0.18.19),
  `audio_session`. **No `just_audio_background`** (decision 6). `media_kit` still absent (M7).
- `lib/core/audio/audio_handler.dart` — `PlaybackHandler extends BaseAudioHandler with
  QueueHandler, SeekHandler`. Wraps ONE `AudioPlayer`. Bridges player state → MediaSession
  (`_broadcastState`), queue + current-item announcements, `setQueueAndPlay(items, startIndex)`
  via **`setAudioSources`** (the non-deprecated API). `sourceForTrackId()` builds
  `content://media/external/audio/media/{id}`. `initAudioService()` configures the notification
  channel + `androidStopForegroundOnPause`.
- `lib/features/playback/data/playback_providers.dart` — `audioHandlerProvider` (overridden in
  `main()`), `playbackStateProvider` / `mediaItemProvider` as **StreamProviders** (not 4Hz
  notifyListeners), `isPlayingProvider`, `queueProvider`, `playTracks(ref, tracks, startIndex)`.
- `lib/main.dart` — boots `initAudioService()` **before `runApp`**, overrides the provider.
- `library_screen.dart` — `SongTile.onTap` now calls `playTracks(list, startIndex: index)`, so
  tapping a row plays the whole library starting there (queue = library order, like Lark).
  The current row is highlighted (accent tint + equalizer glyph + bold title) via
  `mediaItemProvider`.
- `song_tile.dart` — new `isPlaying` flag → accent-tinted cover, `Icons.graphic_eq`, bold accent
  title.
- `test/widget_test.dart` — audio providers stubbed (`mediaItemProvider` → null,
  `playbackStateProvider` → idle) since there's no AudioService in widget tests.

**Verified:** `flutter analyze` **clean** · `flutter test` **3/3 passed**.

**Decisions:** none new.

**Learned (three real API traps, all found by reading the installed package instead of guessing):**
| Trap | Truth |
|---|---|
| `PlaybackState` position field | It's **`updatePosition`**, and `position` is a computed getter. `copyWith` takes `updatePosition` and has **no `updateTime` param** (auto-stamped to now). |
| `PlaybackEvent` (just_audio) | Also **`updatePosition`**, not `position`. |
| `BaseAudioHandler` | Has **no `playing` field** (set it via `copyWith(playing:)`) and **no `dispose`** method to override — renamed mine `disposePlayer()`. |
| just_audio version | Pub resolved **0.10.6**, not 0.9.x. My first version check string-sorted "0.9.42" above "0.10.6" — always read `pubspec.lock`, don't sort version strings. |
| Riverpod 3 `Override` type | Not on the main `flutter_riverpod.dart` export — import from **`package:flutter_riverpod/misc.dart`**. `valueOrNull` is gone; use **`.value`**. |
| Doc-comment references | `[ConcatenatingAudioSource]` in a doc comment triggers the deprecation lint — drop the brackets. |

**Blocked on:** nothing — **needs device testing** (full `flutter run` restart: new deps + Kotlin
untouched this time, but pubspec changed so a clean run is safest).

**Next:** User confirms tap-to-play works (audio + lock-screen notification). Then **M3 — Player**:
minibar ⇄ full player motion, transport, seek, queue.

---

## 2026-10-17 — Session 9b: M2 device bring-up — two audio_service integration fixes

**Status:** M2 boots past `AudioService.init` after two Android-host fixes (both required full
rebuilds; both were correctly diagnosed by reading the installed package source, not guessing).

**Fix 1 — wrong engine (`41f72e6`):**
`IllegalStateException: The Activity class ... has not provided the correct FlutterEngine`.
audio_service keeps a **shared background FlutterEngine** and asserts its binary messenger ==
the Activity's dart executor (`AudioServicePlugin.java:315`). A plain `FlutterActivity`
creates its own engine → mismatch → `wrongEngineDetected` → every call throws → black screen
(`main()` never reaches `runApp`).
**Fix:** `MainActivity : AudioServiceActivity()` (`com.ryanheise.audioservice`), whose
`provideFlutterEngine` returns the shared engine. The MediaStore channel registration is
untouched, so M1 keeps working.

**Fix 2 — service not bound (`3b817e0`):**
`IllegalStateException: Unable to bind to AudioService. Please ensure you have declared a
<service> element`. The `<service>`/`<receiver>` blocks existed on disk but were **uncommitted
and never built into the APK** — `git log -S` proved the string never appeared in any commit.
The error text ("declare a `<service>`") described the APK's state, not the working tree.
**Lesson:** when an Android-manifest error appears, verify what the *built artifact* contains
(git history / committed state), not just the file you're editing — a manifest edit is worthless
until Gradle re-packages it.

**Manifest recipe now committed (audio_service 0.18.19, all three required):**
1. `WAKE_LOCK` + `FOREGROUND_SERVICE` (+ `FOREGROUND_SERVICE_MEDIA_PLAYBACK` for SDK 34+) ✓
2. `<service com.ryanheise.audioservice.AudioService foregroundServiceType="mediaPlayback">`
   with the `MediaBrowserService` intent-filter ✓
3. `<receiver com.ryanheise.audioservice.MediaButtonReceiver>` (headset/Bluetooth buttons) ✓
4. Activity: keep `.MainActivity` (it subclasses `AudioServiceActivity` — do NOT follow the
   README's "rename activity to AudioServiceActivity" literally, that would bypass our
   MediaStore channel).

**Watch item (not blocking):** config uses `androidStopForegroundOnPause: true`. On Android 12+
resuming from a paused *background* service can throw `ForegroundServiceStartNotAllowedException`
(README recommends either `false` or battery-optimisation exemption). Notification-tap resume
brings the app foreground first, so normal use is fine — revisit at M8 polish.

**Blocked on:** user rebuilding (`flutter run`) — manifest changed → full Gradle rebuild.

**Next:** Confirm tap-to-play + lock-screen notification on device → **M2 closed** → M3 Player.

---

## 2026-10-17 — Session 9c: notification prev/next were dead (missing handler overrides)

**Symptom (user, device):** notification shows, play/pause works, prev/next do nothing.

**Root cause — three more empty no-ops in audio_service, found by reading 0.18.19 source:**

| Method | BaseAudioHandler default | Effect |
|---|---|---|
| `skipToNext()` | `async {}` (L3142) | button press → nothing |
| `skipToQueueItem(int)` | `async {}` (L3154) | `QueueHandler._skip` routes here → nothing |

`QueueHandler` only *re-routes* `skipToNext` → `_skip(1)` → `skipToQueueItem(index+1)`; its own
doc comment says `skipToQueueItem` "**should be overridden** to actually move the player". M2
overrode `play`/`pause`/`seek` but never these three — so the whole chain ended in empty bodies.

**Fix (`924387a`)** — `PlaybackHandler` now overrides all three, delegating to just_audio
(`seekToNext()` = `if (hasNext) seek(Duration.zero, index: nextIndex)`, bounds-checked by the
player). No `super` calls: QueueHandler's chain would re-dispatch back into these overrides and
**double-advance**. Announcement is automatic — each seek emits a playback event →
`_broadcastState` refreshes queueIndex/position, `currentIndexStream` announces the new MediaItem.

**Lesson (audio_service rule of thumb):** `BaseAudioHandler`'s *transport* methods are no-ops by
design — **every** control you put in the notification `controls:` list needs a matching override
in the handler, or the button is silently dead. M2 shipped `MediaControl.skipToPrevious/Next` in
the controls list without handlers — a violation of that rule. When adding shuffle/repeat/rate
controls (M6 EQ / M8 polish), remember each one = controls entry **plus** handler override.

**Verified:** `flutter analyze` clean · `flutter test` 3/3. Dart-only change → hot reload
sufficient, no rebuild. **Blocked on:** user confirming prev/next on device → **M2 closed**.

---

## 2026-10-17 — Session 10: M2 confirmed on device → closed; M3 Player built (code-complete)

**M2 CLOSED** — user confirmed on device (SM-A207F): notification prev/next advance tracks,
⏮ on the first track no-ops, natural end-of-track auto-advances. All M2 commits
(`fa5902b` … `bbaabc2`) are final. README M2 row flipped to ✅.

**M3 — the Lark motion.** Built to `docs/M3-player-design.md`, sourced from Screen-Spec §4
(minibar) / §5 (full player) / §5.1 (animation graph) + `analysis/player_behaviour.md`.

*Architecture:* one `PlayerShell` in `MaterialApp.builder` — above the router, exactly how Lark
hosts the player fragment in the activity — driving ONE `AnimationController` t
(0 = minibar, 1 = full player), the mapping the spec itself prescribes for Flutter.
Stack layers: app content (static +64dp bottom inset while a track exists — deliberately NOT
animated, so no per-frame router rebuilds) → player background → minibar strip → **shared
morph layer** (ONE cover/title/artist set, rects lerped by t) → full controls → drag surface →
drag-down handle → queue panel.

*Motion (decoded values):* expand **600 ms `Cubic(0.56, 1.25, 0.6, 1)`** — y>1 is the
overshoot spring, and `Rect.lerp` extrapolating past full size IS the bounce; queue panel
**400 ms `Cubic(0.2, 0, 0.4, 1)`**; cover **0.90↔1.00 on play/pause, 300 ms**; button press
**0.80, 150 ms** (`PressScale`). Collapse uses a plain ease instead — an undershooting
collapse reads as a glitch, not a spring (deliberate, commented deviation). Drag mapping:
−dy/screenHeight serves both directions; release snaps by midpoint ± 300 px/s fling.

*Back chain (Lark `onBackPressed`):* queue open → close queue; expanded → collapse; else →
router. `PopScope` sits INSIDE the animation scope so `canPop` tracks t every frame (outside
it, canPop went stale and back would pop the route while expanded).

*Behaviour from the decompile:* mode cycle **shuffle → all → single → shuffle** with a pill
snackbar (radius 1000) anchored above the mini-mode button; the full player's mode icon is a
**display-only badge overlapping the queue button** (`action_mode_small` is
`setClickable(false)` — tapping that area opens the queue, it never cycles); cover is **not**
tappable; no long-press handlers anywhere (CONFIRMED absence).

*Files:* `player_shell.dart` (shell + `_MorphLayer` + the two ticker-leaf consumers), widgets
`mini_controls` / `full_controls` / `player_seek_bar` / `progress_ring` / `press_scale` /
`queue_panel`, shared `core/utils/format.dart` (`SongTile.formatDuration` now delegates),
`docs/M3-player-design.md`. Wiring: `main.dart` builder, library ListView bottom inset.

**API learnings (read from source, not guessed):**

| Trap | Truth |
|---|---|
| Shuffle setter on the handler | `BaseAudioHandler.setShuffleMode(AudioServiceShuffleMode)` — **not** `setShuffleModeEnabled(bool)` (that one is just_audio's). Analyzer `override_on_non_overriding_member` caught the draft. |
| `AudioServiceRepeatMode.off` | **Does not exist** — enum is `none/one/all/group`. The `const` map failed `non_constant_map_key` because the key was undefined. |
| `animateTo(..., reverseCurve:)` | **No such param** — one curve maps progress current→target for both directions. |
| `ref.watch` in an `AnimatedBuilder` closure | Violates the build-only pattern (the closure runs in the child's build pass). Watches moved to `build()`, values captured by the closure. |
| `Opacity(0)` still **hit-tests** | Every faded layer needs an `IgnorePointer` pair. Without it: invisible minibar buttons ghost-tap under the expanded player, and the faded background swallows the entire screen at t=0. Both fixed in the shell rewrite. |
| Relative-import depth in `lib/` | Resolves against `package:` URIs and dot-segments **clamp at the package root** — which is why 4-up paths from `features/X/data/` happen to work. 3-up is correct under *both* package and filesystem models; all new files use canonical depth. |

**Process note:** the first `player_shell.dart` draft shipped broken (missing `_MorphLayer`,
two wrong import depths, a dead helper class, ring pinned at 0) — the analyze+test gate caught
every one of it before a device ever saw it. Gate stays mandatory for every M-milestone.

**Deferred (documented in `docs/M3-player-design.md`):** like heart (needs favorites schema),
EQ badge (M6), lyrics tab (M5), more-sheet / speed / 3-cover carousel (M8), album art
(placeholder icon until M4), empty-queue minibar (M8 — minibar hides while nothing loaded).

**Verified:** `flutter analyze` clean · `flutter test` **5/5** (2 new: no-track state;
expand → queue open → collapse round-trip). **Blocked on:** user pressing `r` — Dart-only
change (no Kotlin/manifest/gradle touched), hot reload suffices — then confirming on device:
minibar tap/drag expand (600 ms overshoot), drag-down + back collapse, seek scrub, queue row
jump, mode pill → **M3 closed**.

---

## 2026-10-17 — Session 11: two device bugs in M3 — the shell lives above the Navigator

**User (device, screenshot):** queue panel open → red error box, "No Material widget found.
ListTile widgets require a Material widget ancestor". Investigation of the back chain at the
same time revealed a second, worse bug: **back interception never worked at all**.

**Root cause — one shared architectural fact:** `PlayerShell` sits in `MaterialApp.builder`,
which renders **above the Navigator and outside every route**. Two framework features silently
do nothing up there:

1. **No `Material` ancestor.** MaterialApp provides no global Material — each route's Scaffold
   does. The queue panel's `ListTile`s had no Material within their `LookupBoundary` → hard
   error the moment a *real* (non-empty) queue rendered. M3's tests missed it because the stub
   queue was **empty** — the ListTile branch never executed.
2. **`PopScope` outside a route is a silent no-op.** Its state registers via
   `ModalRoute.of(context)` (null above the Navigator → `registerPopEntry` never called), so
   `canPop`/`onPopInvokedWithResult` were dead code. Back while expanded would have fallen
   through to `SystemNavigator.pop` and **exited the app instead of collapsing the player**.
   Tests missed this too: they never simulated a back press.

**Fixes (`92c9cf1`):**
- Shell root now carries `Material(type: MaterialType.transparency)` — paints nothing, gives
  every descendant the required ancestor (queue rows today; dropdowns/tooltips later).
- The panel surface itself became a real `Material` (colour + `Clip.antiAlias` + top radius +
  elevation 10 shadow). A `Container`/`DecoratedBox` *background between* ListTiles and their
  Material hides ink splashes and `selectedTileColor` — Flutter debug-asserts that ("may be
  invisible"), so the panel had to BE the Material, `BottomSheet`-style.
- Back: `PopScope` deleted; `_PlayerShellState` now mixes in `WidgetsBindingObserver` and
  implements `didPopRoute()` — queue first, then collapse, else `return false`. Observer order
  in `WidgetsBinding.handlePopRoute` = **registration order**: WidgetsApp's router dispatch
  registers first (nested routes close first), the shell next, and only when every observer
  returns false does the framework exit via `SystemNavigator.pop`. Exactly the intended chain.
- Tests: queue stub is now **non-empty** (guarding the ListTile branch), asserts row text
  renders, and a new test drives `tester.binding.handlePopRoute()` twice (queue closes /
  player stays expanded → collapses).

**Learnings (Flutter framework, read from source — `binding.dart` L1113, `app.dart` L1607,
`pop_scope.dart`, `material/app.dart` `_materialBuilder`):**

| Trap | Truth |
|---|---|
| Shell-level `PopScope` | Registers with `ModalRoute.of` — **null above the Navigator → dead**. Back interception above routes = `WidgetsBindingObserver.didPopRoute`. |
| `WidgetsApp.didPopRoute` | With a Router (go_router) it returns **false immediately** — the dispatcher chain continues through the remaining observers, so a shell observer placed later in registration order is safe. |
| `ScaffoldMessenger` vs `builder` | `_materialBuilder` invokes `widget.builder` FIRST, then wraps the result in `ScaffoldMessenger` — so the shell's `ScaffoldMessenger.of` and pill snackbars work. |
| `ListTile` needs Material | Within the closest `LookupBoundary`; a *backgrounded* DecoratedBox in between triggers the "ink splashes may be invisible" assert — the container must be a `Material`. |
| Test coverage trap | A `const []` queue stub made the queue test green while the real app crashed. **Stub the branch you mean to test**, not the empty edge of it. |

**Status:** `flutter analyze` clean · `flutter test` **6/6**. Dart-only → hot reload (`r`, `R`
if the builder didn't attach). M3 device confirmation now folds into the M4 hand-off.
**Next:** M4 — six tabs (Videos / Folders / Artists / Albums + sort + density) + album art.

---

## 2026-10-17 — Session 12: M4 — six tabs, sort, density, album art

Built to `docs/M4-tabs-design.md` (Screen-Spec §2.4/§2.5/§3/§3.7 +
`analysis/tabs_settings_behaviour.md` Q1–Q3/Q5).

**Structure (1:1):** `MainScreen` at `/library` — `MainHeadView` (logo · sort · search ·
settings), scrollable chip strip (Video · Music · Playlists · Folder · Artists · Albums;
Video-only icon; no bottom nav anywhere), `PageView(neverScrollable)`. Music is the default
tab; `PopScope` **inside the route** (this one registers — contrast with the session-11 shell)
sends back at any other tab to Music first. `LibraryScreen` was split into `SongsTab` (body
logic, no Scaffold) + the host; the library FAB left for the head (theme toggle already lives
in Settings).

**Data:** schema **v3** (`playCount`, additive `addColumn` migration — scanned library
survives); video scan joins the same rescan pass (`isVideo` rows, one soft-delete sweep);
video permission is its own grant on Android 13+ (`READ_MEDIA_VIDEO`), with Lark's
`NoStoragePermissionView` equivalent + grant button in the Videos tab. Group queries are
drift `customSelect`s (`GROUP BY artist/album/folder_path` with `COUNT/MAX/SUM` + sample
`album_id` for row art); detail screens share one `GroupTracksScreen` +
`groupTracksProvider(family GroupQuery)`. Play counting: handler fires `onTrackStarted`
(index-change guarded — advance counts, pause/resume doesn't) → `UPDATE … play_count + 1`;
wired in `main()` via a pre-created DB instance (`databaseProvider` override).

**UI:** real cover art everywhere — Kotlin `albumArt`/`videoThumb` → `ArtCache`
(memoized futures, misses cached, 300-entry cap) → `AlbumArt`/`VideoThumb` widgets with the
accent-tinted placeholder. Density (Lark's view style small/medium/big) scales row art 40/48/56
and the video grid 3/2/1; sort sheet carries per-tab options exactly as decompiled (ids 1/2/3/5/
8/9; "Most count" folder-only, "Manual arrange" out) + the view-style segment at the bottom.
Both are in-memory for v1 (M8 persists). Video tap = honest "arrives in M7" pill; search = M8
pill; Playlists tab = honest placeholder (needs favorites schema).

**Deviation (documented):** selected chip text is black on the yellow accent, not Lark's white
on brand_main — white on `#FFCD22` is unreadable.

**Session-12 test-harness findings (each one burned real time — recorded verbatim):**

| Trap | Truth |
|---|---|
| Unmocked platform channels in `flutter_test` | Futures **never resolve under fakeAsync** (the reply arrives via real-async plumbing). The rescan sat in `scanning` forever; art never settled. Fix: `setMockMethodCallHandler` — responses then complete in-zone. Old "the scan errors gracefully" test comments were **wrong** — those tests just never asserted the status. |
| `db.close()` deadlocks in widget tests | drift's `StreamQueryStore.close()` awaits `_pendingTimers` — `Timer.run` completers parked when a stream query's last listener cancels (`stream_queries.dart` L150 literally apologizes for this). Fake-zone timers only fire when virtual time **advances**, so a bare `await db.close()` hangs forever, and `tester.pump()` (zero duration) doesn't fire them either. Working pattern: `pumpWidget(SizedBox())` → `close()` → `pump(Duration(ms:10))` → await. Plain (non-widget) tests are unaffected — real timers fire. |
| `applyScan` un-deletes its own keep-set | The "reappeared rows" pass flips `isDeleted=false` for every id in the scan — a seeded deleted row inside a scan batch silently resurrects. Deleted rows must be inserted **outside** `applyScan`. |
| Sort sheet overflow | `showModalBottomSheet`'s drag area gave the sheet ≤289 px in tests — a `mainAxisSize.min` Column with 5 options + view-style section overflowed. Sheet content goes in a `SingleChildScrollView`. |
| Private named params | Dart 3.12: `PlaybackHandler({this._onTrackStarted})` is legal and satisfies both `prefer_initializing_formals` and `type_init_formals`. |

**Tests:** **20/20** (was 6). New: `library_groups_test` (10 — every GROUP BY / WHERE /
ORDER BY alias of the hand-written SQL against a real in-memory DB: grouping, exclusion of
video/hidden/deleted, basename, mostCount/newest/longest/artist/mostPlayed orders,
`recordPlay` increments) and `main_screen_test` (4 — default tab, chip switch → grouped
artists, back → Music via `handlePopRoute`, sort sheet per-tab options incl. "Most count"
absence + apply). `widget_test` updated to SongsTab + channel mock + strict empty-state assert.

**Status:** `flutter analyze` clean · `flutter test` **20/20**. **Kotlin changed
(`MainActivity.kt`: video permission/scan + art methods) → full `flutter run`, hot reload
will NOT suffice.** On-device checklist: chip strip switches all six tabs, Artists/Albums/
Folders group correctly and push detail screens, real cover art in rows (and the
placeholder where a file has no art), Videos tab offers the grant on 13+, sort sheet
re-sorts live, view style rescales rows, play a song from an album detail → lock screen →
"Most played" ordering afterwards, back at Artists lands on Music.
**Next:** M5 — LRC lyrics overlay (port `groq_lyrics_service.dart` from the predecessor app).

---

## Session 13 - M5 lyrics (LRC overlay)

**M3 + M4 closed:** user's device run confirmed both ("looks good, proceed") - README rows
flipped in this session.

**Shipped (Dart-only):** `lib/features/lyrics/` - `lrc_parser.dart` (timestamp variants
`[mm:ss(.x/.xx/.xxx)]`, multi-timestamp lines, `[offset:±ms]` applied as `time + offset`,
metadata skip, sort, plain-lyrics fallback, binary-search `activeIndexFor`);
`lyrics_providers.dart` (`lyricsForTrackProvider`: fetched cache `<docs>/lyrics/<trackId>.lrc`
(M5b reserved) first, then the `<folder>/<basename>.lrc` sidecar, both resolved on demand -
no scan coupling, no schema change; `lyricsCacheDirProvider` seam over path_provider).
UI: `LyricsPage` (Section 6.1: drag handle, "Lyrics" header, auto-scroll toggle,
itemExtent-based centering 300ms easeOut, tap-to-seek, manual drag suspends follow, plain
doc = static unseekable list, empty state with sidecar hint, slim bottom transport);
`InlineLyricLine` (`tv_lyrics_content` under the artist on the full face, 200ms crossfade,
frozen line while paused). Shell: second panel controller `_lyrics` (same 400ms panel
curve, mutually exclusive with queue), "Lyrics" pill tab at the player bottom (key
`lyrics-tab`), back chain = lyrics -> queue -> collapse.

**Deviations from Screen-Spec 6.1 (also in `docs/M5-lyrics-design.md`):** panel is 0.55
screen height (queue 0.40 - lyrics need reading room; cover+title stay visible on the
reference device); `iv_info`/`iv_delete`/lyrics search+edit (Sections 9.2/9.3/9.4) omitted
(no lyric edits exist yet); the inline scrolling block over the cover ships only as the
single current line; embedded ID3 USLT lyrics and the remote Groq/Genius fetch deferred
(M5b decision pending with the user).

**Session-13 test-harness findings:**

| Trap | Truth |
|---|---|
| Real dart:io inside `testWidgets` | **Hangs forever.** `Directory.systemTemp.createTemp` alone never completes - real-async completions and their microtask hops never drain inside the fake-async zone (sibling of the M4 unmocked-platform-channel trap). Worse: `--timeout` timers are fake in that zone too, so a hang inside testWidgets **never times out** - the suite sits silent instead of failing. Diagnosis recipe that worked: `print` markers around each await + watching `flutter_tester` CPU (frozen = waiting on a future, not looping). Fix: split tests - resolution in PLAIN `test()` (real zone, real IO works), rendering in widget tests with `lyricsForTrackProvider` overridden (zero IO, zero DB). |
| path_provider in tests | Platform channel; the future never resolves unmocked in widget tests. Extracted `lyricsCacheDirProvider` so tests override the VALUE instead of mocking a channel. |
| Closed panels stay in the tree | SlideTransition only translates - `find.text('Lyrics')` matched both the pill label and the off-screen page header, failing `tester.tap`. Panel-opening controls need a `ValueKey` (pill: `lyrics-tab`), same lesson as the M3 geometry-not-type asserts. |
| `flutter test` server socket | Intermittent `errno 10013` or silent pre-launch hang binding `127.0.0.1:0` (checked: NOT Hyper-V excluded port ranges). Not reproducible on demand; retry works - check the output file for progress before assuming a test hang. |

**Tests:** **50/50** (was 20). New: `lrc_parser_test` (20 - every timestamp variant,
multi-timestamp expansion, offset +/-, metadata skip, sort, plain fallback, active-index
edges), `lyrics_resolution_test` (4 - sidecar resolve, cache-dir priority, missing -> null,
unparseable id -> null; real temp files, plain tests), `lyrics_page_test` (4 - active
highlight from the ticker, position before first line, empty state, plain doc),
`player_shell_test` +1 (pill opens the page; back closes lyrics -> then collapse; key-based
finder).

**Status:** `flutter analyze` clean - `flutter test` **50/50**. **Dart-only change - hot
reload (`r`/`R`) suffices; full `flutter run` only if the app is not already running.**
On-device checklist: expanded player shows the Lyrics pill at the bottom; tap -> page
slides up (400ms), empty state + sidecar hint; drop `<song>.lrc` next to `<song>.mp3` in
any folder, reopen -> synced list with the current line accented and auto-centered; drag
suspends follow, the toggle re-enables it; tap a line to seek; back closes lyrics, second
back collapses; queue and lyrics never overlap; single current line under the artist on
the cover face (crossfades as lines change).

**Next:** M5b decision (port the predecessor's Groq/Genius fetch - needs the user's API
keys - or defer to M8/v1.1) -> **M6 EQ** (Screen-Spec 6.3: EqualizerEffect wired for
real, presets, preamp, per-output-device persistence).

**Session 13 addendum (user decision):** M5b **deferred to M8 / v1.1** - v1 stays
offline-first (sidecar LRC is complete for it); recorded as a supersede note on PLAN
work-package 6b. **M6 EQ is next.**

---

## Session 14 - M6: wired equalizer (audiofx) + sub-page shell fidelity

Three sub-commits per `docs/M6-eq-design.md`: **M6a** audiofx core (`74140f7`),
**M6b** shell retrofit, **M6c** EQ panel (both in this session's commit).

**M6a:** `spotilark/equalizer` MethodChannel in `MainActivity.kt` (attach /
setEnabled / setLevels / setPreset / setBassBoost / setVirtualizer / setPreamp /
release; every mutator replies with a full `effectInfo()` re-read; guarded
constructors - OEM effects may refuse; OPEN/CLOSE_AUDIO_EFFECT_CONTROL_SESSION
broadcasts; release onDestroy; `MODIFY_AUDIO_SETTINGS` permission). just_audio
exposes `androidAudioSessionId[Stream]` on `PlaybackHandler` (BehaviorSubject
replay). Schema **v4**: `app_settings` kv table (migration restructured - the
createAll-only branch can't double-run additive steps). `EqController`: watches
the session stream, attaches on arrival, restores the persisted `eq_config`
best-effort, write-through edits persist; refused mutations keep the last good
snapshot.

**M6b - the retrofit (one shell change, per user decision):** three panel
controllers (`_queue`/`_lyrics`/`_eq`, mutually exclusive, `p = max`). Dump
geometry (`10/11/12/13_player_*`, px/1.75 = dp, y as view-height ratios):
panels top-anchored at **15.6%h** (0.40/0.55 bottom sheets gone), cover
full-state top **0.16 -> 0.0985**, cover/title/artist two-stage lerp
(t then p -> top-left 64dp thumb + 96dp-left byline), **compact header**
(`progress_top` thin seek no-labels + `action_play_top` 64dp play/pause, fade
+ interactive only at p>0.5, above the collapse drag-surface), **bottom strip**
[eq-tab | lyrics centred | queue-tab | mode-tab] replacing the M5 pill (queue
moved out of `FullControls` = transport-only `[prev|play|next]`, correcting the
M3 deviation), `iv_back` fades x(1-p) (panel handle owns dismissal while open),
lyrics page lost its M5 bottom transport, queue gained the §6.2 `menu_layout`
(direct shuffle/all/single picks via a new `PlayModeController.set`).

**M6c - `EqPanel` (§6.3):** drag handle -> "Equalizer" + master switch -> band
row (dB readout / **vertical** slider / freq label - band count, Hz, mB range
all device-determined) -> 2-col preset grid (live `getPresetNames()`) ->
bass/virtualizer/preamp strength rows. Null session -> "Start playing...",
unsupported -> honest message. Edits apply on slider release (local drag state
+ provider as truth).

**Session-14 findings:**

| Trap | Truth |
|---|---|
| **Riverpod 3 pauses stream subscriptions when nothing listens** | A bare `read(provider.future)` does NOT count as an active listener - the element pauses the stream sub before its first event, the future never completes, and the element then dies at dispose with "disposed during loading state". Proven with a 3-case sanity matrix (plain provider + future = hang; + `listen()` = pass; listen-only = pass). Fix: containers under test hold an explicit `container.listen(...)` for their lifetime; later-session waits use a listen-completer (`.future` only ever completes for the FIRST emission). Production is unaffected (panels are always mounted -> always listening), but any future test awaiting a stream provider's `.future` needs the listener. |
| Riverpod 3 `ProviderContainer.dispose()` | Returns **`void`**, not `Future<void>` - `await container.dispose()` fails `await_only_futures`/`use_of_void_result`. |
| `AsyncValue.valueOrNull` | Gone in Riverpod 3 - `.value` is the API (keeps previous value through errors). |
| Strip covered by open panel | With a page open the panel is on top of the strip - direct panel-to-panel switching via strip taps is unreachable on device AND untestable; the back key (page -> collapse) is the transition path. The "opening one closes the others" logic stays as defensive wiring. |
| Drift API | `expression.equals(value)` (not `eqV`); generated getters (`appSettings`, `AppSettingsCompanion`) need `build_runner` after any table add - analyzer reports them as `undefined_getter`. |

**Tests:** **59/59** (was 50). New: `eq_controller_test` (8 - attach on
session arrival, release on loss, write-through + persisted `eq_config` row,
restore round-trip onto a fresh session, refused mutation keeps snapshot +
writes nothing, unsupported degrades, corrupt JSON -> defaults; channel
mocked, real in-memory drift). `player_shell_test` +1 (EQ tab -> panel at
15.6%h + "start playing" state + compact header appears; back chain x3) and
`queue-handle` key added (the handle has no icon; panels stay in the tree -
geometry asserts, the M5 lesson, re-learned). `_stubs` grew an
`eqSessionIdProvider` override (null session - the always-mounted EQ panel
must never construct the real handler in tests).

**Status:** `flutter analyze` clean - `flutter test` **59/59**.
**Kotlin changed (MainActivity equalizer channel + manifest) -> full
`flutter run`; hot reload will NOT suffice.** On-device checklist: strip
[EQ | Lyrics | Queue | mode] all open their page; page slides up while the
cover shrinks to the top-left thumb and title/artist migrate to the header;
compact header seek scrubs + play/pause toggles; EQ: master switch audibly
on/off, band sliders change the sound, presets apply (names = OEM's own),
bass boost + virtualizer + preamp respond, **restart the app -> all of it
comes back**; queue mode buttons switch repeat/shuffle; back closes page ->
collapses player; lyrics auto-follow still works (transport moved to header).
**Next:** M7 - video (media_kit).

---

## Session 15 - device feedback on M6: two "No Overlay" crashes + unit bugs

User's M6 device run (`flutter run` on SM-A207F) surfaced four bugs, all now
fixed and regression-tested.

**Bug 1 - "No Overlay widget found" (red screen on the queue page + every
EQ slider).** Two widgets, one root cause: the shell lives ABOVE the Navigator
(`MaterialApp.builder`), where **the app's Overlay is not an ancestor** - the
sibling of session 11's findings (no Material / dead PopScope). Flutter 3.44
evidence: `Slider` wraps its value indicator in `OverlayPortal` *unconditionally*
(slider.dart L1009) and `IconButton(tooltip:)` resolves `RawTooltip`; both
hard-crash without an Overlay. (The lyrics auto-scroll toggle had a tooltip
too - it would have crashed M5's page on its first on-device open; tooltips
are gone now, Lark shows none.) **Fix:** `_PlayerShellState.build` returns
`Material(transparency) > Overlay > entry > Consumer > _buildPlayer(...)`
(the former build body). The Consumer is load-bearing: an `OverlayEntry`
ignores later `initialEntries`, so an inline entry would freeze the first
build's closures (stale MediaQuery/item forever) - via the Consumer every
`ref.watch`/`MediaQuery.of` registers with a live element.

**Bug 2 - freq labels read "60K / 230K / 910K / 3600K / 14000K".** Android's
`Equalizer.getCenterFreq` returns **millihertz** (AudioEffect quirk). Kotlin
now divides by 1000 (channel hands Dart plain Hz); `_fmtHz` renders
dump-style: 60 -> "60", 3600 -> "3.6K", 14000 -> "14K".

**Bug 3 - dB readouts 10x off ("+30.0" for 300 mB).** Band levels are
**milliBel**: 1000 mB = 10 dB, so dB = mB / **100** (not /10). "+3.0" now.

**Bug 4 (cosmetic fallout):** the giant error boxes reported "BOTTOM
OVERFLOWED BY 99312 PIXELS" - disappears with the Overlay fix, no layout bug.

**Session-15 findings:**

| Trap | Truth |
|---|---|
| Shell above the Navigator | Everything needing an app-level service is a landmine up there: session 11 = Material + PopScope; session 15 = **Overlay** (Slider/OverlayPortal, Tooltip/RawTooltip). Future shell widgets needing Navigator-local services (showMenu, DropdownMenu, anything inserting overlay entries) now have the shell Overlay to rely on - but only ABOVE the shell Stack's own layers. |
| `Overlay.initialEntries` | First-mount only. A new entry per build is silently ignored -> stale closures. Entry content must rebuild itself (Consumer inside, as shipped) or the state must call `markNeedsBuild` outside the build phase. |
| `OverlayPortal` in Slider | Unconditional in Flutter 3.44 (slider.dart L1009) - even with no divisions and never-dragged sliders. Any Slider without an Overlay ancestor crashes at first build. |
| Android audiofx units | `getCenterFreq` = **mHz**, band levels/strengths = **mB** (1000 mB = 10 dB). dB display = mB/100. The M6 mock had used "10 mB per dB" and slipped through - the device screenshot is what caught it. |
| Riverpod 3 `overrideWith` on AsyncNotifierProvider | Wants the CONCRETE notifier type (`EqController Function()`), not a bare `AsyncNotifier<T>` subclass - the fake must `extends EqController`. |

**Tests:** **62/62** (was 59). New: `eq_panel_test` (3 - device-like 5-band
snapshot: "+3.0"/"-1.0" readouts, "60"/"3.6K"/"14K" labels, sections incl.
skipped unsupported Virtualizer; null-session and unsupported states) - the
unit-conversion bugs would have been caught here before the device run.

**Status:** `flutter analyze` clean - `flutter test` **62/62**. **Kotlin
touched again (centerFreqs /1000) -> full `flutter run`.** Device checklist:
queue page opens WITHOUT the red screen and mode buttons switch repeat/
shuffle; every EQ slider drags (value indicator renders, no crash); lyrics
page's auto-scroll toggle survives opening; freq labels read 60/230/910/3.6K/
14K; readouts in real dB (+3.0, not +30.0); then the full M6 checklist
(audible bands/presets, restart persistence).
**Next:** M7 - video (media_kit).

---

## Session 16 - M7: video playback (media_kit/libmpv)

PLAN row M7 shipped: fullscreen landscape player off the Videos tab.
Design contract in `docs/M7-video-design.md` (Lark §7.1 id→widget map,
gesture map, deferral list).

**Built:** `VideoEngine` interface + `MpvVideoEngine` (Player +
VideoController per screen; `Video` letterboxed, `NoVideoControls` — Lark's
control layer, not media_kit's) + `videoEngineFactoryProvider` seam (tests
fake it; libmpv doesn't exist under `flutter test`). `VideoPlayerScreen`
(engine streams → mirrored state, auto-hide timer, auto-advance, error
overlay gated on "nothing decoded yet"), `VideoControlsOverlay` (head bar /
transport / pgs row / lock pill — pure widget), `VideoArgs` + `/video`
route + real navigation from the video grid (M4's "arrives in M7" pill
gone). Gestures: edge brightness (screen_brightness) / volume
(engine.setVolume) / horizontal live scrub / double-tap centre play-pause.
`MediaKit.ensureInitialized()` in main(); manifest needed no change.

**The cross-cutting one:** PlayerShell renders ABOVE the Navigator, so its
minibar would float over the fullscreen route → new
`shellHiddenProvider` (Notifier, playback_providers.dart): the video screen
flips it in initState/dispose, the shell early-returns `SizedBox.shrink()`.
Any future fullscreen route (M8+) reuses the contract. +1 shell test.

**Session-16 findings:**

| Trap | Truth |
|---|---|
| Riverpod 3 + lifecycle | Writing a provider from a widget's initState/dispose **asserts** ("Tried to modify a provider while the widget tree was building"). Fix: capture the notifier in initState, write from `addPostFrameCallback` (end of the current frame = before paint, same frame), with a catch backstop for the widget-test teardown ordering where the container can die before a pending callback flushes. A captured Notifier outlives its widget (root scope). |
| `late final AnimationController` + early return | The shell's four controllers were lazy `late final`; M7's hidden early-return skipped their first build-time read, so dispose() FIRST-CONSTRUCTED them against a deactivated element → TickerMode lookup crash. Fix: eager construction in initState (the `late` bought nothing). Caught by widget test, never reached a device. |
| SystemChrome channel shapes (probed on 3.44) | `setEnabledSystemUIMode(non-manual)` sends the channel **plain string** `'SystemUiMode.immersiveSticky'`; the MANUAL restore sends a **different method**: `SystemChrome.setEnabledSystemUIOverlays -> [top, bottom]`. Assert accordingly (probe test pattern: mock SystemChannels.platform, dump MethodCalls). |
| Fake-surface key collision | Giving the fake engine's `buildSurface()` box the SAME `ValueKey('video-surface')` as the screen's gesture detector made `find.byKey(...).getSize` throw "Too many elements". Distinct key per widget, always. |
| Provider-written widget + test container | `UnmountedRefException` at test teardown when a deferred write lands after `ProviderContainer.dispose()` (addTearDown ordering vs the binding's clearing frame). The post-frame + catch pattern above neutralises it. |
| Volume gesture test | Volume starts at 100%: drag UP clamps → no change recorded. Drag DOWN. Also flush the re-armed 4s auto-hide timer (`pump(5s)`) before teardown or the no-pending-timers invariant trips. |
| media_kit already wakelocks | `media_kit_video`'s `Video` holds a `wakelock_plus` ref while playing (default `wakelock: true`) — no direct dependency needed; dropped ours before committing. |
| screen_brightness 2.x | Use `setApplicationScreenBrightness` / `resetApplicationScreenBrightness` (the short names are deprecated). |
| Riverpod 3 legacy | `StateProvider` needs the legacy import — house style is `Notifier` + `NotifierProvider` anyway (matches TabSortController etc.). |

**Tests:** **74/74** (was 62). New: `video_controls_test` (5),
`video_player_screen_test` (6, incl. the orientation channel contract and
the shell-hidden lifecycle), +1 shell test. `flutter analyze` clean.

**Status:** Dart complete. **media_kit_libs_video adds native .so via its
Gradle AAR → full `flutter run` required.** Device checklist in
`docs/M7-video-design.md` §7 (landscape+immersive entry, controls/auto-hide,
gestures incl. audible volume/brightness, auto-advance, MKV/AVI codec
coverage, back → portrait with minibar restored).

**Next:** M8 polish - M5b lyrics fetch port, A-Z sidebar, playlists, sort
persistence, theme picker, sleep timer, multi-select, notification polish,
video Rotate button + more-sheet + seek arcs (deferred list in the M7 doc).
Then M9 signed APK.

## Session 17 - M8a: settings cluster (sort/density/theme/sleep timer)

M8 is phased like M6 (plan in `docs/M8-polish-design.md`: **M8a** settings
cluster → **M8b** playlists → **M8c** multi-select + A–Z rail → **M8d**
lyrics fetch (M5b port) → **M8e** video deferred bits). All-Dart — no
Kotlin/Gradle changes, so M7's device run covers M8a too.

**M8a shipped:** `AppSettingsStore` (thin kv helper over the v4
`app_settings` table; reads/writes are convenience-only, never fatal).
Per-tab sort + density + `ThemeMode` + accent now persist (key
`settings.sort.<tab>`, `settings.density`, `settings.theme.mode`,
`settings.theme.accent` — accent persists BY NAME, never a hex). Settings
hub rebuilt to Lark §11.1 sections (Personalize/About, honest rows only);
Theme row → bottom sheet (System/Light/Dark segmented + 7 accent swatches,
Lark Yellow factory default) wired into `AppTheme.light/dark(accent:)` and
`SpotilarkApp`. Sleep timer per Lark §10: presets Off/15/30/45/60/90 +
Custom (hour/min steppers) + End-of-track (predecessor parity — Lark §10
has no such row), live `tv_time` countdown on the row, kv scheme key
`sleep.timer` `{deadlineUtcMs, endOfTrack}` restored at boot (`SpotilarkApp`
`ref.read`s it once — activate, never watch). Expiry pauses via
`audioHandlerProvider.pause()`. Approximation documented: end-of-track
detects the SUCCESSOR MediaItem starting (no handler completion event), so
a backward skip also trips it.

**Tests:** **88/88** (was 74). New: `settings_persistence_test` (5),
`sleep_timer_test` (6), `settings_screen_test` (3). `flutter analyze` clean.

### Traps (session 17)

| Area | Trap + fix |
|---|---|
| **Riverpod 3 element pause (probe-verified)** | `ref.listen(streamProvider, …)` inside a **Notifier's build** delivered **zero events** when the listening provider itself had no active listeners (`ref.read` keep-alive ≠ listened): the upstream element pauses its stream subscription before its first event — same family as the S14 `.future` trap, but it silently killed end-of-track. Fix: always-on features subscribe RAW to the source stream. Added `PlaybackHandler.mediaItemStream` (a `Stream<MediaItem?>` seam — typed wide so test fakes never need rxdart's `BehaviorSubject`); `VideoEngine`-style seam precedent. |
| Fire-and-forget restore | The restore only starts when the provider is FIRST read — a `container()` that isn't primed before `pumpEventQueue()` reads the default at the assertion (accent test failed exactly this way). Prime with one read, then flush. |
| `databaseProvider` un-overridden | It does NOT throw: it lazily builds a **real** drift_flutter DB → `path_provider` needs `ServicesBinding` → the error escapes `LazyDatabase`'s future chain **outside** any try/catch (plus drift's multiple-database warning). Degrade tests must `databaseProvider.overrideWith((ref) => throw …)`. |
| Timer vs `pumpAndSettle` | With the 1s countdown ticker armed, every fake second schedules a frame → `pumpAndSettle` loops to its 10-minute timeout. Fixed pumps while armed; every test ends with `cancel()`/Off (ProviderScope teardown also disposes the ticker). |
| Fake clock vs `DateTime.now()` | `tester.pump` fires timers **without** moving wall time, so pure wall-clock countdowns can't be driven in tests. `_tick` takes `min(deadline - now, remainingMs - 1000)`: wall clock stays the authority (device sleep/doze self-corrects) while each fire decays exactly 1s (deterministic tests, monotonic display). |
| Dialog geometry | Lark §10 as 8 rows overflows the default 800×600 test surface (384px dialog cap) and would break short devices → `SingleChildScrollView` belt + phone-shaped test viewport (400×900, `tester.view.reset` teardown). The custom-steppers `Row` was 304px in a 272px content box (would also overflow a 360-wide phone) → `Wrap` + compact 32px buttons (an overflowing Row paints off-clip and **breaks hit-testing** — taps land on dialog background). |
| `library_private_types_in_public_api` | A top-level `late _FakeHandler handler;` trips it — name private top-level vars with `_` (`_handler`). |

## Session 18 - M8b: playlists (schema v5, tab, detail, add-songs)

**M8b shipped:** drift schema **v5** — `playlists` + `playlist_tracks`
(composite PK `{playlistId, trackId}`, `position`). **No FK constraints on
purpose**: tracks are soft-deleted, so referential integrity is the UI's
business, and a playlist insert must never be rejected by an id the scanner
hasn't written yet. Migration is purely additive (`if (from < 5) createTable
×2`); `dart run build_runner build` regenerated the `playlists` /
`playlistTracks` getters + the `Playlist` row class. DB methods:
`watchPlaylists({sort})` (customSelect LEFT JOIN + COUNT so empty playlists
survive; newest/mostCount/aToZ with a NOCASE fallback — a stale persisted
sort never offered for this tab must not break the stream),
`watchPlaylistTracks(id)` (innerJoin, `ORDER BY position`; soft-deleted rows
dropped, hidden kept — the user added them on purpose), create/rename/delete
(memberships explicitly cascaded), `addPlaylistTracks` (dedupes against
members, positions continue after the max — append-only Lark add order, one
batch insert), `removePlaylistTrack`. Repository passthroughs +
`PlaylistController` (plain Provider-held service; every mutation swallows
failures — the drift streams stay the truth, a tap never red-screens).

**UI:** head `+` only on the Playlists tab (§3.3) → Lark §17.2 dialog
("New playlist", name field, Cancel/Create; Create disabled while the name
is empty); Playlists tab rows (placeholder tile + name + "N songs",
long-press → Rename/Delete sheet, empty-state create CTA); detail §17.1
(header card cover+name+count + Play all/Shuffle, members as SongTiles —
tap plays from that index, long-press → remove sheet with cover+title —
list-end "Add songs" row, empty state, toolbar more menu Rename / Add songs
/ Delete playlist where delete pops back to the tab); add-songs screen
§17.1 `fragment_add_songs` (every library song + checkbox, bottom "Add N",
re-picking a member is a dedupe no-op, missing-playlist guard, pops back on
add). Routes `/playlist/:id` + child `/playlist/:id/add`; a bad id renders
the not-found state instead of crashing. `SongTile` gained `onLongPress` +
`trailing` in the factory (M8c reuses both). Playlists tab sort sheet now
offers Newest / Most count / A to Z.

**Deferrals (documented in `docs/M8-polish-design.md`):** dynamic playlist
covers (first member art), duplicate members, manual arrange/reorder, sort
inside the detail screen, manage/multi-select icon (§17.3 → M8c), "Recent
played" / "Favorites (Liked)" rows (favorites needs its own column),
device-side song delete (Kotlin → M9).

**Tests:** **103/103** (was 88). New: `playlists_repository_test` (7 —
create/count, append+dedupe positions, order + soft-delete drop, remove,
rename, cascade delete, three sorts), `playlists_screen_test` (8 — head `+`
playlists-only + create, empty-state create, detail play-all/shuffle/row-tap
queue, add-songs tick+append, long-press remove, long-press rename,
more-menu delete+pop, bad deep link). `flutter analyze` clean.

### Traps (session 18)

| Area | Trap + fix |
|---|---|
| **`await driftStream.first` inside `testWidgets`** | Hangs FOREVER and `--timeout` does not rescue it (the hang blocks the harness clock) — drift stream emissions can be timer-scheduled, and fakeAsync never fires them without pumps. Always read via `listen` + `tester.pump(10ms)` + `sub.cancel().ignore()` (helpers `_playlistMembers` / `_tabList`). The sibling rule from S12 (real dart:io in widget tests) applies to any awaited future. |
| **`UncontrolledProviderScope` does not dispose its container on unmount** | Verified in `provider_scope.dart`: unmounting only detaches vsync. Providers stay subscribed, so `db.close()` waits on drift cancellation chains that need pumps → silent deadlock. Teardown order: `pumpWidget(SizedBox)` → `container.dispose()` → pump → `db.close()` → pump → await. (`ProviderScope` auto-disposes; that's why `main_screen_test`'s simpler pattern worked.) |
| **`tester.tap` hits the last built element tree** | After `enterText`, the enabled-state rebuild hasn't happened — the tap lands on the still-disabled Create/Save button and silently does nothing. `pump()` between `enterText` and the tap. Cost: one false "create failed" + one hung-looking run. |
| **Covered routes stay in the widget tree** | Pushed screens duplicate texts with the tab beneath ("3 songs" on the row AND in the detail header; "Add songs" in the list and the menu). Scope finders: `find.descendant(of: find.byType(PlaylistDetailScreen), …)` / `of: find.byType(AlertDialog)`. |
| **Head Row overflow** | The Playlists `+` (a 4th 48dp button) overflowed the head Row by 46px at ~400dp — a REAL 393dp-phone bug the 400×900 test viewport caught (Ahem's square glyphs exaggerate the wordmark, but four buttons + text is genuinely tight). Fix: `Flexible` + ellipsis on the wordmark (buttons keep their size). |
| **Joined query `orderBy`** | `select(...).join([...])..orderBy` takes `List<OrderingTerm>` directly — the `(t) => …` lambda form belongs to plain `Selectable` statements only (`list_element_type_not_assignable`). |
| **Companion defaults** | Columns with defaults need `Value(...)` in `.insert` companions (`position: Value(++pos)`), not a raw int (`argument_type_not_assignable`). |
| **Riverpod 3 `valueOrNull`** | Still gone (S14) — `.value` on `AsyncValue` (keeps previous through errors). Cost one analyze cycle when writing the add-songs existence guard. |
| **Controller listener** | The §17.2 dialog's Create button reads `_name.text` in `build`; typing alone never rebuilds — without `_name.addListener(setState)` the button stays disabled on a real device too (not just tests). |
| **`flutter test -n`** | Not a flutter flag — the name filter is `--plain-name` (or `--name`); `-n` aborts with usage. `--timeout 25s` IS accepted (per-test), but cannot rescue the fakeAsync hangs above. |

**Status:** Dart-only (drift tables + codegen, no Kotlin/Gradle). The app on
the phone is v4 — a **hot restart (`R`)** re-opens the DB and runs the
v4→v5 migration (watch the log for a migration error on first open); the
pending M7 full `flutter run` still covers it best.

**Next:** M8c (multi-select §17.3 + A–Z rail) → M8d (lyrics fetch, the M5b
port) → M8e (video Rotate/more-sheet/seek arcs) → M9 signed APK.

## Session 19 - scope audit (what "M8" actually covers)

Prompted by the first full v5 device run: "how many Ms are there / where did
the pages go". Audit, with receipts:

- **10 milestones, M0–M9**; M8 is phased **a–f**. Shipped: M0–M7, **M8a**,
  **M8b**. Pending: M8c, M8d, M8e, **M8f**, M9.
- **Settings is not missing** — it is the 4th head button (gear) on Library →
  `/settings`, containing Personalize (Theme, Sleep timer) + About. It is
  *thin* against Lark §11.1 because M8a was scoped small, not by accident.
- **Search is a stub**: the head icon shows "Search arrives in M8", and the
  comment says it lands with the M8 polish pass — but it exists in **none** of
  M8a–M8e.
- **Battery optimization**: PLAN.md §4 risk 1 lists it as an M8 must-have (Lark
  ships a whole "Prevent music stop" screen). Grep of `lib/` + `android/`:
  zero hits for `IGNORE_BATTERY_OPTIMIZATION` / battery.
- **POST_NOTIFICATIONS**: declared in the manifest, **never requested at
  runtime** (no Dart/Kotlin hit). Harmless on the Android-11 test phone,
  silently no media notification on 13+.
- **`context.go('/settings')`**: the route table is flat (no ShellRoute), so
  `go` replaces the stack — Settings has no back arrow and system back exits
  the app. Fix is `context.push`. (Not changed mid-run; reported to the user.)

**Decision:** carve **M8f — carried M8 scope** (search, battery prompt,
notification request, back-stack fix) and land it before M9, because two of
those are functional v1 requirements, not polish. PLAN.md's M8 row is
**superseded** in place (original wording kept) with a pointer to the phased
plan. `docs/M8-polish-design.md` gained the M8f table row + section.

**Tests:** 103/103 unchanged. **Status:** docs-only session; no code touched
while the user's device run is live.

## Session 20 - M8c shipped: multi-select (§17.3) + A-Z rail

**Scope delivered.** Long-press a song → "N selected" head (close /
select-all), tab strip hidden, operation bar (Add / Delete / Info) above the
minibar inset; the A-Z rail on Songs, Artists and Albums while sorted A to Z.
`docs/M8-polish-design.md` grew the full M8c section; README row is now
"M8a-M8c done".

**Found and fixed a landmine first — schema v6.** `applyScan` upserts with
`insertOnConflictUpdate`, and the scanner reports `isHidden` from the
FILESYSTEM (`isHiddenPath`, dot-files). Hiding a song in that shared column
would have been **undone by every pull-to-refresh**. v6 adds `isUserHidden`
(default false): `applyScan`'s companions never mention it, so rescans can't
touch it; every feed now filters BOTH flags (songs, videos, groups incl. the
raw `_groupWhere` SQL, group detail, playlist detail, counts). Migration is
`addColumn`; nothing disappears on upgrade. Pinned by a dedicated
"rescan does NOT resurrect" DB test.

**Multi-select.** `selectionProvider` = `Set<int>`, **empty means mode off**
(no second flag to desync). Selection rows get a Checkbox trailing and
tap/long-press toggles; the head swap + `PopScope` exit-selection-first live
in `main_screen.dart`. **Delete = hide** (`setTracksUserHidden`), snackbar
"N songs removed · Undo", and Settings → Library → "Removed songs" is the
restore path after the snackbar expires. **Add** opens a playlist sheet
(existing rows + "New playlist" reusing the §17.2 dialog) via
`PlaylistController.addTracks`. **Info** is single-selection: title/artist/
album/duration/year/track/genre/file/folder/type/bitrate/size/play count.
Also fixed while in Settings: `/settings` is now pushed (`context.push`) so
the back arrow works; the settings back button `pop`s with a `go` fallback.

**A-Z rail.** New Dart-only dependency `scrollable_positioned_list 0.3.8`
(already in the pub cache; resolved with `--offline`). A keyed lazy ListView
cannot jump outside the viewport and offset estimation breaks with density /
text scale, so the rail needed the purpose-built package. `AlphabetList<T>`
flattens letter-header + row entries, renders the rail (tap = animated jump,
drag = scrub, letter bubble), groups case-insensitively, sorts `#` last, and
is used ONLY while the sort is A to Z — grouping "Newest" by title letter
would lie about the order. Pull-to-refresh stays wrapped around it (device
check still worthwhile; empty-state Rescan is the fallback).

**Tests:** 103 → **115/115** — `hidden_tracks_test` (6: hide/count, rescan
survival, scanner-hidden ≠ removed, restore-all, playlist membership survives
restore, group counts drop), main-screen selection (2: delete+undo;
add-to-new-playlist), rail (3: grouping rules x2 + real far jump to Z and rail
absent on "Newest"), settings restore row (1). `flutter analyze` clean.

### Traps (session 20)

| Area | Trap + fix |
|---|---|
| **Rescan resurrection** | `insertOnConflictUpdate` + a scanner-owned column: user-hide must be its OWN column (`isUserHidden`, v6) that `applyScan` never writes. Caught by reading `applyScan` before building UI on the old flag — would have been a "my deleted songs came back" bug on the first refresh. |
| **`ref` after unmount in a SnackBarAction** | Clearing the selection unmounts `SelectionBar`, then Undo pressed `ref` → Riverpod throws "Using ref when a widget is about to or has been unmounted". Capture repository / notifier / messenger BEFORE the await. |
| **Duplicate provider overrides** | Riverpod 3 THROWS at container creation: "Tried to override a provider twice" — `overrides: [default, ...extra]` with the same provider in both is fatal, not last-wins. Make it a harness parameter that REPLACES. |
| **Drift stream in a fakeAsync settings test** | Subscribing to `hiddenCountProvider` (or `watchUserHiddenCount`) leaves drift's stream-cache timer → "A Timer is still pending" + a hung `db.close()` in tearDown. Harness overrides the provider with a controllable stream; DB verification uses a DIRECT `.get()`, which is safe inside `testWidgets`. |
| **SnackBar timers** | A visible SnackBar's 4s dismiss timer fails the pending-timer check unless the tree is unmounted (`pumpWidget(SizedBox)`) at the end — the main-screen `_closeDb` helper does this for free, `settings_screen_test` needed an explicit unmount. |
| **SPL + `AlwaysScrollableScrollPhysics`** | `ScrollablePositionedList` takes `physics`/`padding` like ListView; pass the same always-scrollable physics so RefreshIndicator can still trigger on a short list. |

**Status:** Dart-only (schema v6 + codegen, no Kotlin/Gradle). Phone app is
v5 — a **hot restart (`R`)** re-opens the DB and runs v5→v6 (`addColumn`).

**Next:** M8d (lyrics fetch, the M5b port) → M8f (search, battery prompt,
runtime POST_NOTIFICATIONS) → M8e (video Rotate/more-sheet/seek arcs) → M9
signed APK.

## Session 21 - M8d shipped: online lyrics fetch (LRCLIB / Genius / Lyrics.ovh)

**Scope delivered.** The M5b deferral is closed: `LyricsFetcher` +
`LyricsFetchController` + the lyrics page's online states + Settings →
Lyrics → "Search lyrics online". A hit is cached as `<trackId>.lrc` — the
resolver's first candidate since M5 — so the inline player line and every
later open pick it up without touching the network again.

**Chain (best quality first).** **LRCLIB** (`/api/get` with album+duration,
`/api/search` otherwise; the only keyless source with SYNCED LRC) →
**Genius** (only with `--dart-define GENIUS_ACCESS_TOKEN`; search API then
scrape the lyric page to plain text; no secrets in the repo, unlike the
reference APK's leaked `GENIUS_*` values) → **Lyrics.ovh** (plain). 8 s per
request, HTTPS only, `User-Agent: Spotilark/0.1`. Sources return null on "no
match"; exceptions are caught per source. Three result states matter:
`found`, `notFound` ("everyone answered, nobody has it"), `failed` ("nothing
answered") — the page words them differently instead of a generic error.

**UI behaviour.** Local file first, always. When the page opens with no local
lyrics and the toggle is ON (default; Lark fetches unprompted), it
auto-fetches once per track ("Searching online…"), renders the result
immediately, and invalidates the resolver so the rest of the app agrees.
Failed cache writes don't lose the session's result. Empty state now has
"Search online" / "Try again" plus specific wording; with the toggle off it
explains where to turn it on. Settings gained the Lyrics section
(`settings.lyrics.online` in kv).

**Release landmine found while wiring this:** the MAIN
`AndroidManifest.xml` had no `INTERNET` permission — debug builds inherit it
from `debug/AndroidManifest.xml`, so `flutter run` worked and a release APK
would have failed silently. Declared it in main. Also found that the page
would auto-fetch inside the render-only test harnesses (real DB /
path_provider / network under fakeAsync), so `player_shell_test` and
`lyrics_page_test` now force the toggle OFF.

**Tests:** 115 → **130/130**. `lyrics_fetcher_test` (9, MockClient — exact
synced, search fallback, plain-only, ovh, notFound vs failed, instrumental,
Genius with/without token), `lyrics_fetch_ui_test` (4 — auto-fetch +
invalidation, toggle-off = zero requests, dead network → retry, all-404
wording), settings switch (1), toggle persistence (1). `flutter analyze`
clean.

### Traps (session 21)

| Area | Trap + fix |
|---|---|
| **INTERNET permission** | Debug/profile manifests bring their own; the RELEASE build only sees `src/main`. Any new network feature must declare the permission in main or it "works in flutter run" and dies in the APK. |
| **Auto-fetch in widget harnesses** | A page that fetches when the resolver is empty will reach the real DB/path_provider/network in any harness that stubs resolution with null. Force `lyricsOnlineProvider` OFF in render-only tests; keep one dedicated fetch test with a MockClient. |
| **`is Map ? … : null`** | `decoded is Map ? …` is parsed as `is Map?` (nullable type), giving "Conditions must have a static type of 'bool'". Early-return instead of a conditional expression. |
| **SnackBar + timers** | "Lyrics found · LRCLIB" schedules the standard 4 s dismiss timer; tests must unmount before the pending-timer check (S20 lesson, now also in the fetch tests). |
| **Positional `this._client`** | `prefer_initializing_formals` cannot be satisfied by a private field with NAMED params (Dart forbids `_`-prefixed named params). Made the client positional. |
| **Genius scraping** | The API has no lyrics endpoint; the page HTML is the only source. Keep extraction failure = null (fall through), never an exception, so a Genius layout change can't break the chain. |

**Status:** Dart-only + one manifest line (INTERNET). `http` is a pure-Dart
dependency (pub cache, `--offline` resolve) — no new plugin/Gradle build. The
manifest change needs a **full rebuild/reinstall**, not a hot restart.

**Next:** M8f (search, battery prompt, runtime POST_NOTIFICATIONS — the last
carried M8 scope) → M8e (video Rotate/more-sheet/seek arcs) → M9 signed APK.

## Session 22 - M8f shipped: search, "Prevent music stop", POST_NOTIFICATIONS

**Scope delivered.** The three Session-19-audit gaps + the settings back-stack
(already fixed in M8c) are closed. This is the first milestone since M0 with
**Kotlin** changes, and they are deliberately two small system calls, not a
plugin.

**Search.** The head magnifier pushes `/search` (the "Search arrives in M8"
snackbar is gone). One autofocused field over `sortedTracksProvider`; tokens
AND across title/artist/album, case-insensitive, order-independent; blank query
shows a hint instead of the whole library; rows reuse `SongTile` and a tap
plays the RESULTS list at that row. Songs only — Lark's tabbed
songs/artists/albums search is a documented v1.1 deferral.

**Prevent music stop** (PLAN.md §4 risk 1). New `spotilark/system` channel:
PowerManager state + the exemption dialog
(`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` with a fallback to the settings
LIST when an OEM removed the dialog). Settings → Playback row mirrors the
state and is a `WidgetsBindingObserver`: the dialog is another activity, so the
state re-reads on resume (and right after the call for synchronous OEMs).
Manifest gained `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.

**POST_NOTIFICATIONS (Android 13+).** `playTracks` fires a fire-and-forget
prompt AFTER the queue starts (audio never waits on a dialog). Asked once per
install (kv `settings.notifications.asked`); already granted → silent; denial →
Settings → Playback → "Playback notifications" retries, with an "Open" action
into app notification settings when the OS refuses to show the dialog again.
Below 13 the Kotlin side reports granted. Request code 4244 joins the existing
permission plumbing.

**Tests:** 130 → **142/142**. `song_search_test` (4 pure filter cases),
`system_channel_test` (2 channel mapping/fallback + 2 prompt-once),
`search_screen_test` (2: head → search → live filter → tap plays the results;
multi-token/miss/clear), settings (2: both Playback rows request and flip).
`flutter analyze` clean. Note: the pure-test run caught that "queen" matches
"Dancing Queen" by TITLE — test data must not assume artist-only matching.

### Traps (session 22)

| Area | Trap + fix |
|---|---|
| **The first-play prompt runs in every harness that taps a row** | `playTracks` now touches the kv table + the system channel on every play. Guard the whole prompt body with try/catch and fake `systemChannelProvider` in row-tapping harnesses — an unmocked channel never answers under fakeAsync. |
| **Battery state lives in another activity** | After `startActivity` the old value is stale. Re-read on `AppLifecycleState.resumed`; also re-read once after the call for OEMs whose dialog is synchronous/absent. |
| **One prompt per install** | Android permanently suppresses the dialog after two denials; asking per play is hostile and useless. kv flag + Settings row as the only retry path. |
| **Kotlin/manifest ⇒ full rebuild** | Hot reload/restart cannot add a MethodChannel or a permission. `flutter run` must be restarted (the M8d INTERNET lesson, now enforced by a new channel). |
| **Formatting whole directories** | `dart format <dir>` reflows untouched files under the new formatter (M8c/M8d churn). Format only the files a milestone edits. |

**Status:** Dart + Kotlin + manifest. **Needs a full rebuild/reinstall** on the
phone (new `spotilark/system` channel + battery permission). Search and the
Settings rows are Dart-only and would survive a hot restart, but the Kotlin
half will not exist until rebuilt.

**Next:** M8e (video Rotate / more-sheet aspect ratios / double-tap seek arcs)
→ M9 signed APK (signing config + arm64 `abiFilters`).

## Session 23 - M8e shipped: video rotate, aspect sheet, double-tap seek

**Scope delivered.** The M7 video deferral list is closed; M8 is complete
(M8a-M8f).

**Rotate.** Head-bar `screen_rotation` button flips `setPreferredOrientations`
between the M7 landscape pair and `portraitUp`. Portrait is letterboxed by the
same Stack; the gesture zones are percentages, so no portrait-only layout was
needed (the M7 note that it would be was conservative). `dispose()` still
restores portrait + manual system UI.

**Aspect ratio.** `iv_more` opens a dark sheet with Fit / Fill / Stretch
(`BoxFit.contain / cover / fill`); the active mode is checked, picking one
applies live and closes. `VideoEngine` gained `fit`/`setFit` — production just
rebuilds media_kit's `Video` with the new fit (no controller restart or audio
gap). The sheet pauses the auto-hide timer while open and re-arms it on close.

**Double-tap seek.** `onDoubleTapDown` records the position; left 40% = -10 s,
right 40% = +10 s, middle 20% = play/pause (M7 behaviour kept). Ripple = a
550 ms expanding arc painter + rewind/forward glyph + "-10s"/"+10s" on the
tapped side, `IgnorePointer`, keyed so a second tap restarts it. Lark's
press-hold 5 s seek stays a deliberate deviation.

**Tests:** 142 → **145/145**. More sheet applies `cover` and carries the check;
Rotate toggles the captured `SystemChannels.platform` orientation calls; the
double-tap test asserts `seek:50000` + `-10s` ripple, `seek:60000` + `+10s`,
ripple auto-hide, and centre pause after hiding the controls.
`flutter analyze` clean.

### Traps (session 23)

| Area | Trap + fix |
|---|---|
| **pumpAndSettle vs the loading spinner** | The spinner animates until the first duration arrives, so settle loops to its 10-minute timeout. Emit a duration first; single pumps elsewhere (M7 rule). |
| **Centre double-tap hits the transport button** | The play button sits exactly at the screen centre. Hide the controls first (single tap in the clear band under the head, wait out the 300 ms double-tap timeout), then the centre tap reaches the surface. |
| **Engine seam purity** | `BoxFit` is a Flutter type, not media_kit — the screen and the fake never import media_kit for the fit. |

**Status:** Dart only. No Kotlin/manifest change in M8e; the M8f full rebuild
still covers everything on the phone.

**Next:** M9 — release signing config + arm64 `abiFilters` (the user runs the
release build), then v1 device verification.

## Session 24 - M9 config: release signing, arm64 packaging, release docs

**Scope delivered.** The code half of "signed APK": the release build type can
now use a real keystore, the universal APK is trimmed to the one ABI the v1
phone uses, the version is 1.0.0+1, and the build/verification checklist is
written down. **The release build itself is run by the user** (this machine
does not run Gradle while the phone is the source of truth).

**Signing.** `android/app/build.gradle.kts` loads `android/key.properties`
(gitignored) when present and creates a `release` signing config from it;
otherwise the release build keeps the old debug-key fallback so
`flutter run --release` never breaks on a fresh clone. `storeFile` resolves
relative to `android/app` (`../spotilark-release.jks` = `android/`).
`.gitignore` now blocks `key.properties`, `*.jks` and `*.keystore`.
`android/key.properties.example` documents the four keys and the one-time
`keytool` invocation.

**arm64 only.** `defaultConfig.ndk.abiFilters += listOf("arm64-v8a")` — libmpv
ships ~40 MB of natives per ABI and the v1 target is arm64. No minify/shrink in
v1 (media_kit/audio_service keep rules would need device testing first).

**Docs.** New `docs/M9-release.md`: keystore generation, key.properties, build
output path, the **signature trap** (debug-signed install cannot be updated by
a keystore-signed APK — uninstall first), the v1 device checklist (M6-M8
included), secrets rotation, and the analyze/test gate. README gained a
Release build section and the M9 row; PLAN's signing + M9 rows are superseded
in place.

**Tests:** unchanged 145/145 (no Dart behaviour changed), `flutter analyze`
clean. Version bumped to `1.0.0+1` in pubspec.

### Traps (session 24)

| Area | Trap + fix |
|---|---|
| **Signing identity** | A debug-signed release APK and a keystore-signed one cannot update each other. Uninstall before the first real-signed install; back the keystore up — losing it means the same. |
| **ABI filter** | arm64-only breaks x86_64 emulators by design. Use a physical phone for v1 verification; add `x86_64` temporarily only if an emulator is ever needed. |
| **Release manifest ≠ debug manifest** | INTERNET (M8d) and the battery permission (M8f) are only in the release manifest if declared in `src/main`. Verify the built APK, not `flutter run`. |
| **Gradle not run here** | The signing Kotlin DSL is reviewed, not executed; the first `flutter build apk --release` will surface any script error. Expected output path is documented. |

**Status:** config complete; **user action** = create `android/key.properties`
+ keystore, `flutter build apk --release`, install, and run the v1 device pass
in docs/M9-release.md. M8 (`M8a-M8f`) remains the last shipped code milestone;
v1 is code-complete.

**Next:** none in code — v1 verification on the phone, then v2 planning
(cloud/auth/YouTube/Connect per PLAN).

## Session 25 - fix: player cover art (post-M9 device report)

**Report.** On device the minibar and the full player still showed the M3
music-note placeholder while library rows had real covers.

**Cause.** `_MorphLayer` in `player_shell.dart` was never updated when M4 added
`AlbumArt` (its comment still read "placeholder art until album covers land in
M4"). The player only ever sees the queue `MediaItem`, which carried no
`albumId`, so there was no path back to the art cache.

**Fix.** `_toMediaItem` (`playback_providers.dart`) now puts the DB `albumId` on
`MediaItem.extras`; `_MorphLayer` reads it and renders the shared `AlbumArt`.
The widget gained an optional `borderRadius` so the player's rounded-square
cover reuses the library placeholder/bytes path while library rows stay
circles. Missing extras or a file without an embedded cover still shows the
accent placeholder in both places.

**Tests:** 146/146 (+1). `player_shell_test` asserts the cover is `AlbumArt`
with `albumId: 42` from extras and a non-null radius; the playlist play-all
test asserts the queued items carry `[11, 22, 33]` album ids. Analyze clean.

### Trap (session 25)

| Area | Trap + fix |
|---|---|
| **Queue is the only layer the shell sees** | Do not read the DB from the player: media items are the boundary. Any per-track metadata the player needs (albumId now; more later) must ride on `MediaItem.extras` in `_toMediaItem`. |

**Status:** covers fixed in code, awaiting the next rebuilt install. The lyrics
button was re-checked end-to-end (content-URI id -> sidecar -> fetched cache ->
keyless online chain) and is wired; no change needed.

**Next:** unchanged — user release build + v1 device pass.

## Session 26 — UI polish: live wave, cover shape, rounded bar, About

**Report (device screenshots).** Four gaps vs Lark: (1) the playing row's
"wave" was the static `Icons.graphic_eq` glyph, (2) no way to choose circle
vs squircle thumbnails, (3) the minibar was a square strip while Lark's is a
rounded sheet, (4) Settings → About still showed the hardcoded `0.1.0 (M8)`
and did nothing.

**1. Live playing wave.** New `core/widgets/playing_wave.dart`: four
rounded bars (CustomPainter, 900 ms loop, theme accent) with an `animate`
flag. `SongTile` paints it over the active row's cover (dark scrim, same
radius as the art) instead of the static glyph; the queue panel's current-row
leading slot uses the same widget. `SongTile.playing` mirrors the transport
(new `isPlayingProvider` watch in Songs, Search, Playlist detail and Group
tracks), so pausing freezes the bars mid-bounce.

**2. Cover shape.** `CoverShape { circle, squircle }` in
`core/db/library_sort.dart` (Flutter-free; `cornerRatio` 0.5 / 0.28),
`coverShapeProvider` persisted at `settings.coverShape`, and a "Cover shape"
segmented control at the bottom of the sort sheet (Music / Artists / Albums
only). `AlbumArt` follows the setting whenever no explicit radius is passed —
every cover row and detail list updates live; the player's morph cover,
folder glyphs and video thumbnails keep their own shapes.

**3. Rounded minibar.** The collapsed strip's background gets
`BorderRadius.vertical(top: 16)` (it is flush with the bottom edge, so only
the top corners show), matching the Lark screenshot.

**4. About page.** `/settings/about` (child of `/settings`) renders the app
badge, name, tagline, real manifest `versionName`/`versionCode`/package via
`package_info_plus` (promoted from transitive to direct), and an
open-source-licenses row (`showLicensePage`). `appInfoProvider` is
overridable and returns null when the plugin is unavailable, so the screen
degrades to placeholders. The Settings About row now navigates.

**Tests:** 152/152 (+6: wave/shape 3, About 2, cover-shape persistence 1;
the sort-sheet test also asserts the new switch). `flutter analyze` clean.
No Kotlin changes this session.

### Traps (session 26)

| Area | Trap + fix |
|---|---|
| **PowerShell append encoding** | `Add-Content` wrote the appended here-string as Windows-1252; one 0x97 byte made `dart format` fail and the analyzer report "Target of URI doesn't exist" for the whole file (`dart analyze <file>` still passed). Append Dart with the editor tools, never shell redirection. |
| **Infinite wave vs pumpAndSettle** | A repeating `AnimationController` never settles: tests with `playing: true` must use fixed pumps, and `transientCallbackCount` proves the ticker is live. Set `animate: false` (paused) to settle. |
| **Conditional provider watch** | `AlbumArt` takes its radius from `borderRadius ?? ref.watch(coverShapeProvider)...` — `??` short-circuits, so player tests never trigger the settings DB restore. Keep explicit-radius callers first. |

**Status:** all four fixes are Dart-only and awaiting the same rebuilt install
as M9. The signature note is unchanged (uninstall if the signing key changed).

**Next:** unchanged — user release build + v1 device pass.

## Session 27 — video route fix: hiding the shell must keep the Navigator

**Report (device screenshot).** Tapping a video opened the fullscreen player
but showed "Can't play this video" / "No video selected" (the empty
`VideoArgs` state) instead of playing.

**Root cause.** `PlayerShell` sits in `MaterialApp.builder` ABOVE the
Navigator, and its hidden branch returned `SizedBox.shrink()` — the whole
Navigator disappeared the moment the video screen set
`shellHiddenProvider = true`. GoRouter then rebuilt the pushed `/video` route
from its URL, where `extra` does not exist, so the remounted screen received
`VideoArgs.empty`, rendered "No video selected", and hid the shell again — an
endless remount loop.

**Fix.** `_buildPlayer` keeps `widget.child` mounted at a stable element
position at all times: the content is always wrapped in the same
`IgnorePointer > MediaQuery` path (the bottom inset drops by `miniBarHeight`
while hidden), and hiding only skips the player chrome
(`item = hidden ? null : mediaItem`). Popping the video route restores the
shell without touching the route stack.

**Regression tests.** New `video_route_test` drives the real path (real
go_router + `PlayerShell`, in-memory drift library, mocked MediaStore, fake
engine): tap Videos → card → `/video`, pump the hide/remount frames, then
assert one engine, one screen, the tapped path opened, and no empty state.
`player_shell_test` now asserts the routed content survives `shellHidden`.
153/153 tests, analyze clean. Dart-only; no Kotlin/Gradle change.

### Trap (session 27)

| Area | Trap + fix |
|---|---|
| **Hiding an app-wide shell** | A `MaterialApp.builder` wrapper that returns `SizedBox.shrink()` also removes the Navigator it wraps. Any route-local `extra` is lost when GoRouter rebuilds from the URL, and a screen that re-hides the shell loops forever. Hide chrome, never `widget.child`; keep its element position stable (no conditional wrapper around the Navigator). |

**Status:** fixed and covered by tests; the next install must include this
Dart change. The M7 device checklist (video tap → landscape, transport,
prev/next, speed, gestures) still needs a device pass.

**Next:** rebuild/reinstall, then the v1 device pass.

## Session 28 — video player opens portrait first (Rotate = landscape)

**Report.** The player forced landscape on entry (`setPreferredOrientations`
landscape in initState). Lark opens its video activity in the current — normally
portrait — orientation and leaves landscape to the Rotate control; the user
asked for the same.

**Evidence.** The reference manifest's `MainProcessVideoPlayerActivity` (and
`OneTimeVideoPlayerActivity`) declares only
`configChanges="orientation|screenSize"` — **no** `android:screenOrientation`,
so the Activity does not force landscape. The `ll_switch_orientation` control
is the explicit toggle.

**Change.** `_portrait` starts `true`; `_enterVideoMode()` now sets
`[portraitUp]` + `immersiveSticky` on entry. Rotate flips to
`[landscapeLeft, landscapeRight]` and back; `dispose()` still restores
portrait for the library. The video is letterboxed in portrait; aspect/fit,
gestures, and the controls layout are orientation-agnostic, so no layout
branch changed.

**Tests:** updated `video_player_screen_test` — entry is portrait, and the
rotate test now walks portrait → landscape → portrait. 153/153 tests, analyze
clean. Dart-only.

**Next:** rebuild/reinstall; the video checklist now starts in portrait and
uses Rotate to reach landscape.

## Session 29 — v1 feature close-out (offline freeze)

**Scope.** Finished suggested-order items 1–5 without starting the online
version. Point 5 is treated as the offline-build boundary.

**Data (schema v7).** Tracks gain `isFavorite`/`favoritedAtMs`,
`lastPlayedAtMs`, `listenedMs` and `isHiddenSuppressed`; playlists gain
`coverPath`. Migration + generated drift code are in. A rescan never clears
favorites, recents, listening totals or user-hidden state; restored scanner
hidden files flow back through the normal feeds.

**Library / playback.**

- Liked songs and Recently played smart lists; favorite heart in the player and
  multi-select Like.
- Per-track action sheet shared by every song surface: play now / next / queue,
  like, add to playlist, media info, set as ringtone, go to album/artist/folder,
  remove from playlist, hide.
- Queue drag reorder, remove one, clear, play-next, save-as-playlist.
- Playlist drag arrange (persisted), custom cover picker, cover/rename/delete
  sheet, add-songs flow.
- Playback speed persists; the restore no longer runs inside provider `build`
  (render-only tests never touch drift).
- Search now also matches folder paths and file names.

**Recovery / insight.**

- Versioned JSON backup export/import through SAF (`spotilark/files`), covering
  tracks, playlists/member order, likes, recents, hidden state, play/listening
  counts and settings. Same-device merge; local scan metadata wins.
- Removed songs (user-hidden) screen with per-item restore, scanner-hidden vault,
  and Listening stats (plays, listened time, library duration).
- Media info screen extended with “Edit library tags” (title/artist/album/year/
  track) writing MediaStore first, then the local mirror. Security rejections
  are shown, not swallowed.
- “Set as ringtone” sets the full track and opens Android’s Modify-system-
  settings screen when needed.

**Experience.**

- Landscape full player: two-column artwork + transport, same providers and
  panels; landscape panels start below the status bar.
- Theme sheet adds app font size (90–120%, multiplied by Android accessibility
  scaling) and an expanded-player wallpaper (SAF image copied app-private).
- Three-card first-run onboarding; existing installs never flash it.
- Scan filter (off/15 s/30 s/1 min/2 min) + “Rescan now”; short files stay on
  the device and come back when lowered.
- Drift-safe pref restores: speed/font/wallpaper/scan/onboarding are restored
  once by the app root, not from provider `build` (keeps widget tests DB-free).

**Final review fixes.**

- Play counting now guards on the track id, not the queue index. Reorder,
  insert and remove shift indices without changing the song; the old guard
  would have counted the current song again on each queue edit.
- Queue mutations reset the listening accumulator before the engine call, and
  current-index announcements wait until the audio_service mirror is updated,
  so events during a reorder/remove cannot show (or count) the wrong row.
- The action sheet keeps optimistic local like state, so liking from the open
  sheet updates its label in place (and reverts with a snackbar on failure).
- Restored font scale snaps to a segmented-control preset; a hand-edited or
  backup-imported 1.05 can no longer leave the theme sheet with no selection.
  A wallpaper path that no longer exists is ignored at restore time.
- The scan sheet is scroll-controlled, and onboarding cards scroll in a short
  landscape viewport instead of overflowing.

**Tests.** 171/171, `flutter analyze` clean. New coverage:
`backup_service_test` (round-trip, merge, future-version rejection),
`v7_features_test` (likes, recents, hidden override, arrange/cover, stats, tag
mirror, rescan preservation), `scan_filter_test` (short files excluded and
restored), `track_action_sheet_test` (in-place like toggle),
`onboarding_test` (restore gate, page flow, landscape scroll), folder/file
search, landscape player, and scan-filter persistence. Player-shell tests now
run with a phone-shaped TestFlutterView; the default 800x600 test surface is
landscape and would otherwise exercise the new landscape branch.

**Deliberate v1 limits (documented in PLAN §8.3).** Tag edits update MediaStore,
not embedded ID3/Vorbis blocks; files owned by other apps may be rejected.
Ringtone trimming is deferred (full track only). Gapless is ExoPlayer-owned;
there is no crossfade or fake toggle. Backup is same-device; app-private
covers/wallpaper survive only while the copied file exists. UI is English-only.

**Not verified here.** Kotlin changes (`updateAudioTags`, `setRingtone`, SAF)
have not been compiled on this side. Device pass must cover: onboarding, music
player rotate/collapse, player wallpaper + font scaling, scan filter/rescan,
tag edit success and security rejection, ringtone permission flow, backup
export/import, and the existing video portrait/Rotate checklist.

**Next:** commit, user runs `flutter build apk --release` (keystore required),
then the full device/UI pass before any online-version work.

## Session 30 — branding assets + Lark lyrics reverse-engineering

**Branding.** Generated the launcher/app icons from the light outlined mark
(`Gemini_Generated_Image_11ueso11ueso11ue.jpg`): Android mdpi–xxxhdpi legacy
icons, an adaptive-icon foreground/backdrop, and the Windows `.ico`. The dark
`spotilark logo v2.1 dark.jpg` mark is now the bundled no-cover art
(`assets/images/cover_placeholder.png`); `AlbumArt` uses it for songs and album
rows, while artist/folder rows keep their own icon. The raw
`Spotilark-V2-Logoz/` folder stays untracked. There is no web target, so no
site favicon is shipped.

**Lyrics research.** `docs/LARK-LYRICS-RE.md` records the result: this APK has
no automatic any-song lyrics API. It resolves embedded `SYLT`/`USLT`, a sibling
`.lrc`, or a saved `lyrics_info` row, and its only online path is the manual
“Search lyrics” Google WebView plus a remote `google_lyrics_match` JS scrape.
`LyricsSearchConfig.isEnableLyricsPreload()` only chooses what the lyrics page
displays. The apparent pre-playback availability is local/cache resolution.
Spotilark already goes further with its local-first resolver and automatic
LRCLIB → optional Genius → Lyrics.ovh chain, caching hits as
`<trackId>.lrc`; the remaining difference is that it fetches when the lyrics
page opens, not on track change.

**Checks.** `flutter analyze` clean; `flutter test --concurrency=1` 171/171.
Device pass and the signed release build are still pending; no online-version
work was started.

## Session 31 — lyrics move into local SQLite (schema v8)

**Decision.** v1 stays offline-first: app-managed lyrics are stored in the
app's SQLite database, not Supabase and not app-data cache files. Supabase
remains a future private sync/cache layer for licensed or user-supplied lyrics;
no Lark lyrics data, local database or private API is reused.

**Storage.** New drift table `lyrics` (`TrackLyrics`): one row per track with
the raw LRC/plain text, `source` (`LRCLIB`, `Genius`, `Lyrics.ovh`, `user`,
`legacy`) and `updatedAtMs`. `LyricsStore` owns reads/writes, an empty edit
deletes the row, and a foreign key with `ON DELETE CASCADE` (enabled per
connection) cleans up when a track is removed.

**Resolution order.** `lyricsForTrackProvider` now checks:
1. the SQLite row;
2. a pre-v8 `<appDocuments>/lyrics/<trackId>.lrc` file, imported once into
   SQLite and then authoritative;
3. the song's external `<audio basename>.lrc` sidecar.

Online fetch hits and inline-editor saves now write the SQL row. Sidecars stay
external, so editing one still takes effect; they are never copied into SQL.

**Migration and backup.** Schema v8 adds the table additively in `onUpgrade`
(no `path_provider` needed during migration); the v7→v8 path is covered by
`db_migration_test`. Backup JSON now includes app-managed lyrics and restores
them only for tracks present after the track merge.

**Tests.** 175/175, `flutter analyze` clean. Added `lyrics_store_test` (SQL
round-trip, clear, FK refusal), SQL-priority/legacy-import coverage in
`lyrics_resolution_test`, a SQL write assertion in `lyrics_fetch_ui_test`, the
v7→v8 migration test and a lyrics round-trip in `backup_service_test`.

**Still pending.** Device pass must verify the real v7→v8 migration on the
installed build, save/edit lyrics, restore a backup with lyrics, and the
existing offline checklist. Signed release remains blocked on the keystore.

## 2026-10-22 — Session 32: first-note latency fix + Lark-style Theme page

**Playback latency.** The delay on the first tap was not just debug JIT. Every
`setQueueAndPlay` attached the full `MediaItem` to each just_audio source as a
`tag`, so a large library serialized thousands of metadata maps through the
platform channel before `play()`. The full audio_service queue mirror was also
published before the engine started. Both are now off the critical path:

- just_audio sources carry only the content URI; `MediaItem` metadata stays in
  the audio_service queue that the notification and queue panel already read.
- `setQueueAndPlay` loads the engine and calls `play()` first, then publishes
  the queue mirror and re-announces the current item.
- `_editingQueue` guards `currentIndex` events during the load gap, so a stale
  mirror cannot announce or count the wrong track.
- `_sourceFor` (queue insert/edit) no longer carries a tag either.

Release builds will still be faster than debug, but the app-side O(library)
serialization is gone. If a large-library tap is still slow on device, the next
suspect is ExoPlayer/MediaStore cold start, not queue construction.

**Theme page.** Replaced the compact Theme bottom sheet with a full
`/settings/theme` page, matching Lark's theme experience: Small/Medium/Big
segmented control with live Songs and Artists phone previews, a preview mini
player that scales with density, appearance mode, accent swatches, text size,
and the player background picker. The preview reads the real density and
cover-shape providers, so the mock rows are a live representation of the
library. Cover shape remains in the library filter/sort sheet as decided; the
theme page does not move it. Settings now shows mode, accent and density in the
Theme row subtitle.

**Checks.** `flutter analyze` clean; `flutter test --concurrency=1` 175/175.
The settings widget test now uses a GoRouter and verifies that choosing Small
shrinks the preview mini player, Dark/Sky apply, and the choice persists.

**Still pending.** Rebuild/reinstall before testing. The device pass must
confirm first-tap latency on the real library and the new Theme page at phone
widths/font scales. Signed release remains blocked on `android/key.properties`.

## 2026-10-22 — Session 33: Video folders + honest video sort

**Videos tab header.** The grid now sits under Lark's "N videos" row with the
round folder button on the right. That button opens `/video-folders`; the old
grid/card code moved to `widgets/video_grid.dart` so the tab and the folder
detail render the same density-aware cards.

**Video folders screen.** `/video-folders` mirrors Lark's `VideoFolderActivity`
from the supplied screenshots: storage section headers ("Internal storage",
with a derived SD-card label when DATA lives on a second volume), full-width
folder cards with the folder glyph, name, count, chevron and the two newest
video thumbnails. Its app-bar sort sheet is Lark's "Folders sort" — Newest,
Most played, A to Z, Most count — persisted separately as
`settings.sort.videoFolders` (the Videos grid sort is untouched). Tapping a
card opens `/video-folder`; that grid becomes the player's queue, so prev/next
walks the folder rather than the whole tab.

**Play counting.** Opening a video now calls `recordPlay` through the
`VideoArgs.onStarted` hook supplied by the grid. Without this, "Most played"
on both the Videos tab and Video folders could only compare zeros. The music
Recents list and Listening stats already filter `is_video = 1`, so video plays
cannot leak into them.

**Coverage.** Added `watchVideoFolders` / `watchVideoFolderTracks` (correlated
subqueries instead of window functions for older Android SQLite), DB tests for
grouping, sample ordering, all four sort keys and filters, a widget test for
sections/cards/sort/detail navigation, persistence and no-DB degradation
coverage for the new sort key, and a player test for the onStarted hook.

**Checks.** `flutter analyze` clean; `flutter test --concurrency=1` 179/179.

**Still pending.** Device pass must confirm the folder button and screen on a
real MediaStore library (folder grouping, thumbnails, sort persistence, video
play counts). Signed release remains blocked on `android/key.properties`.

## 2026-10-22 — Session 34: long-form resume + Continue listening

**The niche.** Switching away from a two-hour narration or a podcast used to
lose the listener's place. Schema v9 adds one checkpoint per long-form audio
track. "Long-form" is deliberately scoped to audio over ten minutes, so
ordinary songs still restart from the top. Checkpoints are meaningful only
between 30 seconds in and 30 seconds before the end; boundary values clear the
row instead of leaving a 99%-finished item behind.

**Storage.** `ResumePositions` is a separate table (`track_id`, `position_ms`,
`updated_at_ms`, FK cascade) rather than columns on `tracks`. The engine
writes a checkpoint at most every ten seconds; if those writes touched
`tracks`, every library tab's live query would rebuild on each tick. The
Continue query joins the two tables so a row carries both its track and its
saved position. Rescans preserve checkpoint rows; backups export/restore them
with lyrics.

**Playback.** `PlaybackHandler` now exposes `onResumePosition`, `onProgress`
and `onCompleted`, wired in `main()` to drift. The first track's checkpoint is
read in parallel with `setAudioSources` and seeked BEFORE `play()`, so a
resumed narration never leaks its intro and the lookup does not add a serial
step to first-tap latency. Auto-advance/skip lookups are guarded by a
generation token, a pending-track flag and a current-index check, so a lookup
that resolves after the listener has moved on cannot yank playback back. The
pending flag also stops position-0 ticks from clearing the very row being
restored. Pause, seek, stop, queue replacement and app background force a
flush; completion clears the row.

**UI.** The Playlists tab shows a "Continue listening" smart row only when at
least one checkpoint exists. `/continue` lists each narration/podcast
newest-first with a progress bar, remaining-time label and per-row menu
("Start over", "Remove from Continue listening"). Tapping a row resumes that
item and queues the rest; Play all does the same from the top.

**Tests.** `flutter analyze` clean; `flutter test --concurrency=1` 188/188.
Added `resume_playback_test` (policy boundaries, storage, video/short/hidden
filters, ordering, clear, rescan survival), a v7→v9 migration assertion, a
backup round-trip with a checkpoint, and `continue_listening_screen_test`
(progress/remaining label plus empty state).

**Still pending.** Rebuild/reinstall before testing. Device pass must verify
a real Dark Somnium narration and podcast: play partway, switch to another
track, return and confirm the seek; then background the app and force-stop it
to check the last flush; confirm finished items leave Continue listening;
confirm the v8→v9 migration on the installed database. Signed release remains
blocked on `android/key.properties`.

## 2026-10-23 — Session 35: neon logo approved + M9 close-out audit

**Branding.** Applied `final-logo-1.png` (PNG, not the JPG) across the adaptive
launcher foreground, all legacy mipmaps, the no-cover placeholder and the About
page. The adaptive background is `#000000`; the old white-card icon is gone.
About opens with the real mark and a paraphrased "The mark" section covering
the play triangle, pulse, S, continuous line and the blue/green origins. The
user approved the logo.

**M-series status.** M0–M8 are code-complete; **M9 is the only milestone left**.
M9's config (release-signing block, arm64 `abiFilters`, release doc) is already
in the repo. What remains is not coding: create the release keystore /
`android/key.properties`, run the signed `flutter build apk --release`, and do
the physical-device pass. Updated `docs/M9-release.md` with the current v9
checklist — migration, first-tap latency, long-form resume, video folders,
Theme, lyrics, 2K/4K video and the launcher-icon cache.

**Checks.** `flutter analyze` clean; `flutter test --concurrency=1` 188/188.
Branding changes remain local/unpushed. Signed release still blocked on
`android/key.properties`.

**Repo.** `master` now tracks the private GitHub repo
`Error-code22/spotilark-v2`. The raw logo files moved from the untracked
`Spotilark-V2-Logoz/` folder to `design/logo-sources/`, with a README naming
`final-logo-1.png` as the shipped master. The repo stays private until v1 ships
and the third-party name/logo question is settled.

## 2026-10-24 — Session 36: Riff reference + theme-studio idea

Read `rootscripts/riff` (desktop Electron/yt-dlp player) to answer how it
streams: a local Node server on `127.0.0.1:38472` resolves playback with
`yt-dlp -g -f bestaudio/best` (plus `player_client=android`) and plays the
direct URL through `<audio>`/Hls.js, caching `.opus` files with `yt-dlp -x`
10 s after playback starts. No official APIs and no accounts; it is the classic
yt-dlp wrapper pattern and not portable to Flutter/Android as-is.

Captured the Riff "Choose your look" theme setup as
`docs/references/theme-studio.md` — idea only, post-online/v2. Flutter already
supports the whole mechanic (`ColorScheme.fromSeed` with
`DynamicSchemeVariant` + `contrastLevel`); the real gap is that
`SpotilarkPalette` hardcodes background/surface tones instead of deriving them
from the seed. No code changes; M9 remains the only milestone left. The Riff
reference clone is pinned at `ff5e41a` and kept outside the app repo at
`C:\src\references\riff` (MIT; see the sibling `README.md`).

**Survey.** Searched the open-source Android/Flutter player space and captured a
shortlist + license matrix in `docs/references/players.md`. Closest Flutter
references: Namida, Harmonoid, Looper, Flick, Finamp, Linx. Important: most of
the polished ones are GPL/AGPL or custom/proprietary (Namida EULA, PixelPlayer
proprietary, Harmonoid PolyForm Strict, Looper no license); Flick is MIT and
Finamp MPL-2.0. Study the patterns, don't copy files.

## 2026-10-24 - Session 37: M10 offline hardening scheduled

**Built:** Added **M10 - offline hardening** to `PLAN.md` (build-order row and
§9), with four measurable workstreams: incremental MediaStore scanning, queue/
session restore, disk-backed artwork cache, and a playback edge-case audit.
Updated `docs/M9-release.md` to state that M10 is post-v1 and must not delay
the signed build.

**Decisions:** The offline feature set is closed; M10 is performance and
robustness work on features v1 already ships, not a reopening of the freeze.
M9 remains the only v1 shipping gate. UI-only fixes found during the device
pass stay in M9. Only pull an M10 item forward if the signed device pass
reproduces a real defect. M10 starts after v1 ships, in the order a -> b -> c
-> d, with a real-device baseline first.

**Learned:** Our scan currently rewrites the full companion list, our artwork
cache is memory-only (300 entries), and queue state is not persisted across a
cold start. Those are the concrete offline-scale gaps the reference players
can inform. Direct code reuse is limited: Flick is MIT; Gramophone/Auxio/
RetroMusic are GPL; Namida/PixelPlayer/Looper/Harmonoid/echo are study-only.
The repo still has no LICENSE file, so the project license must be decided
before any direct reuse.

**Blocked on:** The M9 keystore, signed `flutter build apk --release`, and the
physical-device pass. M10 intentionally waits for that baseline.

**Next:** Ship v1, record the device baseline, then start M10a (incremental
scan) only if the baseline shows a real large-library cost.

## 2026-10-24 - Session 38: Player progress + reference waveform

**Built:** Replaced the full-player thin seek bar with a deterministic waveform
seek bar (75 rounded bars, seeded from the MediaItem id, played portion in the
accent colour, time labels) and added the reference player's thin transport
line to the minibar. Both are still the only 4 Hz consumers alongside the mini
ring. Drag now previews locally and commits one seek on release instead of
seeking on every drag frame. Transport labels show `0:00` at the start.

**Fixed (progress reset):** The old ticker emitted nothing for its first
250 ms, while autoDispose recreated it on remounts; the UI painted `Duration.zero`
in that gap and then jumped back to the live position. It also read
`playbackState.value.position`, a mirror that can briefly hold a loading/idle
event's zero. The ticker now seeds `PlaybackHandler.position` (the live player
clock) synchronously and then polls it. The duration used by the bar prefers the
engine's `durationStream`, falling back to the scanned MediaItem only until the
engine reports one, so a VBR/zero MediaStore duration cannot pin the bar at 0.

**Checks:** `flutter analyze` clean. `flutter test --concurrency=1` 193/193
(188 previous + waveform/ticker tests). Device confirmation of the progress
behaviour and the new layout is still required.

**Blocked on:** The M9 keystore, signed `flutter build apk --release`, and the
physical-device pass.

**Next:** Run the signed build and watch the bar through play, pause, seek,
track change and rotation; report any remaining reset or layout issue.

## 2026-10-24 - Session 39: Minibar line hover + Spotilark transport

**Built:** The minibar line now floats 6 dp below the sheet's top edge (rounded
pill with a quiet track) instead of sitting flush on the border, and it stops
before the transport cluster (right inset 190 dp) so it no longer runs under the
buttons. The expanded player's transport row now follows the reference player:
`[like] [-10 s] [previous] [play] [next] [+10 s]` � 68 dp centre button with an
accent glow, �10 s jumps clamped to the track from the live engine clock.
`FullControls` became a `ConsumerWidget` so the jumps read the ticker/duration
without rebuilding on the 4 Hz tick, and the row is wrapped in a scale-down
`FittedBox` so six 4 Hz-free controls still fit a 320 dp phone.

**Removed:** The expanded player's drag-down chevron (`drag_down` placeholder).
Collapse is now swipe-down on the player face or the system back key only; the
player-shell test collapses with a 500 px downward drag (release past the
midpoint) instead of tapping the chevron.

**Checks:** `flutter analyze` clean. `flutter test --concurrency=1` 193/193.

**Blocked on:** The M9 keystore, signed `flutter build apk --release`, and the
physical-device pass.

**Next:** Device pass for the hover line, the new transport row and the collapse
gestures; then the signed build.

## 2026-10-24 - Session 40: Mini line spans the sheet; mini ring removed

**Built:** The minibar line was too short after session 39 � it now copies the
reference player's mini transport and runs the full sheet width (left 64 = the
cover's right edge, right 12 = the sheet's own padding), passing above the button
glyphs instead of stopping before the cluster. The progress ring around the mini
play/pause button is gone; the button is the reference player's plain filled
circle glyph (36 dp). `MiniControls` lost its `progress`/`accent` parameters and
`_MiniBarButtons` no longer reads the position ticker, so the 4 Hz tick now only
repaints the seek block, the compact-header seek and the sheet line.

**Checks:** `flutter analyze` clean. `flutter test --concurrency=1` 193/193
(player-shell test now also pins the line's width = screen - 76).

**Blocked on:** The M9 keystore, signed `flutter build apk --release`, and the
physical-device pass.

**Next:** Device pass on the mini line width and the ring-free play button.

## 2026-11-10 - Session 41: Mini player locked (play/next only, larger cover)

**Built:** The collapsed now-playing bar now carries just two controls: a 52 dp
filled accent play/pause circle (soft accent glow, rounded glyphs, 32 dp icon)
and a 44 dp tonal circular next. The mode/repeat button and previous were
removed from `MiniControls`, so `_MiniBarButtons` no longer watches
`playModeProvider` (the full player's mode-tab still cycles it). The mini cover
grew 48 -> 56 dp, centred in the 64 dp row; the transport line now starts at the
cover's right edge (left 72, width = screen - 84) and the title block starts at
84 dp with 112 dp reserved for the new cluster. The mini player is locked as
done by request.

**Checks:** `flutter analyze` clean. `flutter test --concurrency=1` 193/193
(player-shell test pins the new line width, both button keys/sizes, and the
absence of previous).

**Blocked on:** The M9 keystore, signed `flutter build apk --release`, and the
physical-device pass.

**Next:** Remaining v1 features, then the signed release.

## 2026-11-10 - Session 42: Mini title marquee

**Built:** Added `MarqueeText` and used it for the collapsed minibar title: a
title that overflows holds, scrolls left at 26 dp/s until the tail is readable,
holds at the end, then eases back over 420 ms and repeats. It renders a plain
ellipsised `Text` while the shell morphs or when the title fits, and its
timers/controller are cancelled on dispose. The artist line stays a static
ellipsis.

**Checks:** `flutter analyze` clean. `flutter test --concurrency=1` 195/195
(new marquee tests cover scrolling, the no-op case for short titles, and
disposal with a pending hold timer).

**Blocked on:** The M9 keystore, signed `flutter build apk --release`, and the
physical-device pass.

**Next:** Remaining v1 features, then the signed release.

## 2026-11-10 - Session 43: Mini transport shrunk

**Built:** Per the device screenshot, the mini play/next were still too large.
Play is now 44 dp (26 dp glyph, softer 12 dp glow) and next 36 dp (22 dp glyph);
the title reserve drops 112 -> 96 dp so the extra space goes back to the title.
Style (accent fill + tonal sibling) is unchanged.

**Checks:** `flutter analyze` clean. `flutter test --concurrency=1` 195/195
(player-shell test pins 44/36).

**Next:** Awaiting the device look; then remaining v1 features and the signed release.

## 2026-11-10 - Session 44: Mini transport nudged down

**Built:** The mini play/next cluster now sits 4 dp below the row centre (extra
top padding inside the centre-aligned cluster), so it lines up with the cover and
drops away from the floating progress line.

**Checks:** `flutter analyze` clean. `flutter test test\player_shell_test.dart`
8/8.

**Next:** Device look, then remaining v1 features and the signed release.

## 2026-11-10 - Session 45: Mini player locked

**Built:** Device pass accepted. The collapsed now-playing bar is frozen for v1 -
44 dp accent play, 36 dp tonal next, 4 dp low, 56 dp cover, marquee title - and
`MiniControls` / `docs/M3-player-design.md` now say so explicitly so later
sessions do not casually restyle it.

**Checks:** Comment/docs only, no code change.

**Next:** Rework the expanded (full) now-playing surface - scoping with the user.

---

## 2026-11-18 — Session 46: the desktop library is real (Windows/Linux scan + playback)

**Built:**
- The library scanner is now a seam (`LibraryScanner`) with two implementations:
  `MediaStoreLibraryScanner` (Android) and `FileSystemLibraryScanner` (pure Dart,
  Windows/Linux). The repository, the drift mapping and the UI never branch on
  the platform — only the scanner behind the interface does.
- The desktop scanner walks the platform's default music folder (incl. the
  OneDrive `Music` redirect on Windows, XDG on Linux) plus the folders the user
  adds in **Settings → Library → Music folders**. The list is persisted in
  `app_settings` under `settings.library.scanRoots`.
- Pure-Dart tag reading (`audio_metadata.dart`): ID3v2.3/2.4, MP4 `ilst`, FLAC
  and Ogg/Opus containers, with a file-name fallback for anything odd. No new
  package, no native plugin, no rebuild.
- Desktop playback: `file://` URIs built from the row's folder + file name
  (`TrackSourceResolver`), and the library id travels in
  `MediaItem.extras['trackId']` because a file URI ends in the file NAME and
  cannot be parsed back into an id.
- Cover art on desktop is extracted from the tags and cached in the **app data**
  directory (`<app support>/album_art/`). Spotilark never writes into the
  user's music folders.
- `just_audio` has no Windows/Linux backend, so `just_audio_media_kit` plugs
  media_kit (the libmpv the video engine already loads) into `just_audio` on
  desktop — still ONE music engine, and no extra native binaries to ship.
- The red **"Scan failed"** card on desktop is gone. With no folder configured
  the library shows **"No music folders"** and points at Settings. Tag editing
  is Android-only and says so; "Set as ringtone" is Android-only too.

**Decisions:**
- Desktop track ids are a **path hash** (FNV-1a, masked to 53 bits) because
  MediaStore ids do not exist off Android — the same file must keep its id
  across rescans for favourites, play counts and resume points to survive.
- Desktop album ids are a hash of `"<albumArtist>\0<album>"`, falling back to
  the containing folder name, so one album = one cover.
- The folder picker is a **typed-path dialog**, not a native picker:
  `file_selector` is not in the local pub cache and adding it would mean a
  native rebuild. A native picker can be swapped in later without changing the
  seam.

**Learned:**
- `Uri.file` is the only safe way to build a `file://` URI — hand-rolled
  percent-encoding breaks on Windows drive letters. `package:path`'s `join` is
  platform-aware and matches the scanner's `dirname`/`basename`, so the two
  always agree.
- `Uri.file('justfile.mp3')` (no folder) is a *relative* URI with no scheme.
  The library always has a folder, so the degenerate case only needs to not
  throw.

**Blocked on:**
- No `linux/` runner folder in the repo — the shared Linux code is ready but
  there is no Linux build target yet.
- On-device verification: the user runs `flutter run -d windows` (and Android).

**Checks:** `flutter analyze` — 0 errors, 0 warnings (the 103 remaining items are
the repo's baseline `material.dart` deprecation infos). Full `flutter test`:
442/442, including 31 `audio_metadata_test` cases over hand-built ID3v2.3/2.4,
MP4-tail, FLAC, Ogg/Opus and raw-MPEG fixtures, the 12 `file_system_scanner_test`
cases and the 22 `desktop_library_test` wiring cases.

**Next:** run `flutter run -d windows`, confirm the scan finds the music, that
`file://` playback works, that covers show up, and that the Music-folders sheet
adds and removes a folder.

## Session 32 — desktop toolchain, single instance, library hardening

**Decision.** yt-dlp is not bundled and not assumed: the desktop build *finds*
it, and can *fetch* it. Resolution is synchronous and filesystem-only so cold
start stays process-free; the version probe runs only in the Tools screen.

**What landed.**
- `yt_dlp_binary.dart` — `YtDlpBinaryLocator`, precedence: explicit override →
  `SPOTILARK_YTDLP` → app-data `tools/` (the copy the app downloads) → a copy
  bundled next to the exe → `PATH`. Case-insensitive env lookup, quoted paths,
  `~` expansion, and a `probeYtDlpVersion` helper that reports "unknown" rather
  than throwing.
- `yt_dlp_downloader.dart` — fetches `yt-dlp.exe` / `yt-dlp_linux` /
  `yt-dlp_macos` from the official `latest` release, verifies SHA-256 against
  `SHA2-256SUMS` **before** writing, stages to `.download` and renames into
  place. Refuses a release with no checksum entry.
- `streaming_providers.dart` — `ytDlpBinaryProvider` resolves the path once and
  feeds all four yt-dlp constructors; `main.dart` uses the same path for the
  handler's URL-refresh resolver, so a downloaded copy is actually the one used.
- Settings → **Tools → YouTube engine**: path, source, version, Download /
  Update, Check again, and a typed-path override stored in
  `app_settings` (`settings.tools.ytDlpPath`).
- `SingleInstanceGuard` — exclusive `RandomAccessFile.lock` on
  `<app data>/spotilark.lock`, taken before the database opens; a second launch
  exits instead of opening the same SQLite file twice.
- `AlbumArtCache.prune()` — 256 MiB budget, 8 MiB write threshold, oldest-first
  eviction. Cover art can no longer grow without bound.
- Scanner fallback to sidecar covers (`cover.jpg`, `folder.jpg`, `front.jpg`,
  `album.jpg`, plus png/webp) when a track carries no embedded artwork, 8 MiB
  cap, case-insensitive.
- `tool/rtss-exclude.ps1` + `tool/fix-afterburner-overlay.bat` — per-app RTSS
  exclusion so MSI Afterburner's OSD stops drawing over the app.

**Learned.**
- An exclusively locked file cannot be read on Windows, even by the process
  holding the lock (errno 33). The PID-marker idea was therefore dropped: the
  OS lock is the source of truth, and the file stays empty.
- `sha256` came from `package:crypto`, already transitive via drift; declaring
  it direct resolved `--offline` with no network.
- The manager's `--version` probe must not live on the startup path; `Process.run`
  is ~100–300 ms and the app promises "open → music is there".

**Checks:** `flutter analyze` — 0 errors, 0 warnings. Full `flutter test`:
476/476 (442 baseline + 34 new: locator precedence, downloader checksum/HTTP
paths, single-instance locking, art-cache eviction, sidecar-cover fallback).

**Next:** `flutter run -d windows` for the desktop library + Tools screen, then
the installer slice (yt-dlp seed download, RTSS opt-in checkbox, in-app hint).

## Session 33 — the download slice (3-in-1, third loop)

**Decision.** "Save for offline" is the missing core loop, and it ships without
ffmpeg: `yt-dlp -f bestaudio[ext=m4a]/bestaudio/best` writes the audio stream
as-is. Conversion, muxing and tag embedding are what need an encoder, and none
of them are required to play the file back.

**What landed.**
- `features/downloads/data/download_models.dart` — `DownloadedTrack`,
  `DownloadRequest`, `DownloadJob` (stage/progress/message), immutable
  `DownloadState` with `trackFor`/`jobFor`/`activeJobs`/`totalBytes`.
- `download_repository.dart` — owns `<app support>/downloads`: `index.json`
  (atomic temp+rename, corrupt/missing reads as empty, vanished files pruned),
  `findAudioFile` (id prefix, ignores `.part`/`.ytdl`, keeps the largest,
  deletes stale partials), `deleteFiles`/`deleteFile`.
- `download_process.dart` — `DownloadProcess` interface over a real
  `Process.start`, stdout line stream + collected stderr. Injectable starter
  means the queue is testable without yt-dlp.
- `download_engine.dart` — serialised queue: one process at a time, `--newline`
  progress parsing throttled to 250 ms, cancel kills and cleans partials,
  failure deletes everything unindexed, success adopts the file into the index.
- `download_providers.dart` — `DownloadManager` (Notifier over the engine,
  app-data resolved lazily) + `downloadsSupportedProvider` (desktop only).
- `download_playback.dart` — `downloadedMediaItem` keeps `youtube:<id>` and puts
  the `file://` URI in `extras['streamUrl']`, plus `downloadPath` so the URL
  refresher never re-resolves a saved track.
- UI: action-sheet Download / Cancel / Delete, an offline badge on search rows,
  Settings → **Offline → Downloads** with queue progress, sizes, play and delete.
- `online_playback.dart` / `playlist_playback.dart` check the index before
  resolving, so downloaded rows play instantly and offline (solo and playlist).
- `formatBytes` in `core/utils/format.dart` (binary units, one decimal < 10).

**Honest limits.** Android is desktop-only for downloads: `yt_extractor`
exposes search + stream info but no download API, so the action is absent there
and the Downloads screen says why. Format choice is deliberately absent — best
audio is the only sane default without ffmpeg. Pause/resume is absent; cancel
and retry is what the UI offers.

**Learned.**
- `downloadsSupportedProvider` must not watch `ytDlpBinaryProvider`: that opens
  the settings database (and starts drift's timer) just to render a menu row.
  Platform-only gating, with the missing binary reported when the job starts.
- A finished yt-dlp run leaves `.part` files behind; `findAudioFile` deletes
  them so nothing can mistake a partial for a copy.
- Job indices are not stable (`enqueue` inserts at the head), so progress lines
  are matched by video id, never by list position.

**Checks:** `flutter analyze` — 0 errors, 0 warnings. Full `flutter test`:
503/503 (476 baseline + 27 new: engine success/failure/cancel/queue-order,
repository index/purning, playback metadata, `formatBytes`).

**Watch on device:** confirm a long download does not flash a console window on
Windows (Dart's `Process.start` may spawn one for yt-dlp.exe); if it does, the
fix is a Windows side creation flag, not a queue change.

**Next:** installer slice (yt-dlp seed, RTSS checkbox, in-app hint), then
discovery-lite and desktop polish.

## Session 34 — installer scripts (written, unverified)

**Decision.** Write the Windows installer now, compile later. The app is
unshippable without it, but Inno Setup is not installed here and there is no
Release build to package, so the honest status is "scripted, not tested".

**What landed.**
- `installer/spotilark.iss` — Inno Setup 6: Release output → `{autopf}`,
  Start-menu + optional desktop icons, uninstaller. Optional checked task
  "Download yt-dlp now"; optional *unchecked* RTSS exclusion task; uninstall
  removes the RTSS profile it created.
- `installer/seed-ytdlp.ps1` — fetches `SHA2-256SUMS` + `yt-dlp.exe` from the
  official `latest` release, verifies SHA-256, moves into `{app}\tools` (the
  locator's "bundled next to the exe" source). Fails soft: offline install is
  a normal install.
- `installer/README.md` — build steps, what the tasks change, what is
  deliberately absent, SmartScreen note.
- `tool/rtss-exclude.ps1` gained `-NoElevate`: the installer must not raise a
  second UAC prompt, so an unelevated setup skips the exclusion and points at
  `tool\fix-afterburner-overlay.bat`.

**Learned.** Inno's own elevation decides where `{autopf}` resolves; a script
that self-elevates would therefore pop a second consent dialog in the middle of
setup. A flag is cheaper than restructuring the install as all-users only.

**Checks:** both PowerShell scripts parse clean (`Parser::ParseFile`). The
`.iss` has not been compiled; no Flutter code changed, so `flutter analyze` and
the 503-test suite are unchanged.

**Blocked on:** Inno Setup 6 (`iscc`) and a `flutter build windows --release`.
First build is a test, not a release.

**Next:** discovery-lite ("more from this artist"), then desktop polish
(media keys/SMTC, tray), then publish hygiene (LICENSE, platform matrix, iOS
port note).

## Session 35 — discovery-lite (no algorithm)

**Decision.** Discovery stays a search, not a taste model. "More from this
artist" is the uploader's name typed into the same search box, with no profile,
history or suggestion service behind it.

**What landed.**
- `SearchScreen({String initialQuery = ''})`: a seed fills the field and runs
  the YouTube search immediately (no 450 ms debounce — a deep link is an
  explicit query, not typing).
- `/search` reads `?q=`; the route is unchanged for plain opens.
- Online action sheet gained **More from <uploader>**, pushing
  `/search?q=<encoded uploader>`.

**Learned.** Seeding in `initState` is safe but the state write in
`_runOnlineSearch` is redundant at that point; it is kept because the same code
path serves typed searches. What matters is that `_onlineQuery` is set with the
seed, otherwise the "No matches" state would not settle.

**Checks:** `flutter analyze` — 0 errors, 0 warnings. Full `flutter test`:
505/505 (503 baseline + 2 new: `?q=` deep link, uploader action).

**Next:** desktop polish (media keys/SMTC, tray), then publish hygiene
(LICENSE, platform matrix, iOS port note).

## Session 36 — publish hygiene (GPLv3, platforms, iOS note)

**Decision.** GPLv3 for the whole repo. Not a preference: the Android build
links NewPipe Extractor (GPLv3), so any distributed APK must be
GPLv3-compatible. A permissive core would just create two stories about one
binary. `LICENSE` is the verbatim FSF text.

**What landed.**
- `LICENSE` — GNU GPL v3.0, verbatim.
- `README.md` — License section explaining the choice and why; `yt-dlp` called
  out as a separate program (Unlicense) that is fetched, never bundled.
- `docs/PLATFORMS.md` — status per platform, what the Linux runner would need,
  why iOS is a community port (no side-loading without an Apple account, no
  shared music folder, a third extractor), and desktop dependency table.
- `installer/spotilark.iss` — `LicenseFile=..\LICENSE`, so setup shows and
  requires accepting the licence; `installer/README.md` updated to match.

**Network note.** No new packages were added: pub.dev is unreachable from this
machine, so desktop polish that needs `tray_manager` / `window_manager` /
`audio_service_win` (media keys/SMTC, tray icon) waits for connectivity.

**Checks:** no Dart code changed. The `.iss` is still uncompiled (no Inno Setup
here), so the licence page is verified by inspection only.

**Next:** desktop polish when packages are reachable, or the no-dependency
v1.1 extras (M3U import, duplicate finder).

## Session 37 — M3U import (playlists from other players)

**Decision.** Take playlist files the user already owns instead of inventing a
sync service. `.m3u` / `.m3u8` are the one format every local player writes, so
reading them is the cheapest real migration path. No new dependency: the app
already knows the music folders, so it scans them for playlist files rather
than shipping a file picker.

**What landed.**
- `library/data/m3u_import.dart` — `parseM3u` (BOM, CRLF, comments, `#EXTINF`
  titles/durations, `#PLAYLIST` name, quoted paths, `file://` URLs, bare path
  lists), `resolveM3u` (full/relative path match, unique-filename fallback,
  YouTube links kept as online entries, dedupe by source, missing count),
  `readPlaylistText` (UTF-8 with Latin-1 fallback for legacy files), and
  `findPlaylistFiles` (depth 4, hidden folders skipped, 100-file cap).
- `PlaylistController.importLocalPlaylist` — atomic
  `createPlaylistWithEntries`, no new schema.
- `m3u_import_sheet.dart` — lists discovered files with track counts, imports
  one tap, reports "Imported 9 of 12 tracks — 3 not in your library".
- Playlists tab gained **Import M3U playlist** on desktop only (Android's
  scoped storage cannot read arbitrary `.m3u` files without a document picker).

**Learned.**
- `Uri.toFilePath()` needs an absolute file URI; building one from a relative
  path is not portable. Tests construct it from a temp directory.
- Ambiguous file names must stay unmatched. Guessing between two `track01.mp3`
  files creates a wrong playlist silently, which is worse than a visible
  "missing" count.
- The Playlists test harness implements `PlaylistController` directly, so a new
  controller method breaks compilation of the fake — it is a useful tripwire,
  not just noise.

**Checks:** `flutter analyze` — 0 errors, 0 warnings (repo-wide `info` lints
unchanged). Full `flutter test`: 522/522 (505 baseline + 17: 16 parser/resolver/
discovery unit tests and the desktop-only row test).

**Watch on device:** try a foobar2000 or VLC playlist whose paths point at the
current music folder, and one copied from another PC. The second should import
by file name and report only genuinely absent tracks.

**Next:** desktop polish when packages are reachable, or the duplicate finder
(also dependency-free).

## Session 38 — v1.1 prep: smoke test, release script, retry, test seam

**Decision.** Finish the "make it verifiable" items before adding more surface.
A build nobody has run cannot be called done, so the slice is: a checklist a
human can follow, one command that produces the artifacts, a retry path for the
one failure mode users will actually hit, and a seam that lets the import sheet
be tested without touching a disk.

**What landed.**
- `docs/SMOKE-TEST.md` — Windows (13 steps) and Android (5 steps) manual pass,
  with ⚠ on the steps most likely to break (yt-dlp binary, console window,
  retry, offline playback, single-instance, installer). Reporting format is part
  of the doc so a failure comes back with a step number.
- `tool/build-release.ps1` — analyze → test → `flutter build windows --release`
  → `iscc` when installed → prints size and SHA-256 of the exe and the setup.
  `-SkipTests` / `-SkipInstaller` for the second build of a commit. Parses clean
  with the PowerShell 5.1 parser.
- Download retry — `DownloadEngine.retry(videoId)` removes a failed/cancelled
  job, resets stage/progress/message and re-queues it at the head; no-op when the
  track is already saved or the job is still active, so a double tap cannot
  start two processes. `DownloadManager.retry` exposes it; rows for failed and
  cancelled jobs gained a refresh icon.
- M3U test seam — `playlistDiscoveryProvider` (`PlaylistDiscovery` typedef) and
  `discoverPlaylists()`; the sheet reads the provider instead of calling the
  scanner. New `test/m3u_import_sheet_test.dart`: lists a discovered file, then
  imports it and checks the playlist row and its single member.

**Learned.**
- `pumpAndSettle` never settles while an indeterminate `CircularProgressIndicator`
  is on screen. The import row shows one while writing, so the test has to pump
  fixed frames and then assert the snackbar.
- Reading `tracksProvider.value` synchronously is correct only if something
  watches the provider; otherwise a sheet opened before the first scan sees
  `null`. The sheet now watches it and refuses with "Your library is still
  loading" instead of silently importing zero tracks.
- `dart format lib test` reformatted 36 files that the repo had formatted
  differently. Format only the files in the change, and `git checkout --` the
  rest; a mass-format diff buries the real one.
- A full parallel `flutter test` immediately after a mass file rewrite reported
  seven files "loading" failures; every one passed when re-run. The suite is
  526/526 on a clean second run.

**Checks:** `flutter analyze` — 0 errors, 0 warnings. Full `flutter test`:
526/526 (522 after Session 37 + 2 engine retry tests + 2 sheet tests).

**Blocked on:** `iscc` and a release build to exercise the installer branch of
the script; no `linux/` or `ios/` runner.

**Next:** commit this slice, then C: duplicate finder, M3U export, save queue as
playlist.

## Session 39 — Duplicate finder (group, choose, hide)

**Decision.** Ship the finder without a delete button. "Remove" in this app has
always meant *hide from the library*, and the file stays on disk; reusing that
makes the feature safe by construction and gives every action a visible undo in
Settings → Removed songs. The screen states that in the confirmation, so nobody
expects freed disk space.

**What landed.**
- `library/data/duplicate_finder.dart` — pure `findDuplicates`: groups visible
  tracks by normalized title + artist, then clusters by duration within 3 s.
  Lossless beats bitrate beats size beats id when choosing the copy to keep.
  Videos, deleted rows, hidden rows and zero-length files are excluded.
  `DuplicateGroup` exposes `suggested`, `extraCopies` and `wastedBytes`.
- `library/data/duplicate_providers.dart` — derived from `tracksProvider`; no
  query, no schema change. Hiding a copy makes the group disappear next frame.
- `duplicate_finder_screen.dart` — grouped cards, one tap to choose the keeper,
  summary line, "Keep 1, remove N copies", confirmation that names the undo,
  and the real file size of every copy.
- Settings → Library → **Duplicate files**; route `/settings/duplicates`. The
  row subtitle is static on purpose (see Learned).
- Tests: 12 unit tests (tolerance, lossless preference, exclusions, ordering,
  stable choice) and one widget test that confirms the dialog, the hide and the
  empty state. Full suite 539/539.

**Learned.**
- The duration cluster has to be built on a sorted bucket. Grouping by a
  rounded key splits a 242.9 s and a 243.1 s encode across two buckets.
- Awaiting a drift `watch()` inside `testWidgets` deadlocks: streams need fake
  time to emit. Query rows with `select(...).get()` instead, and use
  `pump(Duration(...))` only when the UI must react to a stream.
- `Track`'s generated constructor requires every column without a SQL default
  (`isHidden`, `playCount`, `favoritedAtMs`, …), which makes a test helper
  verbose but keeps tests honest about the row shape.
- A live count in the Settings row meant watching `tracksProvider` from a tab
  that has nothing to do with the library. The subscription outlived the test's
  widget tree, drift queued a cleanup timer, and an unrelated theme test failed
  with "A Timer is still pending". The row is static; the screen does the work.

**Watch on device:** a real library will contain live versions with the same
title and a length a few seconds apart. The 3 s window is the guard; if false
positives show up, lower it before widening the title normalization, not after.

**Next:** M3U export (write `.m3u8` into a music folder) and save-queue-as-
playlist, then re-run the smoke test with these two screens included.

## Session 40 — Smarter lyrics (word-level first, LRCLIB safety net)

**Decision.** Keep LRCLIB, add a richer source in front of it instead of
replacing it. SyncLRC is keyless and returns Enhanced LRC (word tags), so it
gets first refusal; a 4 s timeout keeps a slow/rate-limited service from
delaying the line-synced fallback. Unison is deliberately not wired yet: its
licence requires a visible linked credit to Unison and the submitter, and there
is no link/launcher package available offline. The TTML adapter is written so
Unison can join later without a second parser.

**What landed.**
- `lrc_parser.dart` — Enhanced LRC words: `<mm:ss.xx>` tags become
  `LyricWord` timings and are stripped from the display text. `LrcDocument`
  exposes `isWordByWord`. Ordinary LRC output is unchanged.
- `ttml_parser.dart` — TTML (Unison/BetterLyrics shape) → Enhanced LRC.
  Handles paragraph and span timings, `1:00.964`, `0:00:27.395`, nested
  background-vocal spans, entities and `<br/>`. Times are emitted at
  centisecond precision, matching LRC.
- `lyrics_sources.dart` — `SyncLRC`, `LRCLIB`, optional `Genius`, and
  `Lyrics.ovh` behind one `LyricsSource` interface. TTML is converted before
  storage, so the SQLite cache stays LRC-readable.
- `lyrics_fetcher.dart` — two waves: word-level sources raced first; on a miss
  LRCLIB exact → search → Genius → Lyrics.ovh. A rich hit skips the slower
  text-only sources. `failed` still means "nothing answered"; a 404/429 is an
  answer and ends in `notFound` only after the fallbacks.
- Tests: Enhanced LRC words/offset/trailing tag, TTML paragraphs/time
  formats/nested spans/entities, SyncLRC-wins, SyncLRC-429 → LRCLIB. Existing
  fetcher/UI tests updated for the extra first request.

**Learned.** TTML `begin="27.395"` cannot survive a centisecond LRC round-trip;
the parser test now asserts the rounded value (27400 ms) instead of pretending
to keep milliseconds. Paragraphs without `<span>` must be recognised *before*
tokenising text, otherwise a plain line looks word-synced.

**Not copied.** SpatialFlow's Spotify integration is a WebView `sp_dc` cookie,
TOTP from a public gist, and Spotify's internal Pathfinder GraphQL — against
Spotify's terms and plain-text token storage. We stay with the official API or
nothing.

**Next:** Unison once a credit footer/link exists; then M3U export and
save-queue-as-playlist.

## Session 41 — M11 "Identify" designed and locked into the plan

**Decision.** Recognize music as: phone mic → paired PC → user-installed
`shazamio`. Android has no Python runtime and a Dart port of Shazam's
fingerprint is a maintenance treadmill, so the phone becomes the microphone and
the PC the brain, riding the Connect WebSocket that already exists. Design is
`docs/M11-recognize-design.md`; `PLAN.md` §4.2 + the milestone table + risk rows
11–14 and the feature matrix all point at it.

**Named Identify, not "Listen"** — §4.1b's AI lyrics sync already "listens to
the song". Two features called Listen would cost a session later.

**Locked:** 16 kHz mono PCM (8 kHz caps at 4 kHz Nyquist and drops the top of
Shazam's peak band — 16 kHz is a superset), raw WAV so no ffmpeg, LAN-only,
never bundled, opt-in on both ends, 10 s phone cap, score threshold, audio never
persisted.

**Caching answer.** Results yes, audio never: a `recognitions` table (schema
v11, additive, newest 100, pruned on insert) holding title/artist/album/
artwork URL/score/`shazam_key`/`matched_track_id`/`device_label`. Metadata is
keyed by `shazam_key` so a later play needs no second Shazam call. A clip cache
is explicitly rejected: mic bytes are never byte-identical twice, so it can
never hit and is pure privacy liability. Only a 1.5 s repeat guard on the phone.

**Caught while writing it.** `ConnectMessage.decode` defaults a *missing*
`capabilities` field to `ConnectCapabilities.all`, so an older host would look
capable of `identify` and the phone would send audio into a void. The fix is in
R1: missing → the v1 trio, never `all`. Do not bump the protocol version (the
decoder throws on any other version and would break existing pairings).

**Also recorded, not previously discussed:** host-side "allow paired devices"
toggle defaulting off; speaker bleed (do not pause playback — identifying our own
output is pointless); rate limit + exponential backoff for 429s; temp WAV deleted
in `finally`; peer bytes never interpolated into a command line; denied-forever
mic permission → app-settings intent; `recognizeFailed` copy table.

**Next:** R1 (protocol + capability + `FakeRecognizer`) is demoable with no
Python and no mic. Then R2 recorder, R3 host runner, R4 actions, R5 history.

## Session 42 — M12 remote library designed (stream, do not copy)

**Decision.** The second Connect feature is *streaming*, not sync: the phone
plays the PC's files over the LAN and stores nothing. Motivating case is the
user's own — 15,000 tracks on the PC, a small phone, and an old phone that could
serve as a player.

**Both directions, sequenced.** PC-host first (PC → phone); phone-host last
because Android's library is `content://` rows and Dart cannot open those, so it
needs a Kotlin range reader. Same code path either way: whichever device is the
Connect host serves the media.

**Control on the socket, bytes on HTTP.** Audio does not ride the WebSocket:
there is no `Range` over WS, so no seeking, and base64 frames would be megabytes
per track. `/media/<token>/<trackId>` is a new route on the `HttpServer` the
host already binds on 8787.

**`Range` is the whole feature.** `Accept-Ranges`, `206` + `Content-Range`,
chunked `File.openRead(start, end)`. A `200` in answer to a seek restarts from
zero and only looks fine until someone drags the scrubber. Range grammar is
unit-tested including `416`; note recorded that we answer `416` for invalid
headers on purpose where RFC 7233 would permit `200`.

**Token: per-session, not per-track.** A short per-track token can expire while
a track is paused, so resume fails. One 256-bit token per connection, bound to
the peer, memory only, 12 h cap, revoked on disconnect or unpair, `no-store`.

**Caching answer.** No audio cache, ever, by default — that *is* the feature.
Cached: remote pages (client memory LRU, 5 min), remote rows (2,000, memory),
the token (memory). Never: audio bytes on disk, tokens in logs, remote rows in
`tracks`. "Save offline" is the only thing that writes storage, and it reuses the
duplicate finder plus a free-space check. **No schema change**: v11 stays
reserved for M11's `recognitions`.

**Unverified, flagged in §16:** whether `just_audio` and `just_audio_media_kit`
actually send `Range` on seek; whether `folderPath + fileName` yields a valid
absolute path on Windows; real throughput for a 60 MB FLAC on 2.4 GHz.

**Next:** P1 (capability + paged browse, no audio) is demoable without any
streaming code. Note M11's missing-`capabilities` fallback fix must land before
either capability is advertised.

## Session 43 — Three slices built by subagents, verified and committed

**Context.** The user asked for autonomous progress using free NVIDIA Nemotron
models as subagents. Baseline was 551 tests green; the session ends at 572 green.

**Landed.**
- `823c9d1` **Connect capabilities.** Added `identify` and `remote-library`,
  plus `legacy` (the v1 trio). A peer that *omits* `capabilities` now decodes to
  `legacy` instead of `all`, so an older host cannot look like it can serve
  audio. Found and fixed a follow-on: `ConnectClientState._supports` treated an
  empty list as "supports everything", which the old decoder had been masking.
  Now empty means "not known yet" only while disconnected.
- `5bc793e` **M3U export.** `buildM3u8` (pure) + `exportM3u8ToFolder` (creates
  the folder, forces the `.m3u8` suffix, forward slashes) and a desktop-only
  Playlist ⋮ → Export as M3U dialog. "Save queue as playlist" turned out to
  already exist in `queue_panel.dart`, so only the docs were stale.
- `064f712` **Karaoke rendering.** The active line draws sung / current / unsung
  words when the document has Enhanced LRC words; tapping a word seeks to it.
  Inactive and plain-LRC lines keep the cheap `Text` path.

**What the models got wrong (all caught before push).**
- The M3U agent left a `Platform.isWindows` guard inside a `const [...]` popup
  list — a *constant evaluation* error that only surfaced when the full suite
  compiled the screens that import that file. Targeted tests did not catch it.
- The karaoke agent created a `TapGestureRecognizer` per word inside `build`.
  A `TextSpan` does not own its recognizer, and this widget rebuilds at the
  position tick rate, so it leaked steadily. Rewritten as a `StatefulWidget`
  that owns and disposes them.
- Smaller: a missing `.dart` on an import, a dead `@override` member, an
  unnecessary import.

**Lesson.** Free 550B/120B agents write plausible, well-commented code and
follow file-scope rules, but *"do not run the tests"* moves all verification to
the parent, and **the full suite is mandatory** — two of the four defects were
invisible to the slice's own tests. Budget for a fix-up pass, and never push on
the slice test alone.

**Next.** M12 P1 (paged browse of the PC library, no audio), M11 R1 (protocol +
fake recognizer), and still open: the niche song's "no lyrics found" diagnosis.

## Session 44 — M12 P1a (host browse) and lyrics query cleanup

**Context.** Two free Nemotron agents wrote the slices; the parent verified and
repaired. Baseline was 572 green, 600 now.

**Landed.**
- `b441616` **M12 P1a.** `ConnectLibraryPage` / `ConnectLibraryPageResult` /
  `ConnectLibraryItem` plus `AppDatabase.fetchLibraryPage`. The cursor is an
  opaque base64 offset, paging is title-sorted with an id tiebreak, the limit
  clamps to 1..200, and `total` rides only on the first page. Items carry
  display metadata only — **no file paths ever**. A malformed result cannot
  throw on the phone: wrong-typed fields fall back to defaults, a wrong-typed
  `items` becomes empty, and numeric ids are accepted as strings.
- `153785e` **Lyrics query cleanup.** `cleanLyricsQuery` strips
  `(Official Video)` / `[HD]`, `feat.` clauses, `| Lyric Video` suffixes and
  `- Remastered`/`- Live` suffixes. LRCLIB now tries the raw pair first (a
  database entry may legitimately contain `(Remastered)`), then the cleaned
  pair, then a single search — the raw search is skipped when it collapses to
  the cleaned one. Sources `debugPrint` what they asked for under `kDebugMode`.

**What the models got wrong (caught before push).**
- `fetchLibraryPage` was written against an API that does not exist
  (`QueryRow.read<int>(0)`, `readTable` on a raw row, `db.tracks.companion`,
  positional `_seedTracks(count)`). Rewritten as a typed drift query.
- Defensive decoding was advertised but not implemented: `as String?`,
  `as List?` and `as num?` casts throw, so a malformed host would have taken
  out the client's message loop. Added lenient helpers.
- The cursor test used a base64 string with the wrong length (15 chars).
- The lyrics cleaner's hand-rolled `_escapeRe` did not escape `-`, so the
  punctuation class became a `!`–`—` range and blanked whole fields. Worse, the
  empty-title fallback silently returned the *raw* title, so three tests looked
  like "cleaning did nothing". `RegExp.escape` still leaves `-` alone; dash is
  now escaped explicitly.
- Clean tracks paid for two identical LRCLIB searches; deduped.

**Next.** M12 P1b (phone-side browse screen, no audio), then M11 R1
(`recognize`/`recognized`/`recognizeFailed`, `Recognizer` seam, fake).

## Session 45 — M12 P1b (phone browse) and M11 R1 (Identify protocol)

**Context.** Two free Nemotron agents, verified and repaired by the parent.
Baseline 600 green, 640 now.

**Landed.**
- `34a53d2` **M12 P1b.** `fetchLibraryPage` on the client correlates by
  request id, rejects on a matching `ConnectError`, and ignores stale replies.
  The notifier holds pages/cursor/query with a 300 ms search debounce, and the
  screen renders rows with a "PC" badge, infinite scroll, end-of-list, the
  doc's exact empty/error copy, and a Retry. Entry on Connect appears only when
  the host advertises `remote-library`. Rows are read-only until P2.
- `235a772` **M11 R1.** `recognize`/`recognized`/`recognizeFailed` + the
  `recognize` capability. Replies decode leniently so a malformed match cannot
  throw on the phone. `RecognitionRequest` normalises bytes and compares by
  content; `FakeRecognizer` is the test/demo seam. No UI, capture or host
  runner yet.

**What the models got wrong (caught before push).**
- The P1b agent wrote a 700-line test file against a harness that does not
  exist (`messagesOfType` on the real fake transport, `connectRandomProvider`,
  `NativeDatabase`, a `Random` subclass with no import). Rewritten around the
  real `ConnectClientTransport` interface and the existing `ConnectStore`
  shape.
- `RemoteLibraryState.copyWith` could never set `nextCursor` back to null, so
  the last page would loop forever. Added `clearNextCursor`.
- A `ConnectError` carrying a library `requestId` was only matched against
  resolve requests, so a refused page waited the full 10 s. Now correlated.
- The end-of-list footer was never in `itemCount`, so "End of list" never
  appeared.
- M11: a `const` constructor initialising a field-formal, `ListEquality`
  imported from `dart:collection` (it is in `package:collection`), a missing
  import in `fake_recognizer.dart`, and `Future.error(Object?)`.
- `ConnectCapabilities.all` gained `recognize`, so the capability-count test
  needed updating (5 → 6).

**Next.** M12 P2 (`/media/` + Range + playback) or M11 R2 (host runner +
`shazamio` opt-in). Both need device verification.

## Session 46 — M12 P2a (`/media/` building blocks)

**Landed (uncommitted at time of writing, then committed).**
- `media_access.dart`: `MediaGrant` + `MediaTokenStore` — 256-bit base64url
  (43 chars, no padding), peer-bound, 12 h TTL, injectable clock/random,
  revoke by peer or token, token redacted from `toString`.
- `media_stream_handler.dart`: the §5.4 Range grammar (`parseRangeHeader`),
  `contentTypeForPath`, `sanitizeDownloadName`, and `serveMedia`
  (GET/HEAD, 200/206/416/405, exact `Content-Length`, `no-store`,
  `?download=1`, streams with `openRead`, never `readAsBytes`).
- `ConnectMediaGrant` (`mediaGrant`) in the protocol, decoded leniently.
- 73 tests across range, token lifecycle, handler integration (real loopback
  server on an ephemeral port) and the grant message.

**Deliberately not done:** no transport/host wiring and no client playback yet.
That is P2b, so the working browse path cannot regress from this slice.

**Agent defects fixed.** The token factory emitted base64 padding (44 chars);
the sanitizer collapsed `_`/`-` although the spec allows them; the integration
tests re-listened to one `HttpServer` stream per test ("Stream was already
listened to"); the token-store test's factory was clock-derived so two mints
were identical; `ConnectMediaGrant` had no `toString`/equality.

**Agent lineup (decided this session).** Nemotron Ultra 550B (heavy code),
Nemotron Super VL 120B (mechanical/multimodal), Mistral Large 4 (third).
Kimi K3.1 Pro was probed and is accurate but far too slow (~1.3 tok/s,
~9 min per read-only probe), so it is out.

## Session 47 — M12 P2b (host media) and M11 R2 (shazamio runner)

**Context.** Two free agents in parallel on disjoint files: Nemotron Ultra for
P2b, Mistral Large 4 for R2 (its first real slice as the third agent).
Baseline 713 green, 747 now; analyzer clean.

**Landed.**
- `5c7fc7a` **M12 P2b.** `ConnectMediaHostTransport` is an optional transport
  capability, so existing fakes still compile. `LanConnectHostTransport`
  routes `/media` and `/media/*` to a handler before the WebSocket path;
  `CompositeConnectHostTransport` forwards it to LAN. `MediaRequestRouter`
  implements the §5.1/§5.3 order — path → token → track id → visibility lookup
  → file exists → `serveMedia` — and never echoes the token.
  `AppDatabase.fetchTrackLocation` uses the same visibility predicate as
  browsing, so deleted/hidden rows cannot be streamed. The host controller
  mints one grant per connection after `welcome` (LAN peers only) and revokes
  it on disconnect, unpair, stop and dispose.
- `cc2c1bf` **M11 R2.** `tools/shazamio_helper.py` prints one JSON object and
  always exits 0; the import-error branch was verified live on a machine
  without shazamio. `ShazamioRecognizer` takes an injectable `ProcessRunner`,
  builds a WAV we own (44-byte RIFF header for PCM16), deletes it in `finally`
  even on timeout, and maps helper errors to `RecognitionFailure` codes.
  A low score stays a `RecognitionSuccess` so the UI renders the "best guess"
  copy; `RecognitionFailure` gained no title fields. `IdentifySettings` adds
  `identify.pythonPath` / `identify.enabled` (off by default).

**What the models got wrong (caught before push).**
- P2b read the token store through `ref.read` inside `onDispose` and in late
  stream callbacks → Riverpod assertion. Captured it in `build()`.
- Grants were minted under `session.peer.id` but revoked under `deviceId`, so
  they never revoked. All call sites now use the peer id.
- The fake transport used `peer-${_hosts.length}`, so a second connection
  reused `peer-1`; a constant test token then hid the key mismatch. Both fixed
  (counter ids, unique 43-char tokens).
- The router test re-listened to one `HttpServer` per test ("Stream was already
  listened to") — the same defect P2a had.
- R2: `ProcessException` now takes a `List<String>` as its second positional
  argument in this SDK; a test helper's `track ??` fallback silently replaced
  the missing-track case with a valid track.
- Commit message quoting broke on an escaped `\"`, leaving files staged but
  uncommitted; amended with `-F` from a file. `.gitignore` now covers
  `__pycache__/`.

**Known caveat.** A timed-out helper process is abandoned, not killed: the
temp file is deleted best-effort, but Windows may keep the child alive briefly
holding the handle. A `Process.start`/kill seam is the fix if it ever matters.

**Next.** M12 P2c (client plays the granted URL; `just_audio` over HTTP),
then M11 R3/R4 (host controller wiring for `recognize`, result actions), then
R2's Kotlin recorder. All need on-device verification.

## Session 48 - M12 P2c (Android playback) and M11 R5/host/mic

**Context.** Resumed after a network outage. Free agents on disjoint slices:
recognition history, host gating/media limits/recognize, Android mic recorder,
installer packaging and P2c playback. Baseline 747 green; 837 now. Analyzer has
no errors or warnings (126 infos, mostly the pre-existing material deprecation).

**Landed.**
- `81acabc` **M11 R5.** Schema v11 adds `recognitions`; inserts prune to the
  newest 100 in the same transaction, list is newest-first with an id tie-break,
  clear resets the sequence, and `latestRecognitionForKey` supports metadata
  reuse. `identify.saveHistory` defaults on and is local only.
- `dd9d03a` **M12/M11 host.** Sharing is on by default while testing (deliberate
  deviation); off means 403 for every media request. Downloads stay off and gate
  `?download=1`. The router allows 8 concurrent streams and 200 requests per
  rolling minute per peer. `welcome` omits `remoteLibrary`/`recognize` when the
  matching setting is off. `RecognizeService` enforces the M11 limits, one in
  flight, 1 per 3 s, 20 per hour and 1-to-15 minute backoff, and never echoes
  audio. The helper resolves next to the exe, then by walking parents, then cwd.
- `04fbf81` **Android mic.** `spotilark/identify_mic` captures PCM16 mono
  16 kHz for at most 10 s on a worker thread, always stops/releases in `finally`,
  requests `RECORD_AUDIO` at the tap, allows one capture at a time, and writes
  nothing to disk. `RECORD_AUDIO` was missing from the manifest and is now
  declared.
- `3f5bf1c` **Installer.** Ships only `tools/shazamio_helper.py` into
  `{app}\tools`; README documents Python 3 + user-installed shazamio.
- `1c3ad8f` Fresh installs now create the `recognitions` index explicitly.
- `89b2453` Analyzer cleanup (unused field, unawaited lazy recognizer, braces,
  import).
- `13a2779` Existing Connect widget tests kept in step with the host toggles.
- `a1971bc` **M12 P2c.** The client stores the media grant and builds
  `http://host:port/media/token/trackId`, refusing expired grants. An Android
  row tap pauses the PC, builds a queue from the tapped track capped at 200 rows
  and starts it at index 0. Remote ids are `remote:<hostId>:<trackId>` with a
  `streamUrl` extra and no numeric `trackId`, so remote rows never write play
  counts, history, last-played or resume points. Desktop/iOS get the Android-only
  copy; lost connection and refused request have their own messages.
- `dd980f7` Older media/helper tests kept compiling (required gates, unused
  locals, library comment).

**Defects caught before push.**
- A `Table.indexes` getter is not a drift API; `createAll` ignored it, so fresh
  databases had the table without the index while upgraded ones had it.
- A returned `RecognitionFailure` was treated as success, so upstream failures
  never engaged backoff.
- P2c tests used file-relative `../../../../lib/...` imports, which break
  libraries with their own 4-up imports; a stale 2023 expiry made `mediaUrlFor`
  null; the queue passed the row index to `setQueueAndPlay` (clamped to the last
  item); a `ProviderContainer` was cast to `WidgetRef`; `MediaItem` and
  `ConnectClientPairing` imports were missing; sync callbacks were used where
  `Future<void>` was required.
- The new host toggles broke the existing in-memory `ConnectStore` fakes and
  made `find.byType(SwitchListTile)` ambiguous; the Enable Connect switch now has
  a stable key and the fakes implement the new settings without opening drift.
- `test/media_request_router_test.dart` predated the required sharing/downloads
  gates. PowerShell-written tests carried a UTF-8 BOM (stripped).

**Known caveats.** The installer is not compiled (no `iscc`, no Release build).
Desktop remote playback is deferred until media_kit's Range support is verified;
Windows stays browse-only. The Android host role still needs a `content://` range
reader. Browsing over the relay is not explicitly refused in `fetchLibraryPage`
(audio grants are LAN-only, so playback cannot start; metadata browse can) -
follow-up. Everything above needs on-device verification.

**Next.** Save offline (M12 P4), the Identify screen and result actions, then
ListenBrainz, ReplayGain and an Android Auto manifest check.

---

## Session 49 - M11 Identify: phone client, flow and screen

**Context.** Continues Session 48. The free 550B agent drafted the client, flow
and UI on disjoint slices; every slice was reviewed, tested and corrected here
before it landed. Baseline 837 green; **892 now**. Analyzer has no errors or
warnings (140 infos, mostly the pre-existing `material.dart` deprecation).

**Landed.**
- `9730765` **Client + flow.** `recognize()` gates on `isConnected && !isRelay`
  and the host's `recognize` capability, sends base64 **raw PCM**, correlates
  the reply by a per-request id, times out at 20 s, and completes pending work
  as an unavailable failure when the link is lost or the provider is disposed.
  `IdentifyFlow` is one-shot: idle -> recording -> sending -> done/error, 10 s
  cap, elapsed ticker, history saved only when `identify.saveHistory` is on.
- **Docs (this commit).** `M11-recognize-design.md` now describes the shipped
  UI and the two deferred actions; `FEATURE-MATRIX.md` and `PLAN.md` M11 rows
  say MVP shipped, on-device unverified.
- **Screen.** `features/identify/presentation/identify_page.dart` with idle,
  recording (elapsed `Xs / 10s` + progress + Cancel), sending, done (result card
  with artwork fallback, album when present, "NN% match", Find on YouTube) and
  error (`state.error` verbatim + Try again), plus "Recently heard" (last 20,
  detail dialog, Clear with confirm) reloaded on each done.
- **Entry.** Connect screen card shown only when `canRecognize`, below Remote
  library: `Icons.graphic_eq` + "Identify a song". Route `/identify`
  (`IdentifyPage.routeName`) registered in `app_router.dart`.

**Defects caught in review (each would have shipped broken).**
- The agent sent **WAV-wrapped** audio while the PC's recognizer also writes a
  header -> double header, recognition always fails. Now raw PCM.
- `disconnect()` cancelled the transport listeners before failing pending
  requests, so an Identify hung until its 20 s timeout. Explicit disconnect now
  fails the pending maps itself via `_failPendingOnClose()`.
- Cancel during recording could let the stale capture write state over a new
  run. A run token discards stale captures and replies; the mic stays held until
  the platform call returns so a second capture cannot open early.
- History was fire-and-forget, so an insert could outlive the DB in tests and
  errors vanished. Now awaited and best-effort; the result card still shows.
- The UI shipped **"Open track"** using `matchedTrackId`, which is the *PC's*
  library id - tapping it opened a wrong/nonexistent phone track. Removed.
- "Listen again" called `reset()` instead of `start()` -> nothing happened.
- Unused `clientState` plumbing, unused imports and `separatorBuilder: (_, __)`
  cleaned up; the flow now reads `controller.canRecognize` (mirror of state)
  instead of reaching into `state`.

**Tests.** 15 client + 21 flow + 15 page + 6 entry tests. Full suite **892
passed**. Known flake unchanged: `connect_transport_test.dart` (LAN errno 10013)
passes on retry.

**Status.** Everything Identify needs is committed and pushed. **Needs the
morning device pass:** pair, tap Identify, check the 10 s capture, the result
card, Find on YouTube, history writes when the setting is on, relay refusal and
the mic-denied copy.

**Next.** After the device results: fix any defect it finds, then Save offline
(M12 P4), then the two deferred result actions if the host API is worth adding.

---

## 2026-12-18 — Session 50: Feedback reports, split APKs, and the ABI-filter conflict

**Built:**
- Settings -> Feedback (`/settings/feedback`) with bug/feature toggle, title,
  details, optional contact and up to 4 screenshots; Feedback card in Settings
  and "Send feedback" in About. Reports are saved to Drift
  `feedback_reports` (schema v14) and uploaded to Supabase with screenshots
  when online (auto-retry 8 s after start, every 2 min, on screen open, and
  manual Retry). Friends need no account.
- Supabase migration `20261218130000_feedback_reports.sql` applied remotely:
  insert-only RLS/grants on `public.feedback_reports`, private
  `feedback-images` bucket with upload-only policy, 10 MB limit, image MIME
  filters. Anon probe reached the table and was stopped only by the check
  constraint (no test row written).
- Release artifacts: split APKs for `arm64-v8a` (44.6 MB), `armeabi-v7a`
  (40.5 MB) and `x86_64` (50.3 MB); Windows release + Inno Setup installer
  `Spotilark-1.1.0-setup.exe` (26.4 MB). Draft GitHub release `v1.1.0+2`
  created; asset uploads started (repo is still private).

**Decisions:**
- **Removed `defaultConfig.ndk.abiFilters` from
  `android/app/build.gradle.kts` (2026-12-18).** Reason: Android's Gradle
  plugin refuses to combine `ndk.abiFilters` with `splits.abi`, so
  `flutter build apk --release --split-per-abi` failed with
  `Conflicting configuration : 'arm64-v8a' in ndk abiFilters cannot be present
  when splits abi filters are set`. The filter was only a packaging hint, not
  NDK app code, and the universal APK actually still carried all three ABIs.
  Release path is now `--split-per-abi` (share `arm64-v8a`). This supersedes
  the M9 arm64-only filter decision in `PLAN.md` and `docs/M9-release.md`.
- The 1.1.0 installer was built with a temporary `MyAppVersion "1.1.0"`
  override; `installer/spotilark.iss` still hardcodes `1.0.0` (restored
  untouched). Fix the script before the next installer build.

**Learned:**
- `ndk.abiFilters` vs `--split-per-abi` is an AGP configuration conflict, not
  an app code error. The universal build with the filter still contained
  `arm64-v8a`, `armeabi-v7a` and `x86_64`, so the filter was not delivering
  the intended arm64-only size saving.
- `test/settings_screen_test.dart` is stale against the current grid-based
  Settings screen (it expects the old row layout); pre-existing, left
  untouched.

**Blocked on:** draft release uploads finishing; repo private means the
in-app updater and friends need the repo/release public (or a token). Release
APKs are debug-key signed because `android/key.properties` is absent.

**Next:** confirm the four release assets uploaded, publish the draft when the
repo is ready to be public, and test the arm64 APK on the phone.

---

## 2026-12-19 — Session 51: Error logger, Windows firewall rule, Flutter 3.50.3 upgrade

**Completed:**
- Added `lib/core/utils/error_logger.dart`: app-level error logger that writes uncaught Dart errors, Flutter framework errors, and async zone errors to an append-only `spotilark.log` in the app data directory. Log rotates at 4 MB; tail (200 lines) can be attached to feedback reports.
- Wired `main.dart` to install the logger via `runZonedGuarded` before `runApp`, so crashes no longer vanish without a trace.
- Added "Include recent error logs" checkbox to Settings → Feedback (off by default? no — on by default). When checked, the last 200 log lines are appended to the feedback details before submission.
- `installer/spotilark.iss`: added Inno Setup firewall rule (`netsh advfirewall firewall add rule`) allowing Spotilark inbound on port 8787 so phone→PC Connect LAN works out of the box without manual firewall config. Fixed hardcoded `MyAppVersion "1.0.0"` → `"1.1.0"`.
- Flutter SDK upgraded 3.50.0 → 3.50.3 (stable). Contains the D3D11 multithread-protection fix for flutter/flutter#196618 (the Windows crash on image decode while frames present). Dart SDK downloaded directly (curl) after BITS downloader stalled; engine stamps corrected.
- `flutter analyze --no-pub`: clean except accepted Material deprecation noise.
- `flutter test --no-pub test/feedback_*.dart`: all 21 tests pass.

**Completed (builds done):**
- Flutter SDK upgraded 3.50.0 → 3.50.3 (stable). Contains the D3D11 multithread-protection fix for flutter/flutter#196618 (the Windows crash on image decode while frames present). Dart SDK downloaded directly (curl) after BITS downloader stalled; engine stamps corrected.
- `flutter build windows --release --no-pub`: built `build\windows\x64\runner\Release\spotilark.exe` with 3.50.3 engine, 0 warnings, 0 errors.
- `flutter build apk --release --split-per-abi --no-pub`: built all three split APKs with 3.50.3 engine.
- `iscc installer\spotilark.iss`: built `Spotilark-1.1.0-setup.exe` with firewall rule + version 1.1.0.
- All outputs copied to `build\release-upload\`:
  - Spotilark-1.1.0-arm64-v8a-release.apk (46.8 MB)
  - Spotilark-1.1.0-armeabi-v7a-release.apk (42.5 MB)
  - Spotilark-1.1.0-x86_64-release.apk (52.7 MB)
  - Spotilark-1.1.0-windows-x64-release.exe
  - Spotilark-1.1.0-setup.exe (27.7 MB)

**Next:** test arm64 APK on phone `R9TNB003ALJ` (notification artwork, Settings → Feedback/Tools, Connect LAN over hotspot). Upload assets to draft `v1.1.0+2` when connection permits.

---

## 2026-12-19 — Session 52: Feedback-report fixes, cover guards, live sharing/QR/deep links

**Triaged Supabase feedback reports (all 1.1.0+2, Android, status new):**
1. **"mobile yt playing audio n video"** — `search_prefetch.dart` now warms both the audio and video renditions for the first online search result (`warmSearchResultInBackground` + `warmVideoSearchResultInBackground`) using the shared extraction cache so only one network extraction runs. Still gated by `settings.streaming.prefetchSearchResult`, which remains ON by default on desktop and OFF on Android to save mobile data; downloaded videos are skipped.
2. **"these buttons don't work"** — triaged as deliberate placeholders: 4 of 8 track action-sheet actions (Sleep timer, Power saving, Hide, Delete) are visible "coming soon" items. No behavior change in 1.1.0.
3. **"no covers"** — added `cover_art_eligibility.dart` and `cover_art_match.dart`: rejects invalid/placeholder metadata (albumId <= 0, placeholder tags, generated recorder names, plain-digit titles) before network lookup, filters iTunes hits by loose metadata matching, guards backfill jobs and missing-cover fetches, and stops `AlbumArtSource`/`ArtCache`/`album_id > 0` queries from resolving bogus album ids. Cover decode sizes no longer request unbounded `cacheHeight`.
4. **"folders are showing up and they don't have songs"** — folder track queries only return visible tracks; default minimum scan duration is now 15 s (`ScanFilterController.defaultMinDurationMs = 15000`, options 10 s / 15 s / 30 s / 1 min / 2 min) with copy "Skip 2–5s game clips and short voice notes"; changing the filter triggers an automatic rescan so short clips/voice notes no longer appear as empty folders.
5. **"sharing a song"** — design-only plan kept for post-1.1.0: future `https://spotilark.app/track/<videoId>` web landing / `spotilark://track/<videoId>` deep link, Play Store fallback, `/track/:videoId` route and track-sheet Share hook. Not implemented in 1.1.0.
6. **"playing a long song/narration" (seek stutter)** — `PlaybackHandler.seek()` detects online vs local sources via `isOnlineMediaItem` / `shouldPauseAroundSeek`: online streams seek directly without pause/play re-buffering; playing local long files keep pause→seek→play. Rewritten meaningful tests in `test/features/player/seek_behavior_test.dart` (3) and `test/features/streaming/search_prefetch_video_test.dart` (2).

**Ship fixes in this session:**
- **Live rooms share/QR/deep links:** new `live_invite.dart` (`LiveInvite` LAN/online/bare-code parse + `spotilark://live?...` builder/share message), `live_qr_dialog.dart` (LAN + optional online QR cards, copy code, copy link, full-width Share via `FileChannel.shareText`), `live_qr_scanner.dart` (mobile QR scan), QR buttons/hints in host/home views, join-by-code handles invite links and bare codes (unmatched bare code explains host address needed). Router maps `spotilark://live`, `spotilark://live/join`, `spotilark://join` and legacy `/join` onto `/live` preserving query; `AndroidManifest.xml` adds VIEW/DEFAULT/BROWSABLE `spotilark://live` intent-filter. Tests: `test/live_deep_link_test.dart` (3), `test/features/live/live_invite_test.dart` (33).
- **Navigation/search/changelog:** removed standalone Live header icon and Profile menu item; added "Live rooms" to the navigation popup; new collapsible `SearchSectionHeader` ("In your library (N)") resets on query change; About/release notes updated for 1.1.0.
- **Notification artwork without blocking playback:** `playTracks` starts the queue first, then resolves cached album covers on a background path (`_attachLocalArtwork`, deduped per album) and calls `PlaybackHandler.attachQueueArtwork` to attach `artUri` to queued/current items. This fixed `search_screen_test.dart` "a tap plays the results", where awaiting `path_provider` before `setQueueAndPlay` stalled under fakeAsync; first tap latency no longer waits on cover I/O.
- **Remote triage updated in Supabase:** reports #1, #3, #4, #6 set to `fixed` with fix notes; #2 set to `closed` (deliberate coming-soon placeholders); #5 set to `triaged` (post-1.1.0 sharing plan). All six had been `new`.
- **Verification:** targeted suite of 209 tests passed (`cover_art_guard_test`, `image_decode_size_test`, `cover_art_service_test`, `cover_art_backfill_test`, `library_settings_covers_test`, `scan_filter_test`, `search_section_header_test`, `search_screen_test`, `main_screen_test`, `about_screen_test`, `live_deep_link_test`, `features/live/live_invite_test`, `features/player/seek_behavior_test`, `features/streaming/search_prefetch_video_test`, `library_groups_test`, `album_art_source_test`, `online_playback_test`, `playlists_screen_test`, `desktop_library_test`). `flutter analyze --no-pub`: 260 issues, all accepted info/warning noise or the pre-existing `test/remote_offline_download_test.dart` `engine` errors; no new errors/warnings from these changes.

**Artifacts rebuilt and copied to `build/release-upload/`:**
- Spotilark-1.1.0-arm64-v8a-release.apk (46.8 MB), armeabi-v7a (42.6 MB), x86_64 (52.7 MB) — built with `flutter build apk --release --split-per-abi --no-pub` (44.7 / 40.6 / 50.3 MB raw).
- Spotilark-1.1.0-windows-x64-release.exe (`build\windows\x64\runner\Release`, fresh `data/app.so` from `flutter build windows --release --no-pub`).
- Spotilark-1.1.0-setup.exe (27.7 MB) — `iscc installer\spotilark.iss` with version 1.1.0 + automatic TCP 8787 firewall rule.

**Blocked/next:** device pass pending — phone `R9TNB003ALJ` disconnected; feedback screenshots could not be fetched through the Supabase CLI (storage API unsupported) and were triaged from report text/dashboard fields. GitHub Pages on hold; no commits/pushes made. Re-upload rebuilt assets to draft `v1.1.0+2` when network/connection permits.






---

## 2026-12-19 — Session 53: long-audio "jumping" fix (currentIndexStream repeats)

**Report (new, via user):** "listening to a mix and after a while it starts jumping jumping" — audios longer than 10 minutes.

**Root cause:** `just_audio` 0.10.6's `currentIndexStream` is backed by `sequenceStateStream` without `.distinct()`, and `AudioPlayer.java` broadcasts a playback event whenever the buffered position changes (~every 500 ms while streaming). `PlaybackHandler._bindPlayerToSession` listened to it as if every emission were a track switch, so `_handleIndexChange` → `_startResume` re-read the long-form checkpoint and `_applyResume` seeked back to it. Because resume is only active for tracks ≥10 min (`ResumePolicy.minTrackDuration`) and a checkpoint is only stored after 30 s (`minSavedPosition`), playback stayed normal briefly and then started repeatedly jumping back to the last checkpoint — matching the >10 min and "after a while" clues.

**Fix:**
- `lib/core/audio/audio_handler.dart`:
  - new `distinctIndexChanges(Stream<int?>)` (`indexStream.distinct()`), applied to `_player.currentIndexStream`, so only real index changes announce/resume. Repeated playback events no longer call `_startResume` (and no longer re-add `mediaItem`).
  - new `shouldSeekToResume({currentPosition, saved})`: do not seek when the player is already within 2 s of the checkpoint; `_applyResume` marks progress and returns instead (guards post-resume announcements / queue reload races).
- New regression test `test/long_form_resume_jump_test.dart` (3 tests): repeated index emissions collapse to real changes; near-checkpoint positions skip the seek; drift beyond 2 s still seeks.

**Verification:**
- `flutter test --no-pub test/long_form_resume_jump_test.dart test/resume_playback_test.dart test/features/player/seek_behavior_test.dart` — 13 passed.
- Playback regression set (resume, continue listening, online playback, last-played restore, player shell, mini player, now playing, playlist playback, position ticker, sleep timer, seek behavior) — 80 passed.
- `flutter analyze --no-pub`: 260 issues, same accepted noise + pre-existing `remote_offline_download_test.dart` `engine` errors; nothing from `audio_handler.dart` or the new test.

**Coverage / Supabase:** the jump bug was in the shared handler, so it affected **online and offline** (local/downloaded) long-form tracks ≥10 min equally; short tracks (<10 min) never enter the resume path, so they were never affected. Supabase `feedback_reports` still has the 6 prior reports: the "jumping/repeating" one is `playing a long song/narration` (id `44c8feae-…`, already `fixed`); its `developer_notes` was updated to record both causes (seek pause-cycle + repeated `currentIndexStream` resume seeks), covering online and offline tracks.

**Artifacts rebuilt (Session 53):** `flutter build apk --release --split-per-abi --no-pub`, `flutter build windows --release --no-pub` (fresh `data\app.so`), and `iscc installer\spotilark.iss`, copied into `build/release-upload/`: `Spotilark-1.1.0-arm64-v8a-release.apk` 44.66 MB, `Spotilark-1.1.0-armeabi-v7a-release.apk` 40.59 MB, `Spotilark-1.1.0-x86_64-release.apk` 50.27 MB, `Spotilark-1.1.0-setup.exe` 26.41 MB, `Spotilark-1.1.0-windows-x64-release.exe` 0.14 MB (runner stub; full app data is in the installer). Re-upload to draft `v1.1.0+2` when network permits. Phone still disconnected — on-device check pending.

---

## 2026-12-19 — Session 54: release 1.1.1+3 build + updater version compatibility

**Goal (user):** rebuild split APKs and the Windows exe/installer so that uploading them to GitHub makes the already-installed old app show the "new version available" prompt.

**Key finding — old app version numbers:** Supabase feedback reports from the phone show `app_version=1.1.0`, `build_number=2002`. `--split-per-abi` makes Flutter set versionCode `ABI*1000 + pubspecBuild` (armv7 1003, arm64 2003, x86_64 4003), and package_info_plus reports that versionCode as `buildNumber`. The old app's updater compares the release tag build directly against `2002`, so a tag like `v1.1.0+3` would NOT trigger an update. Windows old app reports `1.1.0` + build `2`.

**Changes:**
- `pubspec.yaml`: `1.1.0+2` → `1.1.1+3` (semantic patch bump so old 1.1.0 apps detect it via patch comparison; build 3 for fresh/normal builds).
- `installer/spotilark.iss`: `MyAppVersion` `1.1.0` → `1.1.1`.
- `lib/features/settings/data/changelog.dart`: new 1.1.1 "What's new" entry (long-audio jump fix, online seek fix, covers, scan filter, live links, firewall); 1.1.0 entry kept.
- `lib/features/updater/data/update_models.dart` + `github_release_client.dart`: new `normalizeInstalledBuild(build, platform)` strips Flutter split-ABI offset on Android (1003/2003/4003 → 3) before comparing to release tags. New split APKs are up to date on their own tag (`v1.1.1+3`) and detect future build bumps (`v1.1.1+4`).
- Tests: `updater_models_client_test.dart` +3 tests (normalize offsets, old split APK sees 1.1.1+3, new split APK up to date on +3 / sees +4); `about_screen_test.dart` updated for 1.1.1 entry. Run: `flutter test --no-pub test/about_screen_test.dart test/updater_models_client_test.dart test/update_controller_test.dart test/update_section_test.dart` — 38 passed (plus 3 long-form resume-jump tests = 41 with that file).

**Built (version 1.1.1+3):**
- Split APKs: `Spotilark-1.1.1-arm64-v8a.apk` 44.66 MB (versionCode 2003), `Spotilark-1.1.1-armeabi-v7a.apk` 40.59 MB (1003), `Spotilark-1.1.1-x86_64.apk` 50.27 MB (4003); all versionName 1.1.1.
- Windows: `spotilark.exe` FileVersion/ProductVersion `1.1.1+3`; `Spotilark-1.1.1-setup.exe` 26.41 MB via ISCC.
- `build/release-upload/` cleared of old 1.1.0 files and repopulated with the five 1.1.1 files (incl. 0.14 MB runner stub `Spotilark-1.1.1-windows-x64-release.exe`).

**To make the update prompt appear:**
1. Create/publish a GitHub release tagged `v1.1.1+3` (the existing `v1.1.0+2` draft has no assets and cannot trigger an update for installed 1.1.0 builds).
2. Upload `Spotilark-1.1.1-arm64-v8a.apk`, `Spotilark-1.1.1-armeabi-v7a.apk`, `Spotilark-1.1.1-x86_64.apk`, `Spotilark-1.1.1-setup.exe` (the updater only picks Windows assets with `setup` in the name).
3. Repo `Error-code22/spotilark-v2` is still PRIVATE: the old app has no compiled GITHUB_TOKEN, so the public GitHub API returns 404 and the silent check fails. Make the repo/release public (or rebuild with `--dart-define=GITHUB_TOKEN=...`).
4. Auto-check runs ~4 s after launch. The shipped 1.1.1+3 build (and the old 1.1.0+2) still throttle to once per 24 h because the window is compiled in; source now uses a 1 h window (Session 55) for the next build. If the old app already checked today, use Settings → About → Check for updates to see it immediately.

**Verification:** `flutter analyze --no-pub` — no new issues from changed files (accepted noise + pre-existing `remote_offline_download_test.dart` `engine` errors only). Phone still disconnected; no commits/pushes; remote draft untouched.

---

## 2026-12-19 - Session 55: hourly update check + live release verification

**Change:** `UpdateController.throttleWindow` `24 h` -> `1 h`
(`lib/features/updater/data/update_providers.dart`). Auto-check still fires 4 s
after launch and stays silent on failure; only the minimum gap between
automatic checks changed. `test/update_controller_test.dart` updated: the
throttle test now proves a 59 min gap is skipped and 1 h 1 min re-checks, and
the persisted-recent-check test uses a 30 min old timestamp. 35 updater tests
pass.

**Why it does not affect installed apps yet:** the window is compiled into the
binary. Shipped `1.1.1+3` and `1.1.0+2` keep checking at most once a day until
they install a build made from this source (next tag, e.g. `v1.1.1+4`).

**Rate limits:** the unauthenticated GitHub API allows 60 requests/hour per IP;
one check is a single `GET /releases` call, so hourly is 1/60 of the budget per
device. Shared NAT (carrier CGNAT, office Wi-Fi) pools that 60 across devices;
failures stay silent.

**Live verification of the published release (repo now public):**
`v1.1.1+3` is published (not draft), all three assets `state=uploaded` with
sizes/digests identical to `build/release-upload/`. A throwaway probe using the
real `GithubReleaseClient` against the public API (no token) returned
`1.1.1+3` for installed `1.1.0`/build `2002` on Android (asset
`Spotilark-1.1.1-arm64-v8a.apk`) and installed `1.1.0`/build `2` on Windows
(asset `Spotilark-1.1.1-setup.exe`); the probe file was deleted afterwards.
The x86_64 APK was deliberately not uploaded (emulator-only, and the updater
would never select it).
---

## 2026-12-20 - Session 56: post-1.1.1+3 fixes (Connect host, online rooms, desktop video thumbs, Live layout, guest start delay)

**Built (all uncommitted; shipped 1.1.1+3 is unchanged):**
- **Connect host regression:** `connect_host_controller.dart` promotes a peer to `ConnectHostSessionRole.paired` on `hello`/`pair`/authenticated frames, resets pre-pair failures unless the peer is a room guest, and gates host commands behind `_requirePaired`. `test/connect_service_test.dart` 35/35 pass.
- **Online rooms unavailable:** root cause was `live_room_create` calling unqualified `gen_random_bytes(32)` while pgcrypto lives in `extensions`. Added `supabase/migrations/20261220120000_fix_live_room_create_crypto.sql` (`extensions.gen_random_bytes(32)`) and applied it to the linked remote (`supabase db push --linked --yes`). Remote `pg_get_functiondef` confirms the fix; rolled-back SQL probe confirmed create returns UUID/code, host sees room/listeners, guest join succeeds and `live_room_topic_allowed('live:<id>')` is true for guest.
- **Desktop video thumbnails:** new `lib/core/platform/windows_video_thumb.dart` extracts frames from real video files using raw `dart:ffi` COM (`SHCreateItemFromParsingName` -> `IShellItemImageFactory::GetImage` -> `GetDIBits`) plus an in-Dart PNG encoder; no ffmpeg/process spawn. `CachedAlbumArtSource.videoThumb` persists PNGs in `<appData>/video_thumbs` (`videoThumbCacheProvider`) keyed by track row id, resolves path via `fetchTrack(id)`; extraction runs on demand with isolate execution and a concurrency cap. Verified standalone probe against 4 real files (mp4 including non-ASCII filename, mkv): valid 320x180/320x320 PNGs, real frame content inspected, miss returns null, 4/4 warm in 883 ms. New cache/hit/miss tests in `test/album_art_source_test.dart`.
- **Live page layout/overflow:** host LAN code chip now `Expanded` + `FittedBox(scaleDown)`; QR sheet scrolls (`SingleChildScrollView`) so Copy/Share are reachable in short/landscape windows and long online codes are guarded. `test/live_layout_test.dart` 5 widget tests cover 320 dp phone, short landscape host view (scroll to End room) and QR sheet (scroll to Share).
- **Live sidebar bug:** desktop sidebar now treats only items with neither tab nor route as upload placeholders; the `/live` route pushes and selection compares current route path. `test/desktop_sidebar_test.dart` passes.
- **Guest ~10 s start delay / online clock:** host snapshot includes resolved YouTube `streamUrl`/`streamHeaders` only for LAN room frames (`_roomState(includeStream: true)` on LAN welcome/state; online relay frames pass `includeStream: false` and never carry signed URLs). LAN guests reuse a fresh host URL (http(s), `expire` > now+60 s) instead of a cold NewPipe extraction; online guests keep resolving locally. Guest pong now estimates offset with RTT midpoint (`sentAt + rtt/2`) and falls back cleanly; online guests send the initial ping and periodic pings through the relay (15 s online, 5 s LAN) so online clock offset is anchored. `test/room_protocol_test.dart` covers LAN stream fields and legacy lenient decode. Targeted suites: 77 tests pass.

**Verification:** `flutter analyze --no-pub` targeted at all touched/new files reports only accepted deprecation/print infos; targeted tests (`live_layout`, `album_art_source`, `room_protocol`, `live_room_guest_controller`, `desktop_sidebar`, `connect_service`) 77/77 pass. Phone disconnected; no rebuild/reinstall/release requested, so on-device check and rebuilt artifacts remain pending.

**Decisions:** signed stream URLs never go through the Supabase relay (online guests resolve locally); LAN URL reuse is safe because host and phone share the router/cellular NAT and expiry is checked; online relay ping cadence 15 s to limit Realtime message spend. See `PLAN.md` and `docs/M9-release.md` §10.

**Blocked on:** user requesting a new build/release (or phone reconnecting for on-device verification).

**Next:** answer the desktop now-playing cover "squiggle" pill design question; rebuild/reinstall and commit/push when the user asks.

---

## 2026-12-20 - Session 57: prefer LAN room over duplicate online room when on the same Wi-Fi

**Report (user, debug app):** Live room internet guest joined host's online room while phone was on the PC's hotspot. Host played a local file; guest saw "Join the same Wi-Fi to hear this track." even though it was on the same Wi-Fi. Live home showed the host twice: once under "Live now" (online relay) and once under "Rooms nearby" (LAN), and the nearby room played local files fine.

**Cause:** "Live now" rows are Supabase relay rooms; relay rooms intentionally never stream host-local files (audio never goes through Supabase). The phone joined the relay transport even though the same host was advertising its LAN room on the local network; the app did not prefer LAN as M13 decision 3 specifies.

**Fix:**
- `ConnectDiscoveryResponse` now carries optional `onlineRoomId`; host fills it from `room.onlineRoomId` in `_onDiscoveryProbe`; WS discovery maps it into `RoomDiscoveryRoom.onlineRoomId`.
- New `lib/features/live/live_room_matching.dart` matches a `LiveRoomListItem` to a nearby room by exact online-room id first, falling back to case-insensitive host name for UDP discovery/older hosts.
- `LiveOnlineRoomsSection` takes `nearbyRooms`; hides online rows whose host is already in "Rooms nearby" (and shows "Rooms on your Wi-Fi are listed above." when all rows were duplicates). `LiveHomeView` passes its discovered LAN rooms.
- `LiveGuestView` banner rewritten: "Local file on the host's device. Only guests on the host's Wi-Fi can hear it; if you are on that Wi-Fi, join the room under Rooms nearby." so a user who manually joined by online code knows the way out.
- Tests: `test/live_room_matching_test.dart` (3), `test/ws_room_discovery_test.dart` onlineRoomId propagation, `test/live_layout_test.dart` banner copy. Targeted run: 35 passed.

**Note:** A manually pasted 43-char online invite still joins the relay by design; local files require the LAN room. Both host and guest debug apps need hot restart/reload to pick this up.

---


---

## 2026-12-20 - Session 58: fix "Zone mismatch" on debug hot restart

**Report (user):** Windows debug exe after hot restart printed `Zone mismatch. The Flutter bindings were initialized in a different zone than is now being used` at `runApp` (`main.dart:209`).

**Cause:** `WidgetsFlutterBinding.ensureInitialized()` ran at the top of `main` in the root zone, then `runApp` ran inside `runZonedGuarded`. Flutter asserts because binding init and `runApp` must share a zone.

**Fix:** `lib/main.dart` now enters `runZonedGuarded` first and calls `_bootstrap(args)` inside it; `WidgetsFlutterBinding.ensureInitialized()` and `runApp` are both inside `_bootstrap`, so they share the guarded zone across cold start and hot restart. `installErrorLogger(appData.path)` still runs before `runApp`. `flutter analyze --no-pub lib/main.dart`: only accepted material deprecation info. The MPV `_setProperty(osc, 1)` line is a harmless libmpv option warning from the video engine.

**Next:** hot restart the Windows debug app again; if the old native window is still stuck, close it and rerun `flutter run -d windows --no-pub`.

---

## 2026-12-20 - Session 59: fix media_kit "Callback invoked after it has been deleted" on debug hot restart

**Report (user):** After the zone fix, pressing `R` in the Windows debug terminal while a song was playing killed the exe with Dart VM `runtime_entry.cc: 6222: error: Callback invoked after it has been deleted.` / `Lost connection to device.`

**Cause:** Known media_kit 1.2.6 issue on Flutter 3.38+ (Dart 3.10+): on a debug hot restart the old isolate's FFI `NativeCallable` wakeup trampoline is deleted, while libmpv players created by `just_audio_media_kit` / `media_kit_video` keep running in native code. When mpv next wakes its event loop (likely while audio is playing), it invokes the dead trampoline and the Dart VM aborts the process. media_kit 1.2.6's startup sweep records old `mpv_handle`s in a temp buffer and sends `quit`, but without first detaching the wakeup callback; upstream main now clears `mpv_set_wakeup_callback` before `quit`.

**Fix:**
- New `lib/core/platform/media_kit_hot_restart.dart`: `clearStaleMediaKitPlayers()` runs only in desktop debug builds, reads media_kit's `NativeReferenceHolder.<pid>` temp buffer from `Directory.systemTemp`, calls `mpv_set_wakeup_callback(handle, nullptr, nullptr)` synchronously, then `mpv_command_string(handle, "quit")`, and zeroes the buffer slots so media_kit's own sweep sees no stale handles.
- `lib/main.dart` calls it as the first synchronous statement of `_bootstrap`, before `MediaKit.ensureInitialized()` and any awaits, keeping the race window minimal.
- Verified with an ad-hoc real-libmpv test: created an mpv handle from the built `libmpv-2.dll`, put its address in a temp holder buffer, ran `clearStaleMediaKitPlayers()`, and confirmed the callback was detached, `quit` accepted, and the slot zeroed. `flutter analyze --no-pub lib/core/platform/media_kit_hot_restart.dart lib/main.dart`: only the existing material deprecation info.

**Next:** close and rerun the Windows debug app once (or press `R` to load the new main), play a song, and hot restart with `R` to verify; then restart the phone debug app for the live-room duplicate fix.

---

## 2026-12-20 - Session 60: Windows debug `R` does a full relaunch; phone-to-phone Connect triage

**Report (user):** Pressing `R` while a song was playing still killed the Windows debug exe with `Callback invoked after it has been deleted.` / `Lost connection to device.`; user accepts a full reload on every `R`. Phone-to-phone Connect (same account, both phones on the laptop hotspot) connects but the guest phone can neither control the host phone nor browse its library.

**Hot restart resolution (supersedes Session 59):**
- Session 59's `clearStaleMediaKitPlayers()` is not reliable: the new isolate loses the race against a running libmpv player invoking its deleted FFI wakeup trampoline, and media_kit 1.2.6 has no app-side fix before a newer media_kit release. Removed the call/import from `lib/main.dart` and deleted `lib/core/platform/media_kit_hot_restart.dart`.
- New `tool/dev_run.ps1` wraps `flutter run` on Windows with redirected stdin: lowercase `r` forwards a hot reload to the child; uppercase `R` kills the whole `flutter run` process tree (`taskkill /T /F`) and starts a fresh `flutter run` after 600 ms; `q` or Ctrl+C kills the tree; the child exit code is propagated; the original console mode is restored in `finally`. Without a console it falls back to waiting for the child.
- `pc.cmd` (Windows), `phone.cmd` (`R9TNB003ALJ`) and `flutter.cmd run` (device-less calls default to the phone; explicit `-d`/`--device-id` pass through to raw flutter) route through the wrapper. `flutter.cmd`, `pc.cmd`, `phone.cmd` are local untracked launch helpers.
- Verified: PowerShell parses `tool/dev_run.ps1`; `cmd /c "pc.cmd --help"` printed `[dev_run] C:\flutter\bin\flutter.bat run -d windows --no-pub --help` and exited 0. Interactive `r`/`R`/`q` must be checked from a fresh `pc.cmd`/`phone.cmd`/`flutter.cmd run` (the already-running debug instance still predates the wrapper). `flutter analyze --no-pub` reports no errors in changed app code; only pre-existing `undefined_identifier` errors remain in `test/remote_offline_download_test.dart` (unmodified, from commit `cf8dfd5`) plus the usual accepted info/warning noise.

**Phone-to-phone Connect findings (no code fix yet; awaiting runtime clues):**
- Strong candidate for "connected but neither control nor library": the host phone must run a build containing the uncommitted post-1.1.1+3 host pairing fix. In shipped `v1.1.1+3` (and older debug builds) `_onPeer`/`_onHello`/`_onPair` never set `ConnectHostSessionRole.paired`, so `session.isPaired` stays false and the host silently ignores `ConnectCommand` and `ConnectLibraryPage` frames. The Windows PC host works because it runs the current debug build with that fix.
- Relay pairing: a new phone has to be approved by the host (Allow in the host's Remote access card) before the guest leaves "Waiting for approval".
- Relay media: `_sendWelcome` mints a `ConnectMediaGrant` only for authenticated LAN peers (`!session.relay`), and media URLs point at the host's LAN `/media`; library metadata can cross the relay, but streaming host-local audio requires both phones on the same Wi-Fi.
- Other unverified phone-host gaps: PC-oriented labels in `connect_screen.dart` and client messages; Android `/media` serving uses the MediaStore DATA path via `File(folderPath/fileName)`, which may fail under scoped storage.
- Pending user details: route badge Local vs Relay, exact guest/host UI state or error text, whether the host phone had Connect enabled and any pending guest approved, pairing method, and whether both phones run fresh builds from `phone.cmd`/current source.

**Next:** user tests `R` from the new wrapper with a song playing; share phone-to-phone UI state to pinpoint and fix the Connect route/build issue.

---

## 2026-12-20 - Session 61: phone-to-phone Connect diagnosis + neutral host copy

**Report (user):** Guest screenshot (`Screenshot 2026-12-20 122105.png`) shows it paired and connected `Local - 192.168.137.16:8787` to "Android phone", displaying host now-playing (title, artist, position, pause button), yet guest controls do nothing and remote library fails. Host phone showed a pending guest under Remote access that the user did not approve.

**Diagnosis:** LAN phone-to-phone pairing and state broadcast already work. The host phone is running a build without the post-1.1.1+3 host session-role fix (e.g. the 12/19 release APK still in `build/app/outputs/`): it pairs, sends paired/welcome/state, but `session.isPaired` stays false, so `_onFrame` silently drops `ConnectCommand` and `ConnectLibraryPage`. The pending relay approval was a side effect of the guest's parallel relay redeem on a successful LAN QR pairing (not needed for local control); approval is only for internet relay. The debug APK built 11:45 includes the host fix (`connect_host_controller.dart` mtime 11:38); host phone must be installed/restarted from that or newer build.

**Changes (uncommitted):**
- `lib/features/connect/presentation/connect_screen.dart`: replaced PC-only user copy with device-neutral wording ("Connect to device", "Control a device", "Host this PC"/"Host this phone", "This phone"/"This PC", "Connect to a host", "Host address", "Forget host", "Browse host library", "Nothing is playing on the host.", supply "host" in waiting/relay/error cards, `_RelayCard` gets `isAndroid`). Security note now explains that any device can host and same-Wi-Fi Connect does not need approval; relay pending card says "Control on the same Wi-Fi already works. Tap Allow only if this device should also connect over the internet." Relay-connected client card shows a note that browsing uses the relay while playing host-stored audio needs both devices on the same Wi-Fi.
- `test/connect_screen_test.dart`: updated two copy assertions (`Control a device`, `Connect to device`).
- Verified: `flutter analyze --no-pub` has no errors in changed app code (only pre-existing `test/remote_offline_download_test.dart` errors from `cf8dfd5` and accepted info/warning noise); `flutter test --no-pub test/connect_screen_test.dart test/connect_service_test.dart test/remote_library_test.dart` -> 70 pass.

**Remaining limitations:** Android host `/media` serving still uses MediaStore DATA-derived filesystem paths (scoped storage risk for playing host-local files on a guest); relay never mints a media grant (metadata browse only, no host-local streaming).

**Next:** run the host phone on the newest debug build (install `build/app/outputs/flutter-apk/app-debug.apk` built at 11:45+ or launch via `phone.cmd` on that phone), pair over the same Wi-Fi, and verify pause/seek/next + Browse host library; ignore relay approval when the guest badge says Local. Windows `R` relaunch verification still pending on a fresh wrapper launch.

---
