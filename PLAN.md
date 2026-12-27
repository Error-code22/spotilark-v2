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
| Windows | ✅ media_kit backend | ✅ | 🟡 partial |
| Linux | ✅ media_kit backend | ✅ | 🟡 partial |
| iOS/macOS | ✅ AVPlayer | ✅ | ✅ |
| **Web** | ✅ HTML5 audio | ✅ (WASM) | ❌ not applicable |

`just_audio_background` is **banned** — it fights `audio_service` over the MediaSession and is a
known source of duplicated notifications. `audio_service` owns the session.

> **Desktop backend (Session 27).** `just_audio` itself ships **no** Windows/Linux
> implementation — the matrix above used to be optimistic. `just_audio_media_kit`
> plugs **media_kit** (the very same libmpv the video engine already loads) into
> `just_audio` on desktop, so there is still **ONE music engine** and **no extra
> native binaries** to ship. `JustAudioMediaKit.ensureInitialized()` runs on
> Windows/Linux in `main()`; Android keeps ExoPlayer.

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

#### The local library on every platform (Session 27)

The library scanner is a seam (`LibraryScanner`), not a platform branch:

| Platform | Scanner | Ids | Playback source | Cover art |
|---|---|---|---|---|
| Android | `MediaStoreLibraryScanner` (Kotlin platform channel) | MediaStore `_ID` | `content://media/external/audio/media/<id>` | MediaStore, by album id |
| Windows / Linux | `FileSystemLibraryScanner` (pure Dart) | path hash (FNV-1a, 53-bit) | `file://<folder>/<name>` | app-data cache, written while scanning |
| Web | not a target in v1 | — | — | — |

- The desktop scanner walks the platform's default music folder plus the
  folders the user adds in **Settings → Library → Music folders**
  (persisted in `app_settings` under `settings.library.scanRoots`).
- Tags are read in **pure Dart** (`audio_metadata.dart`): ID3v2, MP4 `ilst`,
  FLAC and Ogg/Opus containers, with a file-name fallback for anything odd.
- Spotilark **never writes into the user's music folders** — the cover cache
  lives in the app's data directory.
- Tag **editing** stays Android-only (MediaStore is the only place where a
  write-back exists). On desktop the editor says so instead of pretending.
- With no folder configured the library shows **"No music folders"** — an
  honest state, not the red "Scan failed" card.

### 2.7 Language / toolchain

| | |
|---|---|
| Language | **Dart 3** (null-safe, records, patterns) |
| Framework | **Flutter ≥ 3.38** (installed: **3.44.0** stable, Dart 3.12) |
| **App ID (permanent)** | **`com.spotilark.app`** — decided 2026-10-17. Old project used `com.spotilark.spotilark_app` (auto-generated junk), so this project takes the clean ID. Distinct from the old app ⇒ both install side-by-side on the phone. |
| **Display name** | **Spotilark** |
| Min Android | **API 24 (Android 7.0)** — this is Flutter 3.38's hard engine floor, not a choice |
| Signing (v1) | **Debug keys** for now. Release keystore created at M9 - nothing is lost by deferring. **M9 (Session 24): the release signing config + arm64 `abiFilters` are in `android/app/build.gradle.kts`; the keystore itself is created by the user (docs/M9-release.md). Superseded 2026-12-18 (Session 50): arm64 `abiFilters` was removed because Android's Gradle plugin rejects it together with `--split-per-abi`; release APKs are now built per-ABI with `flutter build apk --release --split-per-abi`** |

> **Android 4.x is impossible with Flutter.** The 3.38 engine's minimum is API 24; older Flutters
> bottom out at API 21. There is no `build.gradle` workaround — the engine binary has no code for
> those versions. See §4.4 for how the old Android 4.0 tablet is handled instead.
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
| 6b | **AI lyrics sync (optional, BYOK)** | Groq Whisper transcription + word-level alignment (§4.1b). Degrades gracefully to plain LRC lookup when no key. **Superseded 2026-10-17 (user decision): port scheduled for M8 / v1.1 — M5 shipped offline LRC only; the local `lyrics` SQLite table + resolver are already in place for it** |
| 7 | **EQ — wired** | Android audiofx: bands + preamp + BassBoost + Virtualizer + presets |
| 8 | **Video playback** | inline + fullscreen + landscape, via media_kit |
| 9 | **Local search** | across title/artist/album/folder |
| 10 | **Settings** | theme (incl. accent picker), language, sort, sleep timer |
| 11 | **Sleep timer** | with the Lark bottom-sheet picker |
| 12 | **Sort + density** | sort sheet + small/medium/big row density, persisted |
| 13 | **Lock screen / notification** | audio_service media session |
| 14 | **Multi-select** | long-press → select mode → bottom action bar |

### 4.1b AI lyrics sync — the overlooked differentiator (port from old Spotilark)

Found in `spotilark-app\lib\services\groq_lyrics_service.dart` + `library_ai_service.dart`.
**Genuinely clever, genuinely useful, and easy to forget it exists — so it's written down here.**

**What it does:** the app can *listen to the song* and build/repair its own synced lyrics, when no
good LRC exists anywhere.

| Mode | Mechanism | Output |
|---|---|---|
| **Variant A — "AI quick fix"** | Detect first vocal onset; compute a single offset = `firstVocal − firstLyricLine`; nudge existing LRC by it | One per-song nudge (seconds). Fast. Quality-gated by `anchorScore`. |
| **Variant B — "AI full sync"** | Resolve/cache the audio file (25 MB Groq cap), transcribe with **`whisper-large-v3`** (`verbose_json` → words + segments), then **word-level greedy alignment** against candidate lyric lines | A fresh, fully re-timed LRC cache. Quality-gated by line/word match rate. |
| **Library batch-fix** (`library_ai_service`) | Scans whole library for tracks missing cover art or lyrics; MusicBrainz for covers, LRCLIB/Genius for lyrics | Bulk repair, driven from a dashboard-style screen |

**Design constraints carried over (these were earned the hard way):**
- **BYOK** — user supplies their own Groq API key in Settings → Lyrics. No key ⇒ feature simply
  absent, lyrics still come from LRC/Genius/LRCLIB. **Never hard-code a key.**
- **Plain-English errors only** (`GroqSyncException`) — no raw HTTP dumps, never leak the key.
- **Quality gate before accepting** a full sync — a rejected transcription leaves the old lyrics
  intact rather than replacing good data with garbage.
- **Session-level transcript cache** — transcribing the same song twice in one session reuses the
  first result (Groq calls cost money and time).
- **Temp audio files are deleted by the caller** (`isTemp` flag on `GroqAudioSource`).
- **Model list is queried live** (`/v1/models`) with a pinned default fallback — Groq retires
  models often; don't hard-depend on one id.
- Streaming/YouTube tracks ⇒ unsupported, clean `GroqSyncException`.

**Why it matters for v1:** synced lyrics for rare/local tracks are otherwise *unobtainable* —
LRCLIB/Genius only cover published songs. This is the one feature with no equivalent in Lark Player.

**Constraints to carry forward:**
- It is **the one v1 feature that needs the network + a key** — everything else must work offline.
  Mark it clearly in the UI as an optional online enhancement.
- **25 MB Groq cap** ⇒ long tracks (DJ mixes, live recordings) can't be transcribed. Say so in the
  error, don't fail silently.
- Groq retires models often ⇒ query `/v1/models` live, pin a default, don't hard-depend.

---
### 4.2 v2 — "Connected"
Cloud sync (Supabase) · auth + profiles · uploads · YouTube (Railway proxy) · **Connect protocol (LAN control shipped; relay shipped)** · friends/badges (only if they become real)

**Identify** (added 2026-11-23) rides on Connect and is designed in full in
[`docs/M11-recognize-design.md`](docs/M11-recognize-design.md): the phone records
3–10 s, the paired PC runs user-installed `shazamio` on it, and the match comes
back as a card. Opt-in on both ends, LAN-only, never bundled, audio never stored.
Not part of v1. (Named *Identify*, not "Listen" — §4.1b already listens to the
song for lyrics.) **MVP shipped and on-device unverified:** helper, recognizer,
history, host gating/limits, Android capture, phone client, one-shot flow and
the Identify screen are in. "Play on PC" and "Open track" are deferred because
both need a host-side API that does not exist yet.

**Remote library** (added 2026-11-28) is the second Connect feature, designed in
[`docs/M12-remote-library.md`](docs/M12-remote-library.md): a paired device
browses and streams the other's local files over the LAN, with nothing copied and
no disk cache — the phone stays small, the PC keeps the 15,000 tracks. Control
stays on the Connect WebSocket; audio is HTTP `/media/` on the same port with
mandatory `Range`. Both directions, sequenced PC-host first. Not part of v1.
Partly built: browse, the host `/media/` route, grants and Android playback are
in; desktop playback, Save offline and the Android host role are not.

**Live rooms** (added 2026-12-17) is the third Connect feature, designed in
[`docs/M13-live-rooms.md`](docs/M13-live-rooms.md): open a room, share a
6-character code, friends join and hear the same song in sync on any device.
Control rides the existing Connect frames (LAN WebSocket or Supabase relay);
audio is never relayed through Supabase - online tracks are resolved and
streamed by each device itself, and a host's local files stream to same-Wi-Fi
guests through the existing `/media/` endpoint with room-scoped grants. Not
part of v1. **Planned, nothing built:** L1 LAN room core, L2 local files over
LAN + polish, L3 relay rooms for friends anywhere.

### 4.3 v3 — "Extras"
Audio editor · iOS · Web · waveform scrubber · M3U export · duplicate finder · **manual mood tags** (per-track mood/vibe/genre tags, filter tabs by mood, smart-playlist mood rules — manual tagging only; no auto audio analysis)

### 4.4 The old Android 4.4 tablet (API 19) → **remote control, not a player**

**DECIDED 2026-10-16.** User owns an old tablet intended as a table-side music controller.
**Confirmed version: Android 4.4 = API 19** (user said "4.0" earlier as courtesy; verified 4.4).

Flutter cannot run there (§2.7 floor = API 24; API 19 is 5 levels below — no workaround exists).
Therefore the tablet does **not** run Spotilark. It runs a **remote-control web page**:

```
📱 Phone (Android 7+)                        📼 Old tab (Android 4.4 / API 19, any browser)
   runs Spotilark, owns the audio      ←→       loads a small served page
   hosts the Connect endpoint                   = big remote: now playing, queue, transport
```

- The phone plays; the tablet controls. The tab is never a playback client.
- The remote page is deliberately **old-school plain HTML/CSS + ES5** — Android 4.4's WebView is
  Chromium 30: handles CSS transitions and flexbox, but **no ES6**. So: no SPA framework, no
  build step that emits modern JS. Use `XMLHttpRequest`, not `fetch`.
- **Networking constraint (found 2026-10-16):** Android 4.4 supports TLS 1.1/1.2 but they are
  **not enabled by default**, and modern servers (cloud hosts, Supabase) require TLS 1.2+ — so an
  **HTTPS** link to the phone will likely fail the handshake. **Serve the remote over plain HTTP on
  the local LAN** (phone hosts `http://<phone-ip>:<port>`), which sidesteps TLS entirely and is
  more private than sending audio control to the internet anyway. WebSocket **is** supported on
  Chromium 30, so a WS control channel is fine over that HTTP origin.
- This is the primary motivating use case for the **Connect protocol** (§2.9, v2). The Connect
  layer is designed from day one to expose this: transport, queue, now-playing, presence.
- **Superseded path (kept for the record):** if the tab were ever **5.0+** (API 21), a stripped
  second app instance becomes possible. It is API 19, so this path is closed as of 2026-10-16.

---

## 4b. Asset & identity policy (legal safety by default)

Design knowledge from Lark is used freely; Lark's *literal assets and identity* are not shipped.
Rationale: functional/utilitarian layout, structure, navigation and motion patterns are ideas and
methods — safe. Literal assets, logo, and name are protected expression/trademark — not safe.

| Layer | Source | Ship? |
|---|---|---|
| Layout structure, screen inventory, navigation, motion curves, interaction patterns, colour *system* (tonal ramps) | Lark spec | ✅ **Yes** — this is the point of the project |
| Icons, logo, artwork, fonts (`tiltwarp`, `roboto_medium_numbers`), Lottie JSONs, APK raster assets | Lark APK | ❌ **No — placeholders only.** Use Material Symbols / Google Fonts / own art |
| App name "Lark Player", its wordmark, unique copy strings | Lark | ❌ **No.** App is *Spotilark* |
| Existing Lark-derived files under `C:\src\LarkPlayer-Rebuild\assets\` | extracted | ⚠️ **Reference only — never copied into `spotilark/assets/`** |

**Rule:** every Lark-derived *asset* in the build is a clearly-marked placeholder the user owns.
Then publishing later = swap assets + name, with **no rewrite**.
Differentiation levers when wanted: **accent colour + icon set + name**.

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
| **M8** | Settings + polish | Theme picker, sleep timer, multi-select, notification - **Superseded 2026-10-20 (scope audit): phased as M8a-M8f (`docs/M8-polish-design.md`); M8a-M8f shipped (M8 complete, Session 23). Search, the battery-optimization prompt and the runtime POST_NOTIFICATIONS request - all promised for M8 here - were in none of the planned phases and were carried by M8f** |
| **M9** | v1 ship | Signed APK, tested, documented - **config shipped Session 24 (release signing + arm64 `abiFilters` + docs/M9-release.md); the user runs `flutter build apk --release` and the device verification pass. Session 26 adds post-v1 polish (animated playing wave, Circle/Squircle cover shape, rounded minibar, About page with real manifest version) - still Dart-only and included in the same build. Session 27 fixes the video route (the hidden PlayerShell unmounted the Navigator, dropping `/video`'s `extra` -> "No video selected") - Dart-only; rebuild before the device pass. Session 28 makes the video player open portrait first (Rotate chooses landscape, matching Lark's un-oriented activity) - Dart-only** |
| **M10** | Offline hardening | Post-v1: incremental scanning, queue/session restore, artwork cache and playback edge cases. **Not a v1 gate** - see §9. Start only after the signed v1 device pass; pull an item into M9 only if the device pass reproduces a real defect |
| **M11** | Identify (recognize) | Tap "Identify" on the phone → the paired PC identifies the song → result card. **MVP shipped, on-device unverified** - `docs/M11-recognize-design.md`: protocol, recorder, history, host gating/limits, Android capture, phone client, flow and screen are done. "Play on PC" and "Open track" are deferred pending host APIs. Depends on Connect being live |
| **M12** | Remote library | Browse and stream the PC's library on the phone over the LAN, no storage used. **Partly shipped** - `docs/M12-remote-library.md`: paged browse, `/media/` with `Range`, per-session token and Android playback done; desktop playback, Save offline and the Android host role open. Depends on Connect being live |
| **M13** | Live rooms | Open a room, share a 6-character code, friends join and hear the same song in sync on any device. **Planned** - `docs/M13-live-rooms.md`: L1 LAN room core (online tracks), L2 local files over LAN via `/media/`, L3 relay rooms for friends anywhere (online tracks only; local files need the same Wi-Fi). Depends on Connect and M12 `/media/` |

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
| **Old Spotilark AI_CONTEXT design notes** (Connect, Groq lyrics, account-connect) | `C:\src\spotilark\docs\old-design-notes\` |
| Old comparison docs | `C:\src\WEB_VS_APP_COMPARISON.md`, `C:\src\PLAYER_COMPARISON.md` |
| Last-good built APK (reference) | `C:\src\spotilark-app\_preserved_builds\Spotilark-last-good.apk` |

**Rule for reuse:** read the old code for *what it did*, never copy *how it did it*. Lark's spec is
the design source of truth; the old Spotilark is the feature-memory source of truth.

---

## 6b. Known risks & gotchas (recorded so nothing is forgotten)

| # | Risk | Mitigation / status |
|---|---|---|
| 1 | **Battery optimization kills background audio** — Android aggressively kills background apps; Lark ships a whole "Prevent music stop" screen for this | Must-have in **M8**: `FOREGROUND_SERVICE` + mediaPlayback type, `IGNORE_BATTERY_OPTIMIZATION` prompt (the equivalent of Lark's `bg_opt` / `playback_protect` screen), and a settings toggle explaining it |
| 2 | **Scoped storage** — `/sdcard/Music` is no longer freely readable | Scanner uses MediaStore first (`READ_MEDIA_AUDIO` on 13+, `READ_EXTERNAL_STORAGE` ≤32), falls back to `MANAGE_EXTERNAL_STORAGE` only if user opts into "all folders" mode |
| 2b | **Supabase anon-key exposure (verified 2026-10-17)** — probed all 9 tables with the public anon key, as a signed-out stranger. **`profiles` (6 rows) and `feedback` (7 rows) are READABLE by anon; `feedback` is also WRITABLE by anon** (empty-object insert passed RLS → hit a NOT-NULL constraint, not a permission block). The other 7 tables are protected/empty. `connect_secrets` + `liked_songs` were unresponsive to the probe (HTTP 000) — re-verify. | Anon key is public by design, so **RLS is the only wall**. Fix in Supabase dashboard: enable RLS + tighten policies on `profiles` and `feedback` (esp. revoke anon INSERT on `feedback` → spam vector). **Not urgent** (v1 is offline and never calls these), but do it before any v2 online work. Rotate `GENIUS_*` secrets (real server keys, in old git history) |
| 3 | **Desktop EQ is a gap** — v1 EQ is Android-only | Documented honestly in UI ("EQ unavailable on this platform"), never a decorative slider. Desktop path designed (libmpv `--af`) for v2 |
| 4 | **Secrets already leaked** — old repo committed `.env` + `.env.backup` (Supabase keys, Genius token) and they sit in git history | **User must rotate them.** New repo's `.gitignore` excludes `.env*`. Rotation not yet confirmed — open item |
| 5 | **Big libraries** (5,000+ tracks) hang naive implementations | `ListView.builder` everywhere (§3.3), incremental scan with progress, SQLite indexes + FTS5 for search |
| 6 | **Android 13+ notification permission** (`POST_NOTIFICATIONS`) or media controls vanish | Requested at first-play time in M8, with graceful degradation (playback still works, notification doesn't) |
| 7 | **Two notification controllers** (`audio_service` vs `just_audio_background`) | `just_audio_background` banned (§2.9 / PROGRESS decision 6) |
| 8 | **Per-track palette extraction** (old app's GPU→CPU readback on main isolate) | Banned outright. Static palette map or `Isolate.run` if ever needed |
| 9 | **Lark-derived assets slipping into the build** | Enforced by §4b asset policy |
| 10 | **Local-first = your library lives on ONE phone.** Lose/break it and you lose playlists, likes, play counts, liked songs and the AI-generated LRC cache — years of data | Promote **export/restore** from v3 to the roadmap as a real v1/v2 item. Minimum: export playlists + play history to a portable file (JSON/M3U) + import back. Supabase sync (v2) is the elegant version, but a manual local backup must exist before then |
| 11 | **Identify is a grey-area integration** - `shazamio` is an unofficial client for Shazam's private API; it can break or be blocked without notice | Never bundled, never a dependency; user-installed helper behind an opt-in toggle with a warning. Detection + a **Check** button so a broken install reads as "Not found", not "no match". Design: `docs/M11-recognize-design.md` |
| 12 | **No Python on Android** — a Dart port of Shazam's fingerprint is a maintenance treadmill, not a slice | Phone-mic → PC-compute via the existing Connect WebSocket (M11). The Android-only path is on-device *library* fingerprinting (no Shazam), deferred |
| 13 | **Mic permissions and OEM quirks** — `RECORD_AUDIO` denied/forever-denied, `VOICE_RECOGNITION` source missing on some devices | Request at the tap (never at startup); explicit "denied forever" → app-settings intent; fall back to `DEFAULT` source. M11 §5 |
| 14 | **Speaker bleed** - recognizing a song while Spotilark itself is playing on the PC makes the mic hear our own output | Do **not** pause playback (recognizing our own output is pointless); show a hint, and if the match equals the host's now-playing track, say "That's already playing on your PC". M11 decision 8 |
| 15 | **Remote playback depends on `Range`** - if the `/media/` endpoint answers `200` instead of `206`, seeking silently restarts from zero and only "works" until someone drags the scrubber. Desktop `just_audio_media_kit` streaming with `Range` is **unverified** | `Accept-Ranges` + `206` + `Content-Range` are mandatory, not nice-to-have; unit-test the range grammar (including `416`). Check the desktop engine on real hardware before claiming desktop client support - fallback is browse-and-save-only. M12 §5/§16 |
| 16 | **Live rooms cannot relay audio** - Supabase Realtime is control-only and free-tier; remote guests on another network cannot stream the host's local files | Audio path: online tracks are resolved and streamed by each device itself; host local files go over `/media/` on the same Wi-Fi only. Relay guests get an honest banner ("Join the same Wi-Fi to hear this track.") and the host sees a hint. A real audio relay is future work. M13 §2 #6, §15 |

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

---

## 8. v1 close-out — offline feature freeze (2026-10-20)

This section supersedes the language promise in the §4.1 settings row and the
"export/restore is v3" note in §6b.10. v1 is deliberately **offline-only**:
cloud/auth/uploads/streaming, YouTube/downloads, Google Drive, Connect and
social/admin stay out until the online version.

### 8.1 English-only v1 (decision)

The v1 UI ships **in English only**. There is no language picker, no translated
string catalogue and no locale switch. This is an explicit scope decision, not
a missing row: adding one language after release means a second review pass over
every screen and every screenshot, which is not part of the offline ship.
Localization is v2 work. The Settings hub therefore exposes theme, playback,
library and About rows only — no inert "Language" entry.

### 8.2 Offline features closed in this pass

| Area | Shipped behaviour |
|---|---|
| Likes / recents | Favorite heart in the player + multi-select Like; Liked songs and Recently played smart lists; favorites survive rescans |
| Playlists | Drag reorder (persisted), custom covers via SAF, cover/rename/delete sheet, add songs, play/shuffle |
| Queue | Drag reorder, remove one, clear, save current queue as a playlist; play-next / add-to-queue per track |
| Hidden files / trash | Scanner-hidden vault with per-file restore; user-hidden "Removed songs" screen; listening stats/playtime screen |
| Backup | Versioned JSON export/import through Android SAF; playlists, likes, recents, hidden state, play counts, listening time, app-managed lyrics and settings; same-device merge |
| Media info / tags | Read-only file details plus "Edit library tags" for title/artist/album/year/track; edits go to MediaStore and survive rescans |
| Ringtone | "Set as ringtone" on the per-track sheet; Android's Modify-system-settings grant is opened when needed |
| Lyrics | Synced LRC, seek-on-tap, session ±0.5 s offset controls, inline editor with save; app-managed lyrics live in the local SQLite `lyrics` table (schema v8), sidecars stay external, and online fetch remains optional |
| Search | Local title/artist/album **and folder/file-name** matching; multi-token AND, case-insensitive |
| Player experience | Landscape two-column player (artwork + transport), player wallpaper, app font-size setting, waveform/cover-shape polish |
| First run | Three-card onboarding overlay; one-time marker persisted; existing installs never flash it |
| Scan filters | Minimum audio duration (off/15 s/30 s/1 min/2 min); files stay on device and return when lowered; "Rescan now" |
| About / feedback | Version/build/licenses, share diagnostics, copy diagnostics |

### 8.3 Honest v1 limitations (do not silently "fix" these in v1)

| Limit | Why / what v1 does |
|---|---|
| **Tag edits are library-index edits** | Title/artist/album/year/track are written to Android MediaStore, not embedded ID3/Vorbis blocks. Some third-party players read the file tags and will show the old values. Android 10+ also rejects edits to files Spotilark does not own; the editor reports that instead of pretending success. Embedded-tag writing needs a native TagLib-style dependency and is post-v1. |
| **No ringtone trimmer** | v1 sets the **full track** as the ringtone. Cutting compressed MP3/AAC requires decode + re-encode (MediaMuxer cannot cut MP3), which is a real audio-editor pipeline. Trimming stays in the later editor milestone. |
| **No crossfade; gapless is engine-owned** | ExoPlayer already provides gapless playback for files with gapless metadata; there is no toggle. Crossfade needs a custom audio pipeline and is deferred rather than shown as a fake switch. |
| **Backup is same-device** | Track ids are MediaStore ids. Restore merges into the current library and never overwrites local scan metadata. Covers/wallpaper are app-private files: they restore only if that copied file still exists (a reinstall loses them). |
| **Wallpaper is player-only** | The theme sheet changes accent/mode/font and the expanded-player background; it does not recolor the library with a photo background. This keeps text contrast and video surfaces predictable. |
| **English only** | See §8.1. No localization catalogue ships in v1. |

**Release gate:** the feature work above is Dart/Kotlin-only and covered by
`flutter analyze` + the test suite; the user still owns the physical-device/UI
pass and the signed `flutter build apk --release`.

---

## 9. M10 - offline hardening (post-v1, planned 2026-10-24)

**Status:** planned. M10 is **not** a v1 gate and does not reopen the offline
feature freeze. M9 is still the only v1 shipping milestone. UI-only fixes found
during the M9 device pass belong to M9; they are not M10 scope.

**Why this exists.** The offline feature set is complete. The remaining risk is
scale and state: large MediaStore libraries, repeated rescans, cold starts,
long sessions, artwork churn and queue restoration. The player survey in
`docs/references/players.md` identified the patterns; M10 turns the useful ones
into measurable work rather than adding new offline features.

| # | Workstream | Change | Exit criteria |
|---|---|---|---|
| **M10a** | **Incremental scan** | Diff MediaStore rows against SQLite using `_ID` + `DATE_MODIFIED` + `SIZE`; upsert only new/changed files, soft-delete missing ones, scan in pages, and cancel cleanly. Measure query plans before adding indices; add only indices the real tab/sort queries use. Patterns from Auxio/Gramophone (read-only; GPL). | An unchanged 5k-track rescan does not rewrite every row; a cancelled scan leaves the DB consistent; favorites, playlists, lyrics and resume checkpoints survive; moved/deleted files behave correctly |
| **M10b** | **Queue/session restore** | Persist the last queue (track IDs, order, current index, repeat/shuffle) and restore it on cold start when the files still exist. Long-form checkpoints remain authoritative for audio over 10 minutes; the queue snapshot covers ordinary tracks. Patterns from Namida/Auxio (study only). | Force-stop with a queue, reopen, and get the same queue and track; missing files are skipped without a crash; no conflict with `ResumePositions`; clear/empty queue stays empty |
| **M10c** | **Artwork cache** | Add a disk-backed LRU keyed by `albumId` + modified time, decode at display size, and invalidate on tag edit/rescan. Keep the existing memory cap. Patterns from RetroMusic/Namida/Auxio (study only). | Cold-start library scroll does not re-query MediaStore for every cover; changed art appears after a rescan; cache size is bounded; corrupt art still falls back to the placeholder |
| **M10d** | **Playback edge-case audit** | Test audio focus, headset unplug, route changes, service restart, queue edits during a resume lookup, and gapless boundaries. Fix only reproducible defects. Flick (MIT) is the legal code reference; Gramophone/Auxio are read-only references. | No stuck notification, no wrong-track resume, no double-advance after a queue edit, and headset/route events match Android expectations |

**Out of scope for M10:** streaming, downloads, YouTube/InnerTube, cloud sync,
word-level lyrics, a new EQ engine, USB-DAC/bit-perfect playback, and the
Riff-style theme studio. Those stay in their later milestones. Finamp's
offline/download state machine becomes relevant only when online downloads
exist.

**License guardrail:** Flick is MIT and may be adapted with its notice. Finamp is
MPL-2.0 and only relevant later. GPL/AGPL code (Auxio, Gramophone, RetroMusic,
OuterTune, ArchiveTune, Musify) and proprietary/no-license code (Namida,
PixelPlayer, Looper, Harmonoid, echo) were treated as **patterns/UX references
only**. The repo is now GPLv3 (see `LICENSE`) because the Android build links
NewPipe Extractor; GPL-compatible code may be adapted with attribution, AGPL
code still may not be mixed in.

**Order:** M10a -> M10b -> M10c -> M10d. Record a baseline on the real device
first (library size, scan time, cold start, first tap, scroll jank, memory) so
each item can be measured rather than felt.

---

## 11. ffmpeg — manual now, optional auto-download later (2026-12-08)

**Current v1/v2 state: manual only.**

`detectFfmpeg()` looks for `ffmpeg(.exe)` in two places only:
1. `<app support>/tools/ffmpeg(.exe)` — the app's own tools folder
2. `PATH` via `where`/`which`

When ffmpeg is found, PC video downloads use a merged `bestvideo+bestaudio`
stream into mp4 (1080p+) and embed the cover thumbnail. When not found, video
falls back to a progressive `best[ext=mp4]/best` stream (≤720p) with a
sidecar cover image. Audio never needs ffmpeg. Android never uses ffmpeg
(NewPipe audio-only).

The Tools screen (`Settings → YouTube engine`) already tells users ffmpeg is
user-installed, not bundled, and that Windows SmartScreen may flag the unsigned
binary — expected and safe to run.

**Why manual for now:**
- ffmpeg.org publishes source only; Windows builds come from third parties
  (gyan.dev, BtbN/FFmpeg-Builds) as zip/7z archives, not a raw `.exe`
- Those builds are GPLv3 and unsigned — distributing/hosting them triggers
  source-offer obligations and SmartScreen warnings
- No trusted, pinned SHA-256 source exists that the app can verify against
  automatically (unlike yt-dlp's `SHA2-256SUMS` per release)
- User's upload/download is slow (~2/0.8 mbps) — no Cloudflare hosting

**Future: optional auto-download button on the Tools screen.**

If added later, it would:
- Download ffmpeg from a user-controlled URL (e.g. self-hosted on Cloudflare)
- Fetch a `.sha256` first, write to a `.download` temp file, verify, then
  atomically rename into `<app support>/tools/ffmpeg.exe`
- Show download progress; crash-proof — a partial temp file is never used
- `detectFfmpeg()` picks it up automatically after install

This stays out of v1/v2. It is a **future-only** item; nothing in the current
build references a remote ffmpeg URL or downloads anything but yt-dlp and
QuickJS.


## 12. Phone -> PC LAN cast (2026-12-13)

**Goal:** play a file that only exists on the phone through the laptop speakers,
with no internet and no mobile data.

Connect already runs entirely on the LAN: the desktop hosts an HttpServer +
WebSocket (`ws://<pc-ip>:<port>/connect`) and the phone dials it. The media
direction was PC -> phone (library streaming / remote control). The protocol
already accepts client -> host `playTrack` with `trackRef.kind = 'url'`
(`_playUrlTrack` in `playback_handler_connect_bridge.dart`).

New path:
1. Phone starts a tiny `dart:io` HttpServer bound to `anyIPv4` (ephemeral
   port). Only the explicitly requested file is exposed, under a random
   token path `/p/<token>/<file>`, with `Range` support so seeking works.
2. The resolved private LAN IPv4 (192.168/10/172.16-31 preferred) forms the
   URL handed to the PC.
3. Phone sends `ConnectPlayTrack({kind: 'url', id: <url>, title, artist,
   durationMs})`; the PC plays it through the normal player.

Rules:
- LAN only. The UI action is gated on `canPlayTrackOnHost`, which is false on
  the relay route, so a URL cast can never go through a public server.
- No new packages; no background service; the server stops with the app.
- If the router has AP/client isolation, phone <-> PC discovery fails and the
  USB-cable copy remains the zero-data fallback.

Status: implemented behind the "Play on PC" action on Android local tracks.

## 13. UI pass (2026-12-10 .. 2026-12-13)

- Pill-shaped mini-player is unconditional: 52dp pill inside a 68dp strip,
  skeleton state included (mobile skeleton fits the 52dp budget exactly).
- Desktop left sidebar (>=900dp, desktop platforms only): brand row,
  Home/Playlists/Folders/Upload/Artists/Albums with an accent pill, Queue card.
  Upload shows a "not available yet" snackbar until the feature exists.
- Settings grid routes now resolve: playback (speed + sleep timer), eq (real
  EQ hardware controls, desktop empty state), quality (read-only engine facts),
  library (scan filter, rescan, hidden/removed/duplicates/stats links), lyrics
  (online toggle + sources; no AI/Groq in this build).
- Library round 1 — Playlists tab: the four smart entries are one horizontal
  chip row (38dp, radius 14); user playlists are a responsive card grid
  (2-4 columns by width, 18dp radius, 1.5dp outline, 0.93 press scale). Shared
  `LibraryCard` / `LibraryChip` widgets are ready for the album/artist rounds.
- Round: mini player is now a 68dp pill in an 80dp strip (was 60/68 — the old
  numbers let the pill overlap list rows). Mobile swipes it left/right for
  next/previous with a tracked offset, spring return, and a slide-in track
  change; the expand transition moved to `AnimatedBuilder.child` + per-layer
  `RepaintBoundary` so the Navigator and cover image are not rebuilt per frame.
- Round: desktop sidebar is a squircle floating pill (18dp) with a drag-resize
  edge, icons-only collapse, and its brand moved OUTSIDE the pill at the
  top-left. Queue card removed (queue will live in a future right-side panel).
  PC content header drops the duplicate brand; action buttons are pill-shaped.
- Round: cover art colors now tint the app — dominant color extracted locally
  with `dart:ui` (`cover_color.dart`, bucket voting + per-album cache) and fed
  into the full-player gradient and the mini pill, cross-fading on track change.
- Fixed crash: `DownloadService` invoked the Flutter MethodChannel from the
  download worker thread (fatal `@UiThread` violation when a download finished
  while music played). Callbacks now post to the main looper; the range loop
  also stops at EOF and restarts cleanly if the server ignores `Range`.
- Round: morph layer is transform-only — cover/title/artist are laid out once
  at detail size and mapped onto the animated rects, so no fontSize lerp or
  TextPainter layout per frame. The mini pill background no longer moves during
  a swipe: only cover/title/artist slide inside a rounded clip, while
  prev/play/next and the progress line stay fixed. Empty pill keeps no extra
  icons and "Tap to play" queues the library from the last-played song. Desktop
  brand is fixed-width and never shifts when the sidebar collapses or resizes.
  Added `UI_UX_CHECKLIST.md` (166 checks, mobile/PC split) for sign-off.
- Round (desktop): the phone chip strip is gone — the sidebar is the only tab
  switcher, and Videos moved into it so it stays reachable. The freed row now
  carries Spotify-style `Title` / `Duration` column labels above the Music
  list (hidden during multi-select), aligned to the row cover/trailing slots.
  The pill cover clip is square now; the old rounded clip was cutting the
  cover's left edge.
- Round (desktop shell): the brand is now a `MainScreen` Stack overlay instead
  of a sidebar child, so it never shifts or gets covered and reserves no
  width — the sidebar column follows the pill exactly and the song list slides
  left when it collapses (the old max-width column left a dead gap). The empty
  mini pill no longer disappears: expanding without a track is refused, the
  strip stays at full opacity with no item, and the shell auto-collapses if
  the queue empties while open.
- Round (identify): "Play on phone" is no longer hidden when Shazam has no
  YouTube video id — it falls back to searching YouTube for
  `artist title` and plays the first real result.
- Round (search): the inline Identify result no longer sticks around. It is
  shown only for the session that started the mic, a finished/error card has
  an X that resets the flow, typing a new query dismisses it, and "Find on
  YouTube" dismisses it before pushing the new search. Regression test added.
- Round (portrait player): the detail stack is a single layout source in the
  shell — cover (height-capped at 30% so short phones fit) → title with the
  heart at the end of its last line → artist → waveform → transport
  (prev/play/next/±10s, no duplicate heart) → inline `DetailLyrics` preview
  that taps through to the full lyrics page. The morph layer maps into those
  same rects, so title/artist anchors no longer drift when the title wraps.
  The inline single-line lyric was removed from the morph layer.
- Round (artwork): YouTube stills are upgraded to `maxresdefault` for search,
  now playing, YouTube playlists and Spotify imports, with the extractor's
  reported still kept as a one-shot fallback (`AlbumArt.imageFallbackUrl`,
  `SongTile` retry). Saved playlist rows are upgraded on read
  (`youtubeMaxresArtwork`), so existing imports sharpen without re-importing;
  `youtubeFallbackArtwork` supplies the hqdefault for videos without a master.
- Round (lifecycle): on `resumed`, a half-open full player snaps to the
  nearest stable state and mid-way queue/lyrics/EQ panels reverse. This
  addresses (not yet proves unique) the phone "everything dead except the
  pill" freeze whose animations paused while backgrounded.

---

## 14. M13 - Live rooms (planned 2026-12-17)

**Status: planned, nothing built.** Full design in
[`docs/M13-live-rooms.md`](docs/M13-live-rooms.md).

A **Live** destination: open a room, friends join with a 6-character code
(LAN discovery tap, QR, or code entry) and listen to the host's playback in
sync on any device.

- **Room layer on Connect, no second server.** New capability `live-room`;
  additive frames `roomJoin`, `roomWelcome`, `roomState`, `roomClosed` on the
  existing v1 envelope (no protocol version bump). Host is the single source
  of truth; guests receive state and cannot send `command`, `playTrack`,
  `libraryPage` or other paired-peer frames.
- **Clock + drift.** `roomState` carries `seq`, `serverTimeMs`, `playing`,
  `positionMs`, `track`. Guests estimate clock offset from ping/pong and seek
  when drift exceeds 750 ms (no seek-thrash: 1.5 s minimum between seeks).
  Host pushes 1 s on LAN, 4 s on the relay plus immediate on change.
- **Audio path.** Online (YouTube) track: every device resolves and streams
  the same `videoId` itself. Host local file: LAN guests stream it from the
  existing `/media/<grant>/<trackId>` endpoint (Range), with the media grant
  scoped to the room's queue ids. Relay + local file: not streamable in v1 -
  honest banner for the guest, hint for the host. Audio never goes through
  Supabase.
- **Transports.** LAN room: Connect host `:8787` + UDP discovery on `8788`
  for the live list and code-to-address lookup; manual `code@ip:port`
  fallback. Relay room (L3): `live_rooms` + `live_room_guests` tables, RPCs,
  RLS, private Realtime topic `live:<roomId>`, cross-account join by code,
  6 h expiry, 8-guest cap, join rate limit.
- **UI.** `/live` pushed route (mobile Library header broadcast icon, desktop
  sidebar `Live` item): empty state with the reel's copy ("No rooms are live
  right now" / "Open a room for friends to listen with you, or enter a code
  if someone invited you." / "+ Open your room"), join code field, host sheet
  (code, QR, listeners, kick, rotate, end, Allow remote friends), guest room
  view (now playing, listeners, Syncing chip, Leave) and a Live badge on the
  mini pill.
- **Slices.** L1 LAN core + online-track sync -> L2 local files over LAN +
  polish -> L3 relay rooms -> L4 future (guest requests/public rooms/audio
  relay).

Related: risk #16 in §6b; §4.2 "Connected".

---

## 15. 1.1.0+2 feedback triage and ship fixes (2026-12-19)

- **Feedback pipeline:** Settings → Feedback reports (bug/feature, title, details,
  contact, up to 4 screenshots) store locally in Drift and upload insert-only to
  Supabase `public.feedback_reports` + private `feedback-images` bucket. Optional
  recent error logs (from `error_logger.dart`) attach to reports. Developer
  triage statuses live in the row (`new` / `triaged` / ...); app clients cannot
  select or update.
- **Report resolutions (1.1.0+2 Android):**
  1. Mobile YouTube slow start — search preload now warms audio + video from one
     cached extraction; still respects the data-saving default (OFF on Android)
     and skips downloaded videos.
  2. "Buttons don't work" — four track-sheet actions are deliberate "coming
     soon" placeholders; no 1.1.0 behavior change.
  3. Missing covers — cover metadata eligibility/matching guards, invalid
     `albumId <= 0` rejection across cache/source/query/backfill paths.
  4. Empty folders — default scan duration floor 15 s hides short clips/voice
     notes; changing the filter auto-rescans; folder queries return visible
     tracks only.
  5. Share a song — design deferred post-1.1.0 (`https://spotilark.app/track/<id>`,
     `spotilark://track/<id>`, `/track/:videoId` route, Play Store fallback).
  6. Long-audio seek stutter — online streams seek directly without pause/play
     re-buffer; local playing files keep the pause→seek→play settle cycle.
- **Long-audio "jumping" after a while:** `just_audio`'s `currentIndexStream`
  re-emits the same index on every playback event (buffer progress, position
  discontinuities). The handler treated each repeat as a track switch and re-ran
  long-form resume, seeking the player back to the last checkpoint every few
  seconds — only for audios ≥10 min, once a checkpoint existed (after ~30 s).
  Fix: `distinctIndexChanges(...)` filters to real index changes before
  announcing/resuming, and `shouldSeekToResume(...)` skips no-op seeks when the
  player is already within 2 s of the checkpoint. Applies equally to online and
  offline/downloaded long-form tracks (shared handler); tracks <10 min never
  entered the resume path. Regression tests:
  `test/long_form_resume_jump_test.dart` (3). Supabase report
  `playing a long song/narration` (`fixed`) updated with both causes.
- **Live rooms invite links:** canonical `spotilark://live?code=...` LAN/online
  invite links with copy/Share, QR display (LAN + optional online) and Android
  QR scanning. Router redirects `spotilark://live`, `spotilark://live/join`,
  `spotilark://join` and legacy `/join` to `/live` preserving query; Android
  manifest declares the custom scheme intent filter. Desktop/Windows keeps
  manual entry + paste link/code.
- **Navigation/search:** Live rooms moved into the main navigation popup (no
  standalone Live header icon); local search results use a collapsible
  "In your library (N)" header reset on query change; release notes updated.
- **Playback first-note rule:** cover-art resolution for notification artwork
  runs after `setQueueAndPlay` (attached to queued/current items via
  `PlaybackHandler.attachQueueArtwork`), so path/file I/O can never delay the
  first note or hang harnesses under fakeAsync.
- **Windows installer:** Inno Setup automatically adds the inbound firewall
  rule for TCP 8787 (Connect/live LAN); users do not configure Windows Firewall
  manually. Installer version is `1.1.1`.
- **1.1.1+3 update-compatibility pass:** `pubspec.yaml` bumped to `1.1.1+3`
  (Android versionName 1.1.1, split versionCodes 1003/2003/4003; Windows
  1.1.1+3). Patch bump lets already-installed 1.1.0 builds (Android buildNumber
  2002) detect the release; `normalizeInstalledBuild` strips Flutter's split
  ABI offset (`*1000` for armv7/arm64/x86_64) on Android so new split APKs are
  up to date on their own tag and still detect later build bumps. Release must
  be published (not draft) with tag `v1.1.1+3`, public repo, assets
  `Spotilark-1.1.1-*.apk` + `Spotilark-1.1.1-setup.exe`.
- **Release gate:** `flutter analyze --no-pub` clean except accepted deprecation
  infos/warnings and the pre-existing `remote_offline_download_test.dart`
  `engine` errors. Release artifacts must be rebuilt after these fixes; device
  verification remains pending while the phone is disconnected.
- **Hourly update checks (2026-12-19):** `UpdateController.throttleWindow` is
  `1 h` in source. Shipped 1.1.1+3 still uses the compiled 24 h window, so the
  change only takes effect in the next build. One check is a single
  unauthenticated `GET /releases` (GitHub allows 60/hour per IP).
### Post-1.1.1+3 fixes (2026-12-20, uncommitted; not in shipped 1.1.1+3)
- **Connect host pairing regression:** host sessions are promoted to paired on authenticated `hello`/`pair` and host commands require paired state (`_requirePaired`), so a connected phone can pause/seek/prev/next and browse the PC library again.
- **Online rooms:** `live_room_create` must schema-qualify pgcrypto (`extensions.gen_random_bytes(32)`); migration `20261220120000_fix_live_room_create_crypto.sql` is applied on the linked project. The "online room unavailable" state came from the unqualified call.
- **Desktop video thumbnails:** Windows extracts frames through raw FFI COM (`SHCreateItemFromParsingName` + `IShellItemImageFactory::GetImage` + `GetDIBits`) with an in-Dart PNG encoder, cached under `<appData>/video_thumbs` by track row id and extracted lazily; no ffmpeg dependency.
- **Live UI layout:** LAN invite row scales its code chip on narrow phones; the QR dialog scrolls so Copy/Share remain reachable on short landscape screens. Live sidebar item routes to `/live` instead of showing the Upload placeholder toast.
- **Live guest start delay:** LAN welcome/state frames include the host's resolved YouTube stream URL and headers so joining LAN guests reuse a fresh URL instead of cold-extracting; signed URLs are never placed on Supabase relay frames, so online guests resolve locally. Guest pong uses RTT-midpoint clock offset; online guests ping through the relay every 15 s (LAN 5 s) starting immediately after welcome.
- **State:** all fixes are uncommitted and only take effect after a rebuild/reinstall; installed 1.1.1+3 still has the old behavior. Added/updated tests: `test/live_layout_test.dart`, `test/album_art_source_test.dart`, `test/room_protocol_test.dart`, `test/connect_service_test.dart`.
- **LAN preferred over duplicate online room (2026-12-20):** host discovery responses advertise `onlineRoomId`; Live hides a "Live now" relay row when the same host is in "Rooms nearby" on this Wi-Fi (match by onlineRoomId, fallback hostName), so local playback uses LAN automatically. A manually pasted online invite still uses relay; the guest local-file banner now points same-Wi-Fi users to Rooms nearby.
- **Hot restart zone fix (2026-12-20):** `main.dart` wraps `_bootstrap` in `runZonedGuarded` before `WidgetsFlutterBinding.ensureInitialized()`, keeping binding initialization and `runApp` in the same zone so debug Windows hot restarts no longer hit Flutter's Zone mismatch assertion.
- **Debug hot restart media_kit crash (2026-12-20):** Flutter 3.38+ deletes old isolate FFI callback trampolines while media_kit 1.2.6 libmpv players survive hot restart, causing VM abort `Callback invoked after it has been deleted`. The first attempt (`clearStaleMediaKitPlayers()` in `lib/core/platform/media_kit_hot_restart.dart`) was superseded: the new isolate loses the race against a running libmpv callback, so the helper and `lib/main.dart` call were removed (`lib/core/platform/media_kit_hot_restart.dart` deleted). Instead `tool/dev_run.ps1` wraps `flutter run` on Windows: `r` forwards hot reload, `R` kills the `flutter run` process tree and relaunches a fresh process (full reload, no hot-restart crash), `q`/Ctrl+C stop the tree; `pc.cmd`, `phone.cmd`, and `flutter.cmd run` delegate to it. Wrapper arg forwarding verified with `pc.cmd --help` (exit 0); interactive keys need a fresh launch.
- **Phone-to-phone Connect (2026-12-20):** LAN pairing works; a connected guest that cannot control or browse the host library is hitting a host on a pre-fix build (shipped `v1.1.1+3` lacks host session-role promotion). Current Connect UI copy is device-neutral and explains same-Wi-Fi needs no relay approval; relay browsing is metadata-only (media grants are LAN-only). Host phone must run the current debug build. Android host `/media` still relies on legacy file paths and needs a Kotlin ContentResolver channel for scoped storage.
