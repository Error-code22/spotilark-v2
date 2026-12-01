# Player feature gaps — ZYX v1.2.0

**Purpose:** living gap analysis. Each player clone lands in `research/players/<name>/repo` and gets one section here. This section covers ZYX v1.2.0. Later sections are appended per player. It answers: what does this player have that Spotilark does not, and what should we do about it?

**How this doc grows:** one section per player. Every gap row carries a status (Missing / Partial / Have / Rejected) and a verdict (Adopt / Later / Needs decision / Reject). Rows marked Reject must tie back to a deliberate Spotilark exclusion in `docs/FEATURE-MATRIX.md`. Do not delete old sections; append new ones below.

## Summary — biggest gaps (ranked)

1. Cover-adaptive, live glass/pop themes — ZYX Theme Studio re-colors the UI around the playing album; Spotilark has static accent themes. High user value, moderate effort.
2. Synced lyrics with dual-layer glow, karaoke/bounce/highlighter styles — ZYX renders per-line glow transitions at 60 fps; Spotilark already sweeps words inside a line, but has no glow or bounce styling.
3. Batch album/playlist downloads with parallel chunks and an "only downloaded" library filter — Spotilark downloads desktop-only, serial, audio-only.
4. Landscape split panes (Settings/Home/Library) and three dock styles with magnifier lens — tablet/desktop UX Spotilark lacks.
5. Vinyl player visual identity — curved progress arc, physics inertia, lyrics drawer; unique brand differentiator.
6. Local taste profile ("For You" from play history, skip detection, artist affinity) — directly conflicts with Spotilark's no-algorithm decision; needs a product decision, not adoption.
7. Per-day app log + freeze black-box diagnostics — Spotilark has copy-to-clipboard diagnostics only; a local log would help debugging.
8. Crossfade (~6 s overlap) — Spotilark has neither crossfade nor gapless UI.

## ZYX v1.2.0 — feature gaps

Status key: Missing = Spotilark does not have it | Partial = have a smaller version | Have = shipped | Rejected = deliberately excluded. Verdict: Adopt = build it | Later = backlog | Needs decision = conflicts with a standing decision | Reject = do not build.

### Player & motion

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| Vinyl player (curved progress arc, physics inertia, lyrics drawer) | `src/screens/VinylPlayer.tsx`, `src/theme/effects/discImage.ts` | Missing | Later | Custom-painter disc/arc; delightful but not core; low risk. |
| Minibar->player motion | `src/components/PlayerTransition.tsx` | Have | — | Spotilark `player_shell.dart` already does this. |
| Landscape split panes (Settings/Home/Library) | `src/components/SplitPane.tsx`, `src/screens/SettingsScreen.tsx` | Missing | Later | `LayoutBuilder` + `Row`/`Flexible`; tablet/desktop UX for free. |
| Dock with magnifier lens + scroll-collapse | `src/components/AppleDock.tsx`, `src/components/dockCollapse.ts` | Missing | Later | Three dock styles (ZYX, Apple pill+magnifier, Bar); familiar nav, low effort. |
| Haptics | `src/components/haptics.ts` | Missing | Later | Light touch feedback on interactions; `flutter_haptic_feedback` equivalent. |
| Playback speed | `src/player/PlayerProvider.tsx` | Have | — | Spotilark has seek + speed via `core/audio/audio_handler.dart`. |
| Crossfade (~6 s overlap) | `src/player/crossfade.ts` | Missing | Later | `just_audio` supports crossfade; no UI in Spotilark today. |

### Themes & visuals

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| Live Theme Studio: glass/pop presets | `src/theme/ThemeProvider.tsx`, `src/theme/presets.ts`, `src/screens/ThemeStudioScreen.tsx` | Missing | Adopt | Spotilark has accent/density/font-scale themes only; cover-adaptive is a big polish win. |
| Cover-adaptive gradients | `src/theme/coverGradient.ts` | Missing | Adopt | `palette_gen`-style extraction from cover art; no backend. |
| Custom background image/GIF/video | `src/components/AppBackground.tsx` | Missing | Later | Nice-to-have; keep off the critical path. |
| Ambient effects: smoke/meteor/aurora/Skia shaders | `src/theme/effects/smoke.ts`, `src/theme/effects/shaders.ts`, `src/components/AmbientLayer.tsx` | Missing | Later | Skia/Reanimated worklets; not portable to Flutter without equivalent. |
| Cover cropper | `src/components/CoverCropper.tsx` | Missing | Later | Crop embedded/sidecar art; small, self-contained. |

### Lyrics

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| Synced lyrics with dual-layer glow (glow + dim line transitions) | `src/components/LyricsView.tsx`, `src/music/lyrics.ts` | Partial | Adopt | Spotilark has word-level SyncLRC/TTML + LRC fallback; add the glow transition layer via two stacked `Text` widgets. |
| Karaoke / bounce / highlighter styles | `src/components/LyricsView.tsx` | Partial | Later | Word sweep exists in Spotilark's lyrics page; bounce transitions and the Pop-mode marker do not. |
| Music-note placeholders | `src/components/LyricsView.tsx` | Missing | Later | Placeholder glyphs for unsynced lines; cosmetic. |

### Downloads & offline

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| Batch album/playlist download, 2 parallel | `src/data/downloads.ts` | Missing | Adopt | Spotilark is desktop serial, audio-only; yt-dlp makes batch trivial. |
| Range-chunked downloads | `src/data/rangeDownload.ts` | Missing | Later | Chunked range requests; yt-dlp handles resumption differently. |
| "Only downloaded" library filter | `src/screens/LibraryScreen.tsx` | Missing | Adopt | Filter chip in library; cheap to add. |
| Audio-only first, muxed 360p fallback | `src/data/downloads.ts` | Partial | — | Spotilark downloads bestaudio only; there is no muxed-video fallback because muxing needs ffmpeg. |

### Discovery / import

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| Charts: YouTube Music VN/KR/US/Global | `src/data/trending.ts`, `src/music/zing.ts` | Missing | Reject | Needs the YouTube Innertube private API and is region-tuned; Spotilark keeps "More from uploader" search. |
| Zing MP3 charts | `src/music/zing.ts` | Missing | Reject | Vietnam-only; not relevant to a global local-first player. |
| "For You" from local taste profile | `src/data/db.ts` (`getTaste`, `getTopArtists`) | Missing | Needs decision | Conflicts with "no algorithm" exclusion; see Conflicts. |
| Spotify playlist import via embed scrape | `src/music/spotifyImport.ts`, `src/screens/ImportScreen.tsx` | Partial | Reject | Spotilark has a desktop-only importer (`spotify_playlist.dart`, yt-dlp metadata, no auth) and an in-app UI is the gap; scraping is a ToS risk. See Conflicts. |
| In-app onboarding | `src/screens/onboarding/` | Missing | Later | First-run steps (genres, look, needle); low risk. |

### Library & metadata

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| Local SQLite library + play history | `src/data/db.ts` | Have | — | Spotilark uses SQLite via scanner + `listening_stats_screen.dart`. |
| Profiles + Supabase auth | `src/data/auth.ts`, `src/backend/supabase.ts` | Missing | Reject | Conflicts with no-required-account decision. |
| Social feed/posts/comments/followers | `src/screens/FeedScreen.tsx`, `src/data/community.ts`, `src/data/social.ts` | Missing | Reject | No server-side identity Spotilark wants to own. |
| Donations screen | `src/screens/SupportScreen.tsx` | Missing | Reject | No paid tier / feature-gated donations per exclusions. |

### Diagnostics & lifecycle

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| Per-day app log (14 days) + log share | `src/data/applog.ts`, `src/screens/LogScreen.tsx`, `src/data/logShare.ts` | Missing | Adopt | Local-only log, exportable for GitHub issues; fits copy-to-clipboard diagnostics. |
| Freeze / black-box detection | `src/data/blackbox.ts`, `src/components/Freeze.tsx` | Missing | Later | Snapshot of last crumbs on JS freeze/fatal/memory warning. |
| Sentry crash reporting (opt-in, default on) | `src/sentry.ts`, `src/data/crashReports.ts` | Missing | Reject | Spotilark has no telemetry; user-initiated diagnostics instead. |
| Self-updater (OTA via Expo Updates) | `src/components/AppUpdater.tsx`, `app.json` | Missing | Reject | Flutter uses store/manual updates; OTA is Expo-specific. |

### Social / accounts

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| Supabase auth + cloud profile sync | `src/data/auth.ts`, `src/data/profile.ts` | Missing | Reject | Account required for social; Spotilark works signed out. |
| Public playlists, follower counts, comments | `src/screens/FeedScreen.tsx`, `src/data/community.ts` | Missing | Reject | Server-side identity; Spotilark is local-first. |

### Platform

| Feature | ZYX ref (path) | Spotilark status | Verdict | Note |
|---------|----------------|------------------|---------|------|
| iOS background audio / Android foreground service | `src/player/PlayerProvider.tsx`, `src/player/fxEngine.ts` | Partial | Later | Spotilark uses `audio_service`; verify background playback and the foreground notification on each platform. |
| Share sheet | `src/components/ActionSheet.tsx` (`Share.share`) | Have | — | Spotilark has an Android share-target and the online action sheet. |
| i18n (Vietnamese + English) | `src/i18n/strings.ts` | Missing | Later | Custom 57k-line strings file; Spotilark should be i18n-ready from the start. |

## Conflicts with our decisions

Two ZYX strengths stand in direct conflict with deliberate Spotilark exclusions in `docs/FEATURE-MATRIX.md`. Do not recommend violating these without a product decision changing first.

**Taste profiling / recommendations ("For You")** — ZYX builds a local taste profile from play history (artist affinity, skip detection, liked seeds) in `src/data/db.ts` (`getTaste`, `getTopArtists`, `recordPlay`) and `src/music/recommend.ts`. Spotilark's exclusion #5 is "No algorithm: discovery is more-from-this-artist uploader search, not a recommendation engine with a taste profile." What it would take to change: the team agrees that a fully offline, local-only taste profile is not an "algorithm" in the excluded sense, and updates the exclusion. Until then: Reject / Needs decision.

**Spotify scraping import** — ZYX imports public playlists by scraping `open.spotify.com/embed/...` with an anonymous paging token in `src/music/spotifyImport.ts`. Spotilark exclusion #6 is "No reverse engineering of Spotify or SnapTube," and the matrix risk table rates Spotify embed scraping as HIGH severity ToS risk. What it would take to change: use the official Spotify Web API (requires app review and approval) or user-exported CSV/JSON instead of scraping. Spotilark's current road is the desktop yt-dlp metadata importer plus a future in-app CSV/JSON import; it does not scrape. Until then: Reject.

## Rejected on purpose

| Feature | One-line reason |
|---------|-----------------|
| Accounts / social (Supabase auth, profiles, feed, comments, followers) | Spotilark is local-first; no hosted media or accounts required (exclusion #1, #4). |
| Sentry crash reporting by default | No telemetry (exclusion #7); diagnostics are user-initiated and copy-to-clipboard. |
| OTA self-update (Expo Updates) | Expo-specific; Flutter ships via stores/manual releases, not OTA channels. |
| Zing MP3 charts / Vietnam-only content | Locale-specific; not relevant to a global player. |
| Innertube / YouTube Music private API streaming | Fragile, undocumented private API; Spotilark uses yt-dlp for downloads. |

## What to study next time (every player clone)

1. Audio engine: what backend, how is gapless/crossfade handled, background audio per platform?
2. Offline model: download format, chunking/resumption, batching, where files live, how "offline" rows are shown.
3. Lyrics chain: source (synced vs unsynced), rendering (word-level vs line-level), glow/highlight styles, online lookup.
4. Theming: static vs cover-adaptive, presets, custom backgrounds, glass/blur, animation framework.
5. Import: playlist formats, scraping vs official API vs user export, matching strategy (title/artist/duration).
6. Data leaving device: accounts, telemetry, crash reporting, OTA, charts, what is opt-in vs default-on.
7. Licence: is it GPLv3-compatible (MIT/Apache/BSD), what attribution is required, what must not be copied.
8. Performance tricks: worklet UI, image cache budgets, DB schema, pre-fetching, cold-start optimisation.

## Open questions for the user (max 5)

1. Does "best player for everyone" mean reconsidering the no-algorithm stance so a local-only taste profile ("For You") becomes acceptable?
2. Should Spotilark adopt cover-adaptive themes as a v1.1 polish slice, or keep static accent themes?
3. Is batch album/playlist download a higher priority than crossfade/gapless?
4. Do we want a local per-day app log + black-box freeze detection, or stay with copy-to-clipboard diagnostics?
5. Should the vinyl player concept be prototyped as a brand differentiator, or deferred past v1.1?
