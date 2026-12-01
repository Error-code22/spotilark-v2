# ZYX v1.2.0 Analysis Report

**Repository:** https://github.com/henrywizzrd/zyx (tag `v1.2.0`, commit `8e09cbf`)  
**Analyzed:** 2026-12-01  
**Workspace:** `C:\src\spotilark\research\players\zyx\repo` (clone moved here; was in the session temp folder)

---

## 1. Stack and Architecture

| Layer | Technology | Version/Notes |
|-------|------------|---------------|
| **Framework** | Expo (managed workflow) | SDK 58 (`expo@~58.0.21`) |
| **React Native** | React Native | 0.88.1 |
| **React** | React | 19.3.0 |
| **Navigation** | Custom (not Expo Router) â€” `src/nav/Nav.tsx`, `SwipeBack.tsx` | Stack with gesture back, landscape split panes |
| **State Management** | React Context + `useSyncExternalStore` (per-domain stores: Player, Theme, DB, Auth, Downloads) | No Redux/Zustand; separate Context per domain for fine-grained reactivity |
| **Audio Engine** | `expo-audio` + `react-native-audio-api` (native module) + `youtubei.js` (Innertube) for YouTube Music streaming | Background audio on iOS, foreground service on Android; pre-fetches next track URL to avoid gapless silence |
| **Local Storage** | `expo-sqlite` (SQLite via `src/data/db.ts`) + `@react-native-async-storage/async-storage` (auth, theme, settings) | WAL mode; schema: tracks, play_history, liked, playlists, playlist_tracks, kv, downloads, saved |
| **Remote Backend** | Supabase (Auth + Postgres with RLS) | Project `zyx-sg` (Singapore), publishable key only |
| **OTA Updates** | Expo Updates (`expo-updates`) | Channel `preview`, URL `https://u.expo.dev/7f4dcbef-7a9b-43e4-8cd6-6b6674c0ad03`; `checkAutomatically: ON_LOAD` |
| **Error Reporting** | Sentry (`@sentry/react-native`) | DSN in code; **opt-in** via Settings â†’ "Send crash reports" (on by default); sends last 40 app log lines with each event; no performance tracing |
| **Graphics/Animation** | `react-native-reanimated` 4.7.1, `react-native-gesture-handler`, `@shopify/react-native-skia` 2.14.0, `expo-linear-gradient`, `expo-blur`, `expo-glass-effect` | 60 fps target; worklet-heavy UI (vinyl player, dock, lyrics) |
| **Internationalization** | Custom (`src/i18n/strings.ts`) | 57k lines; Vietnamese + English |

**Key architectural patterns:**
- **Worklet-first UI**: All animations run on the UI thread via Reanimated worklets (`src/screens/VinylPlayer.tsx`, `src/components/AppleDock.tsx`, `src/components/LyricsView.tsx`).
- **Split Context stores**: `PlayerProvider.tsx` separates `ProgressContext` (high-frequency position updates) from main player state to avoid full-app re-renders.
- **Local-first data**: SQLite holds library, history, downloads, playlists; Supabase only for auth + profile sync.
- **YouTube Music via Innertube**: `src/music/ytmusic.ts` uses `youtubei.js` with custom `eval` shim for player decryption; caches player JS to disk (`src/music/ytCache.ts`) for faster cold start.
- **Theme system**: Two modes â€” **Glass** (gradient/cover-based, live effects) and **Pop** (flat pastel, high-contrast). Persisted to AsyncStorage, migrated on load.

---

## 2. Feature Map with File References

| Feature | Key Files | Notes |
|---------|-----------|-------|
| **Vinyl Player** | `src/screens/VinylPlayer.tsx` (62k lines), `src/components/PlayerTransition.tsx`, `src/theme/effects/discImage.ts`, `src/theme/effects/smoke.ts` | Giant off-screen vinyl disc (only 1/4 visible); label rotates at 3 RPM; curved progress arc; landscape split view; lyrics drawer slides up disc; physics-based inertia on pause; Skia-rendered grooves + smoke shader |
| **Live Themes / Theme Studio** | `src/theme/ThemeProvider.tsx` (19886 lines), `src/screens/ThemeStudioScreen.tsx` (24025 lines), `src/theme/presets.ts`, `src/theme/pop.ts`, `src/theme/coverGradient.ts`, `src/theme/smokeTones.ts` | 12 Glass presets + cover-adaptive; Pop mode with 8 flat themes; custom background image/GIF/video; glass blur/material/neon; ambient effects (meteor, smoke, aurora); per-preset persistence |
| **Dock / Landscape Layout** | `src/components/AppleDock.tsx` (21955), `src/components/AppleDockLand.tsx` (10326), `src/components/FloatingDock.tsx` (12467), `src/components/ZyxDock.tsx` (11668), `src/components/dockCollapse.ts` | Three dock styles: ZYX (custom), Apple Music (pill + magnifier lens), Bar; collapses on scroll; landscape `SplitPane` (Settings, Home, Library) |
| **Synced Lyrics** | `src/components/LyricsView.tsx` (25192), `src/music/lyrics.ts` (8403), `src/player/PlayerProvider.tsx` (`playClock`) | LRC parsing with music-note placeholders; dual-layer text (glow + dim) for 60fps line transitions; Pop mode highlighter marker; karaoke/bounce/glow styles |
| **Offline Downloads** | `src/data/downloads.ts` (8455), `src/data/rangeDownload.ts` (3186), `src/data/db.ts` (downloads table) | Audio-only MP4 (m4a) first attempt; falls back to muxed 360p MP4; chunked range requests; batch download album/playlist (2 parallel); "Only downloaded" library filter |
| **Spotify Playlist Import** | `src/music/spotifyImport.ts` (10926), `src/screens/ImportScreen.tsx` (7873) | Scrapes public embed page (`open.spotify.com/embed/...`) + anonymous token for paging; matches via title+artist+duration against YouTube Music; creates local playlist |
| **Genre Suggestions / Trending** | `src/music/recommend.ts` (9672), `src/music/genreCache.ts`, `src/music/zing.ts`, `src/data/trending.ts` (3216), `src/screens/GenreScreen.tsx` | YouTube Music charts (VN/KR/US/Global), Zing MP3 charts; "Recommend for you" from local play history (artist affinity, skip detection, liked seeds) |
| **Accounts / Auth** | `src/data/auth.ts` (10668), `src/backend/supabase.ts`, `src/data/profile.ts` (16983) | Supabase Auth (email/password + Google OAuth PKCE); username claim via RPC; guest mode (no account); profile sync (avatar, bio, public playlists) |
| **Diagnostics / Telemetry** | `src/data/applog.ts` (17499), `src/data/blackbox.ts` (3706), `src/data/crashReports.ts`, `src/sentry.ts` | Per-day log (14 days); tags: music, fx, error, jank, swipe, ui, perf; black-box snapshots on freeze/fatal/memory; Sentry opt-in (default on); no analytics/tracking beyond crashes |
| **Support / Donations** | `src/screens/SupportScreen.tsx` (2326) | Vietcombank VietQR (VN), PayPal.me (worldwide); nothing gated behind donation |

---

## 3. Backend and Privacy

### Supabase Usage
- **Project:** `ykekybcmliysyvqfyytx.supabase.co` (Singapore, org `zyx-sg`)
- **Client:** `@supabase/supabase-js` with **publishable key only** (`<redacted-publishable-key>`) â€” hardcoded in `src/backend/supabase.ts:10`
- **Auth:** Email/password + Google OAuth (PKCE flow via `expo-web-browser`); username stored in `profiles` table with RLS
- **Data stored server-side:** User profile (username, avatar, bio), public playlists, follower counts, comments â€” **no listening history, no library, no downloads**
- **RLS policies** protect data; keys are not secret â€” security via database policies, not key secrecy

### Diagnostics / Telemetry
| Channel | What's Sent | Opt-out |
|---------|-------------|---------|
| **App Log (local)** | All events (music, fx, errors, jank, UI, perf) â€” kept 14 days in SQLite | N/A (local only) |
| **Black Box** | On JS freeze (>2s), fatal error, iOS memory warning: snapshot of last 60 "crumbs" (recent code paths) | N/A (local only) |
| **Sentry** | Crash reports + last 40 app log lines + release tag + OTA update ID | **Settings â†’ "Send crash reports"** (Toggle, default ON) â€” closes Sentry client when off |

### Accounts Required?
- **No.** Guest mode works fully: local library, downloads, history, theme, vinyl player, lyrics, imports (Spotify import works without account). Account only needed for: cloud profile sync, public playlists, comments, follow.

### Data Leaving Device
| Data | Destination | Purpose |
|------|-------------|---------|
| Auth credentials (email, password hash) | Supabase Auth | Sign in/up |
| Username, avatar, bio, public playlists | Supabase Postgres (RLS) | Profile, social features |
| Crash report + 40 log lines | Sentry (de.sentry.io) | Debugging (opt-in) |
| YouTube Music search/stream requests | YouTube (via Innertube) | Playback, search, charts |
| Spotify embed page HTML/JSON | open.spotify.com | Playlist/album import (scraping) |
| Zing MP3 charts | zingmp3.vn | Genre/trending (VN) |
| OTA update manifest | Expo Updates (u.expo.dev) | Over-the-air updates |

**No analytics, no tracking, no advertising IDs, no third-party SDKs beyond Sentry (opt-in) and Supabase (auth only).**

---

## 4. Licensing

### ZYX License
- **MIT License** (`LICENSE`): Copyright (c) 2026 Henry Wizzrd. Permissive: use, copy, modify, merge, publish, distribute, sublicense, sell. Requires preserving copyright + license notice.

### Third-Party Assets (in `assets/`)
| Asset | Likely License | Notes |
|-------|----------------|-------|
| `assets/icon.png`, `assets/android-icon-*.png`, `assets/favicon.png` | Unknown (no license file) | App icons â€” likely custom |
| `assets/support/vcb-qr.png` | Unknown | Vietcombank QR code â€” bank branding |
| Fonts | System / `@expo/vector-icons` (Ionicons) | Ionicons: MIT |
| No bundled music/fonts/images with explicit licenses found | | |

### MIT Code in GPLv3 Project (Spotilark)
**Compatible: YES** â€” MIT is GPLv3-compatible (GPLv3 Â§7 allows adding permissive terms).  
**Attribution obligations:**
1. Retain MIT copyright notice + license text in combined work (e.g., `LICENSES/zyx-mit.txt`)
2. If you copy substantial ZYX code, include the original MIT header in those files
3. No need to relicense ZYX code â€” it stays MIT; your GPLv3 project incorporates it

**Do NOT copy:** Supabase integration (requires their service), Sentry DSN, Expo Updates config, Spotify scraping logic (ToS risk â€” see Risks).

---

## 5. Concrete Borrowable Ideas for Spotilark (Flutter, GPLv3, Local-First, yt-dlp)

Ranked by **user value Ã· implementation effort** for a Flutter/yt-dlp local-first player.

| Rank | Idea | ZYX Source | Flutter Mapping | Why High Value |
|------|------|------------|-----------------|----------------|
| **1** | **Local SQLite library + play history + taste profiling** | `src/data/db.ts` (29758 lines), `getTaste()`, `getTopArtists()`, `recordPlay()` | `sqflite`/`drift`; Dart port of `getTaste()` (artist affinity, skip detection, liked seeds) â†’ powers local "For You" mixes without any server | Zero-cost personalization; works fully offline; yt-dlp downloads feed the same DB |
| **2** | **Vinyl player concept (curved progress, physics, lyrics drawer)** | `src/screens/VinylPlayer.tsx`, `src/theme/effects/discImage.ts`, `src/components/LyricsView.tsx` | `flame`/`custom_painter` for disc + arc; `flutter_animate`/`rive` for physics; dual-layer lyric text (glow + dim) for 60fps | Unique identity; delightful; lyrics UX (glow transition) directly portable to Flutter `CustomPainter` |
| **3** | **Theme Studio: live cover-adaptive gradients + glass/material presets** | `src/theme/ThemeProvider.tsx`, `src/theme/coverGradient.ts`, `src/theme/presets.ts`, `src/screens/ThemeStudioScreen.tsx` | `flutter_riverpod`/`provider` for theme state; `CustomPainter` for cover gradient extraction (palette_gen); `BackdropFilter` for glass; persist to JSON | High visual polish; user ownership; no backend; cover-adaptive colors = "album art as theme" |
| **4** | **Batch offline download (album/playlist) with progress + "Only downloaded" filter** | `src/data/downloads.ts` (`downloadAll`, `batchOf`), `src/data/db.ts` (downloads table) | `flutter_downloader`/`dio` + `isolates` for parallel; yt-dlp for source; `drift` for download metadata; filter chip in library | Core local-first feature; yt-dlp makes it trivial; batch + filter = "download once, listen anywhere" |
| **5** | **Landscape split-pane layouts (Settings, Home, Library)** | `src/components/SplitPane.tsx`, `src/screens/SettingsScreen.tsx:144-163`, `AppleDockLand.tsx` | `LayoutBuilder` + `Row`/`Flexible`; adaptive `NavigationRail` + content; shared `landscape` state from `MediaQuery` | Tablet/desktop UX for free; distinguishes from phone-only players |
| **6** | **Dock with magnifier lens + scroll-collapse (Apple Music style)** | `src/components/AppleDock.tsx` (21955 lines), `dockCollapse.ts` | `GestureDetector` + `AnimatedBuilder` for lens; `SliverAppBar`/`PersistentFooterButton` for collapse | Familiar, polished nav; low effort with Flutter's animation toolkit |
| **7** | **Crossfade (6s overlap) + gapless via URL pre-fetch** | `src/player/crossfade.ts`, `src/player/PlayerProvider.tsx` (`resolveUrl`, `URL_TTL`) | `just_audio` supports crossfade; pre-fetch next `AudioSource` in background isolate | Seamless playback; critical for album listening |
| **8** | **App log (per-day, 14-day) + black-box freeze detection** | `src/data/applog.ts`, `src/data/blackbox.ts` | `drift`/`sqflite` for logs; `PlatformDispatcher.onError` + custom zone for freeze detection | Debugging superpower for users; exportable log for GitHub issues |
| **9** | **Import playlist from Spotify (scrape embed + match via yt-dlp search)** | `src/music/spotifyImport.ts`, `src/screens/ImportScreen.tsx` | `http` package to scrape embed; `yt-dlp` search for matching; create local playlist | Migration aid; but **see Risks** â€” ToS gray area |
| **10** | **Synced lyrics with dual-layer glow (no blur, 60fps)** | `src/components/LyricsView.tsx` (25192 lines), `LyricLine` component | Two `Text` widgets stacked (glow + dim); `AnimatedOpacity` cross-fade; `CustomPainter` for Pop highlighter | Best-in-class lyric UX; performant; no heavy blur shaders |

### What NOT to Copy (and Why)

| Item | Reason |
|------|--------|
| **Supabase backend integration** | Requires hosted service; Spotilark is local-first, no accounts |
| **Sentry / crash reporting** | Adds network dependency; GPLv3 project should self-host or use local logs only |
| **Expo Updates (OTA)** | Expo-specific; Flutter uses Shorebird/Play Store/App Store or manual APK/IPA |
| **Spotify embed scraping** | **ToS violation risk** â€” Spotify forbids scraping; use official API (requires approval) or user-provided CSV |
| **YouTube Music via Innertube (`youtubei.js`)** | Relies on reverse-engineered private API; fragile; yt-dlp is more stable for downloads, but streaming needs official API or Invidious/Piped instances |
| **Google OAuth / Supabase Auth** | Account system contradicts "no accounts" goal |
| **Expo-specific native modules** (`expo-audio`, `expo-blur`, `expo-glass-effect`) | Not portable; use Flutter equivalents (`just_audio`, `BackdropFilter`, `flutter_glassmorphism`) |
| **Vietnamese-only strings / Zing MP3 integration** | Locale-specific; Spotilark should be i18n-ready from start |

---

## 6. Risks

| Risk | Severity | Evidence |
|------|----------|----------|
| **Spotify Import ToS Violation** | **HIGH** | `src/music/spotifyImport.ts:1-4` explicitly scrapes `open.spotify.com/embed/...` and uses anonymous token for paging. Spotify Developer Terms Â§IV.2 prohibit scraping; Â§III.2 requires approved app for playlist reading. ZYX avoids official API because "Web API no longer gives other people's playlists to small apps" (comment line 1-2). **Spotilark must not copy this** â€” use official Web API (requires review) or user-exported CSV/JSON. |
| **Unofficial YouTube Music API (Innertube)** | **HIGH** | `src/music/ytmusic.ts` uses `youtubei.js` with custom `eval` shim to decrypt player JS. This is a private, undocumented API; YouTube can break it anytime (format changes, cipher updates). `ytCache.ts` caches player to mitigate cold start but not breakage. **Spotilark should use yt-dlp for downloads + Invidious/Piped for streaming, or official YouTube Music API (if available).** |
| **Telemetry Defaults (Sentry ON by default)** | **MEDIUM** | `src/data/crashReports.ts:13` defaults to `true`; `src/sentry.ts:14` checks this at init. Users may not realize crash logs + 40 app log lines are sent. **Spotilark should default OFF or have no telemetry.** |
| **Expo Updates Channel (`preview`)** | **MEDIUM** | `app.json:71-76` â€” `checkAutomatically: ON_LOAD`, channel `preview`, fallback timeout 0. Users get untested OTA updates automatically. **Spotilark (Flutter) should use manual updates or stable channel only.** |
| **Sideload Distribution (no Play Store/App Store)** | **MEDIUM** | README mentions "sideload" â€” Expo managed workflow requires EAS Build for store; sideloaded APK/IPA lacks auto-updates, Play Protect warnings, no background audio on Android 14+ without foreground service. **Spotilark should target F-Droid / GitHub Releases / Play Store from day one.** |
| **Supabase Publishable Key in Client** | **LOW (by design)** | `src/backend/supabase.ts:9-10` â€” key is public by design; security via RLS. Not a secret leak, but ties app to a specific backend. **Spotilark avoids this by being local-first.** |

---

## Summary for Spotilark

**ZYX is a polished, local-first Expo/React Native music player** with exceptional UI craft (vinyl player, theme studio, synced lyrics) and a privacy-respecting architecture (SQLite local data, Supabase only for optional auth, Sentry opt-in). Its MIT license allows borrowing code/ideas into GPLv3 Spotilark with attribution.

**Top 3 ideas to adopt:**
1. **Local taste profiling from play history** (`db.ts:getTaste`) â†’ powers offline "For You" mixes
2. **Vinyl player + dual-layer lyric glow** (`VinylPlayer.tsx`, `LyricsView.tsx`) â†’ signature UX
3. **Live Theme Studio with cover-adaptive gradients** (`ThemeProvider.tsx`, `coverGradient.ts`) â†’ user ownership

**Top 2 risks to avoid:**
1. **Spotify scraping** â€” ToS violation; use official API or user imports
2. **Innertube/YouTube private API** â€” Fragile; use yt-dlp + Invidious/Piped

**License verdict:** MIT âœ… compatible with GPLv3; preserve copyright notices in borrowed files.