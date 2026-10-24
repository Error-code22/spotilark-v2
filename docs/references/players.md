# Open-source player survey

_Status: reference list, 2026-10-24. Not a dependency list and not a commitment
to copy anything. Verify every license before reusing code. The offline-
hardening follow-up that uses these patterns is **M10** in `PLAN.md` §9._

Spotilark currently has **no LICENSE file**, so the default is all rights
reserved. Reusing GPL/AGPL code would force the distributed app to adopt that
license; proprietary/no-license code cannot be reused at all.

## Closest Flutter references

| Repo | Why it matters | License / reuse |
|---|---|---|
| `namidaco/namida` | Mature Flutter local + YouTube player with video, downloads and a polished library UI | Custom EULA — **study only** |
| `harmonoid/harmonoid` | Clean cross-platform Flutter local library/player | PolyForm Strict — **no code reuse** |
| `sthrnilshaaa/looper` | Offline Flutter player with word-synced lyrics, album-colour themes, 18-band EQ | No LICENSE — **all rights reserved** |
| `moss-apps/Flick` | Flutter + Rust, bit-perfect USB DAC, 31-band EQ, gapless | **MIT** — reusable with notice |
| `finamp-app/finamp` | Flutter Jellyfin client with offline downloads and sync | **MPL-2.0** — file-level copyleft |
| `GerryDush/Linx-Music` | Flutter local/private-cloud player, LRC + TTML, Apple Music-style lyrics | **AGPL-3.0** — viral |

## Android/Kotlin architecture references

| Repo | Why it matters | License / reuse |
|---|---|---|
| `OxygenCobalt/Auxio` | Simple, rational local player; clean Media3 + library architecture | GPL-3.0 |
| `FoedusProgramme/Gramophone` | Media3 + Material 3, strict Android conventions | GPL-3.0 |
| `RetroMusicPlayer/RetroMusicPlayer` | Mature Material You local player | GPL-3.0 |
| `PixelPlayerHQ/PixelPlayer` | M3 Expressive, offline, lyrics, EQ, cast | Proprietary — **study only** |
| `cromaguy/Rhythm` | M3 Expressive local player | GPL-3.0 |
| `brahmkshatriya/echo` | “Just a music player”; focused UI/codebase | No LICENSE — **all rights reserved** |

## Streaming clients (separate risk class)

| Repo | Why it matters | License / reuse |
|---|---|---|
| `team-spotube/spotube` | Flutter Spotify-metadata + YouTube-audio streaming client | BSD-4-Clause |
| `OuterTune/OuterTune` | Kotlin local + YouTube Music client | GPL-3.0 |
| `rukamori/ArchiveTune` | Kotlin local + YouTube Music client | GPL-3.0 |
| `gokadzev/Musify` | Flutter streaming player | GPL-3.0 |

Streaming extractors are also legally/ToS risky and break when the source
changes. Riff (MIT, desktop) is already kept in `C:\src\references\riff` for the
yt-dlp architecture; do not port its extractor into Spotilark.

## How these apps are put together

1. **Library** — MediaStore + Room (Kotlin) or MediaStore + drift/SQLite
   (Flutter); incremental scan, metadata extraction, album art, filters.
2. **Playback** — Media3/ExoPlayer + `MediaSessionService` (Kotlin) or
   `just_audio`/`media_kit` + `audio_service` (Flutter); queue state machine,
   notification/lock screen, gapless, audio focus.
3. **UI** — Compose Material 3 (including Expressive) or Flutter widgets;
   mini-player, full player, queue, lyrics, theme.
4. **Lyrics** — LRCLIB / provider chain, LRC/TTML parsing, line or word sync,
   local sidecar + DB cache.
5. **Online/sync** — Jellyfin/Emby/Subsonic APIs, downloads, auth; a separate
   layer from local playback.
6. **Audio quality** — Android `AudioEffect` EQ vs native DSP/USB DAC paths
   (Flick is the outlier with Rust UAC 2.0).
7. **Streaming** — yt-dlp/InnerTube/NewPipeExtractor + local proxy + cache;
   not the same architecture as an offline player.

## Reuse rule

Copy **patterns**, not files: data models, scan strategy, queue transitions,
screen composition, error/retry behaviour. Reimplement them in Spotilark's
style. Keep third-party code out of the repo unless the license is compatible
and the notice is preserved.

## Best first reads

- **Flick** — Flutter audio/EQ/DAC architecture; MIT, safe to reuse.
- **Finamp** — Jellyfin/offline-online boundary; MPL-2.0.
- **Gramophone / Auxio** — Media3, Room and service architecture; read-only.
- **Namida / PixelPlayer / Looper** — product and UX ideas; study-only.
  Namida (`namidaco/namida`, 8.4.0-beta) is **source-available under a custom
  EULA, not open source**: personal use + contributing only; redistributing,
  rebranding, reselling or reusing parts outside learning/contributing is
  prohibited (written permission only), and the README states the repo is not
  directly buildable because of private components (issue #37). No code reuse.
  Architecture: Flutter 3.44 / Dart 3.12, Android + Windows + Linux;
  `lib/{base,class,controller,core,ui,youtube,packages}` plus two large
  top-level files (`main.dart` ~51 KB, `main_page_wrapper.dart` ~40 KB);
  SQLite via sqlite3mc (`namico_db_wrapper`) with `nampack`; indexing with
  `on_audio_query` + `flutter_taglib`; playback `just_audio` (forked `video`
  branch) + `audio_service` on Android, `media_kit`/libmpv on desktop;
  `ffmpeg-kit` + `namida_waveform` for waveform/conversion; `youtipie` +
  InAppWebView for YouTube; servers via Subsonic/WebDAV/SMB. Nearly every
  plugin is a git fork under `MSOB7YY/`/`namidaco/`, so a fork would also mean
  maintaining ~30 forked packages.
