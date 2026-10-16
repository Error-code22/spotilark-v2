# SPOTILARK — Project Plan

> ### 🔒 IMMUTABILITY RULE
> **This file is NEVER deleted and NEVER rewritten from scratch.**
> Decisions are **superseded, not erased** — when a decision changes, strike the old line with `~~`,
> add a `> **SUPERSEDED (date):**` note, then write the new decision below it, with a reason.
> Append new sections at the bottom. History is the point.
> Companion log: **`PROGRESS.md`** (append-only — ADD, never delete).

---

## 1. What Spotilark is

**A local-first media player that also happens to be able to reach the cloud.**

Hybrid music + video player, inspired by **Lark Player** (offline craft, motion design) and
**Spotify** (library model, playlists, discovery). It works instantly and fully offline; when signed
in it can additionally sync, upload, and stream.

| It is | It is not |
|---|---|
| Offline-first player (local files scan → library → play) | Not a streaming service clone |
| A video player (MKV/MP4/AVI via libmpv) | Not a YouTube frontend |
| A lyrics machine (synced LRC, seek-on-tap) | Not a karaoke app |
| A wired EQ (real audio effect, not decoration) | Not an audio editor (yet) |
| Cloud-capable (Supabase) when wanted | Not cloud-dependent |

**The feeling to reproduce:** *open app → music is already there → tap → it plays. No spinner, no
network wait.* That is the Lark Player feeling. Everything below serves it.

**Tagline:** `spotilark — your library, everywhere, instantly.`

---

## 2. 🔒 Foundation decisions (LOCKED 2026-10-16)

These are the load-bearing choices. Changing any of them means re-planning, not patching.

### 2.1 Storage model — **LOCAL-FIRST, cloud is a sync layer (not optional, later)**

| | |
|---|---|
| **Source of truth** | On-device SQLite database. Every screen reads from it. |
| **Cloud role** | Background sync when signed in. The UI never waits on the network. |
| **Offline** | 100% functional. No screen requires a connection. |
| **Future hook** | Architecture leaves room for a **Spotify library importer** (if/when a public scraper API appears). Importer = a *writer into the local DB*, exactly like the scanner. |

Rejected:
- ~~Cloud-first (old Spotilark)~~ — UI waited on network; this was the #1 cause of it feeling slow.
- ~~Local-only / no cloud~~ — user explicitly wants options kept open for a future Spotify importer.

**Rule:** if any feature needs the network to *display*, it is designed wrong. Fetch in background,
write to local DB, notify UI.

### 2.2 Backend — **Supabase + Railway, kept as-is**

Already built and working. Zero backend rewrite in v1. Backend is not on the critical path.

| Piece | Status |
|---|---|
| Supabase (auth, Postgres, storage) | kept, untouched |
| Supabase edge functions (`cloudinary-sign`, `telegram-notify`, `youtube-search`) | kept, unused in v1 |
| Railway `server.py` (yt-dlp proxy) | kept, unused in v1 |
| Tables already in schema: `tracks`, `playlists`, `playlist_songs`, `profiles`, `devices`, `play_events`, `feedback`, `connect_secrets`, `liked_songs` | kept for v2 |

### 2.3 Playback engines — **one music engine, one video engine**

The old app shipped **two audio engines** (`just_audio` *and* `media_kit`), both imported, both
initialising. That is explicitly forbidden here.

| Role | Engine | Why |
|---|---|---|
| **Music / audio** | `just_audio` + `audio_service` + `audio_session` | Battle-tested on Android/iOS/Windows/Linux/Web. `audio_service` gives lock-screen + notification controls + Android Auto. Exposes the **audio session id** — which is exactly what the EQ needs. |
| **Video** | `media_kit` (+ `media_kit_libs_video`) | libmpv backend = best format coverage (MKV/AVI/FLV/codec zoo). Supports Android/iOS/Windows/Linux **and Web via WASM**. |

**Cross-platform reality (honest matrix):**

| Platform | Music (`just_audio`) | Video (`media_kit`) | Notification/lock screen |
|---|---|---|---|
| Android | ✅ ExoPlayer | ✅ | ✅ `audio_service` |
| Windows | ✅ Media Foundation | ✅ | 🟡 partial |
| Linux | ✅ | ✅ | 🟡 partial |
| iOS/macOS | ✅ AVPlayer | ✅ | ✅ |
| **Web** | ✅ HTML5 audio | ✅ (WASM) | ❌ not applicable |

`just_audio_background` is **banned** — it fights `audio_service` over the MediaSession and is a
known source of duplicated notifications. `audio_service` owns the session.

### 2.4 State management — **Riverpod** (chosen for you)

*What this means in plain words:* when a song's position updates 4× a second, the old app told the
**whole screen** to rebuild, 151 different ways. Riverpod lets each tiny piece of the screen subscribe
to only the one value it needs — so the progress bar moves and literally nothing else redraws.
That single change is most of the "why does this feel janky" answer.

- `flutter_riverpod` + `riverpod_annotation` (codegen for boilerplate-free providers)
- **No** `provider`, **no** `ChangeNotifier` for app state (allowed only for a lone controller)
- Position/duration streams go through `StreamProvider`, never `notifyListeners()`

### 2.5 Navigation — **go_router** (declarative, deep-linkable)

Matches Lark's URI scheme (`larkplayer://...`) so deep links map 1:1. Route table lives in one file.

### 2.6 Platforms — **Android first, desktop second, web later**

1. **Android** — primary target, tested live on the real phone over ADB (`Samsung SM-A207F`)
2. **Windows (+ Linux)** — second
3. **Web** — later; both engines already support it, so nothing needs re-architecting

### 2.7 Language / toolchain

| | |
|---|---|
| Language | **Dart 3** (null-safe, records, patterns) |
| Framework | **Flutter ≥ 3.38** |
| Min Android | API 24 (7.0) — matches Lark's `minSdk` |
| Lints | `flutter_lints` + `very_good_analysis` |
| Format | `dart format`, CI-enforced |
| Platform code | Kotlin only where unavoidable (EQ platform channel). **No Swift/ObjC until iOS is a target.** |

### 2.8 The EQ decision (the honest one)

EQ is the hardest v1 item because it genuinely cannot be done in pure Dart. Plan:

| Platform | Mechanism | v1 status |
|---|---|---|
| Android | `android.media.audiofx.Equalizer` + `BassBoost` + `Virtualizer` bound to `just_audio`'s audio session id, via a **Kotlin platform channel** | **IN v1** — primary target |
| iOS | `AVAudioEngine` + `AVAudioUnitEQ` (same channel shape) | designed, IN v2 |
| Desktop | libmpv `--af(equalizer=…)` / `firequalizer` filter chain | designed, IN v2 |
| Web | Web Audio `BiquadFilterNode` chain | designed, IN v3 |

**v1 ships a real, wired, working EQ on Android.** Other platforms get the *UI* + a documented
fallback ("EQ unavailable on this platform"), never a fake slider that does nothing — that was the
old app's worst sin.

### 2.9 Deliberately excluded from v1

| Excluded | Why | When |
|---|---|---|
| Connect protocol (~4,400 lines custom RPC/sync) | Huge, self-contained, discuss separately | v2 — **to be designed together** |
| Friends / social / badges / mood tags | Were mock data; no value until real | v2 |
| Cloud upload / profiles / auth UI | Backend ready, app doesn't need it yet | v2 |
| YouTube search + playback | Needs Railway proxy; not offline | v2 |
| Audio editor (trim/fade/merge) | New major feature, not parity | v3 |
| iOS | No target device yet | after Android is solid |

---

## 3. Architecture

```
lib/
├── main.dart                     bootstrap, ProviderScope, theme, router
├── core/
│   ├── theme/                    app theme, ThemeExtension, accent system
│   ├── router/                   go_router route table (one file)
│   ├── db/                       SQLite (drift) schema + migrations
│   ├── audio/                    AudioEngine abstraction
│   │   ├── audio_engine.dart     interface (play/pause/seek/next/eq/position streams)
│   │   ├── just_audio_engine.dart
│   │   └── audio_handler.dart    audio_service background handler
│   ├── eq/                       EQ: state, presets, platform channel
│   └── platform/                 MethodChannel wrappers (Kotlin side in android/)
├── features/
│   ├── library/                  scan → DB → tabs (songs/videos/folders/artists/albums)
│   ├── player/                   full player + minibar + queue + lyrics + eq pages
│   ├── playlists/                create/rename/reorder/smart playlists
│   ├── video/                    media_kit video player
│   ├── lyrics/                   LRC parse + sync + seek-on-tap
│   ├── settings/                 settings + theme + language
│   └── search/                   local search across library
└── shared/
    ├── widgets/                  reusable (song tile, cover, minibar, sheet)
    └── models/                   Track, Playlist, Album, Artist, Folder
```

**Non-negotiable architecture rules**

1. **Screens never touch the database or the network directly** — they read providers.
2. **Providers never contain widget code.**
3. **Every list is a `ListView.builder` / `CustomScrollView`.** No eager `ListView()` on data.
4. **No file over 400 lines.** If it grows, it splits. (The old `home_screen.dart` hit 2,560.)
5. **One audio engine only.** Adding a second is a review-blocking change.
6. **Accent colour is a runtime value**, never a hard-coded hex. (Lark lesson: theme picker swaps it.)
7. **Anything network-bound must render from local data first.**

---

## 4. Feature scope

### 4.1 v1 — "Offline core" (ship this)

| # | Feature | Notes |
|---|---|---|
| 1 | **Library scan** | MediaStore scan → SQLite. Folders, hidden-file handling, rescan |
| 2 | **6-tab library** | Videos · Songs · Playlists · Folders · Artists · Albums — **top chip tabs + pager** (not bottom nav), matching Lark |
| 3 | **Playback** | play/pause/next/prev/seek, queue, shuffle, repeat (3-state cycle) |
| 4 | **Minibar → full player** | the Lark MotionLayout state machine, rebuilt as one `AnimationController` |
| 5 | **Playlists** | create, add/remove, reorder (drag), smart (Liked / Recently played) |
| 6 | **Synced lyrics (LRC)** | parse, auto-scroll, tap-to-seek, offset nudge (±) |
| 7 | **EQ — wired** | Android audiofx: bands + preamp + BassBoost + Virtualizer + presets |
| 8 | **Video playback** | inline + fullscreen + landscape, via media_kit |
| 9 | **Local search** | across title/artist/album/folder |
| 10 | **Settings** | theme (incl. accent picker), language, sort, sleep timer |
| 11 | **Sleep timer** | with the Lark bottom-sheet picker |
| 12 | **Sort + density** | sort sheet + small/medium/big row density, persisted |
| 13 | **Lock screen / notification** | audio_service media session |
| 14 | **Multi-select** | long-press → select mode → bottom action bar |

### 4.2 v2 — "Connected"
Cloud sync (Supabase) · auth + profiles · uploads · YouTube (Railway proxy) · **Connect protocol (to be designed)** · friends/badges (only if they become real)

### 4.3 v3 — "Extras"
Audio editor · iOS · Web · waveform scrubber · M3U export · duplicate finder

---

## 5. Build order — milestones

Each milestone is **demoable on your phone**. Watch them land one by one.

| # | Milestone | You will see |
|---|---|---|
| **M0** | Foundation | Project builds, boots on phone, shows a placeholder screen. Theme + router + DB skeleton alive |
| **M1** | Library | Real songs appear in a scrolling list, from your device |
| **M2** | Playback | Tap a song → it plays. Audio only, no fancy UI |
| **M3** | Minibar + full player | The Lark motion expand/collapse. Transport, seek, queue |
| **M4** | Tabs complete | Videos / Folders / Artists / Albums all populated + sort + density |
| **M5** | Lyrics | LRC overlay on the player, scrolling in time |
| **M6** | EQ | Real EQ on Android, wired, with presets |
| **M7** | Video | Video playback, fullscreen, landscape |
| **M8** | Settings + polish | Theme picker, sleep timer, multi-select, notification |
| **M9** | v1 ship | Signed APK, tested, documented |

---

## 6. Reference material (already extracted)

| What | Where |
|---|---|
| **Lark Player teardown** (architecture) | `C:\src\LarkPlayer-Rebuild\docs\Teardown.md` |
| **Lark screen spec** — 20 screens + 6 appendices | `C:\src\LarkPlayer-Rebuild\docs\Screen-Spec.md` |
| **Lark motion scene** — 11 states / 8 transitions, exact curves | `C:\src\LarkPlayer-Rebuild\analysis\motion_scene_resolved.txt` |
| **Lark assets** — 292 raster, 2 fonts, 10 Lottie | `C:\src\LarkPlayer-Rebuild\assets\` |
| **Lark palette** — two-layer colour system | `C:\src\LarkPlayer-Rebuild\analysis\palette.json` |
| **Live device verification** | `C:\src\LarkPlayer-Rebuild\evidence\LIVE-VERIFICATION.md` |
| **Old Spotilark source** (reference only, do not import) | `C:\src\spotilark-app\` |
| Old comparison docs | `C:\src\WEB_VS_APP_COMPARISON.md`, `C:\src\PLAYER_COMPARISON.md` |

**Rule for reuse:** read the old code for *what it did*, never copy *how it did it*. Lark's spec is
the design source of truth; the old Spotilark is the feature-memory source of truth.

---

## 7. Working agreements

1. **Never delete `PLAN.md` or `PROGRESS.md`.** Append / supersede only.
2. **`PROGRESS.md` is append-only.** ADD, never DELETE. Even mistakes stay, marked `~~struck~~`.
3. Every session ends by appending to `PROGRESS.md`: what was built, what's next, anything learned.
4. Decisions get a date. Dated decisions can be superseded; undated ones are noise.
5. If unsure whether something is in scope → **it isn't**. Ask first.
6. Test on the real phone over ADB, not on an emulator, whenever Android behaviour matters.
7. Prefer a smaller shippable thing over a bigger broken thing.

---

*Created 2026-10-16. Supersessions are appended with dates; nothing here is removed.*
