# Feature matrix — what "3-in-1" means, and what it doesn't

**Status:** living document, written 2026-11-18.
**Purpose:** decide what Spotilark takes from each inspiration, so features stop
arriving as side quests. This is a product document, not a legal one.

## Method (and what we are *not* doing)

We compare **core loops**, not binaries.

- Lark Player was reverse-engineered once (`README` → Provenance, v2026.10.5):
  screen spec, player motion graph, palette, assets. That work is done and is
  the design source of truth.
- Spotify and SnapTube are **not** reverse-engineered, and should not be.
  Their value to us is observable behaviour — what a user does, in what order,
  and what the app shows them. Decompiling an obfuscated APK would add legal
  exposure and near-zero product insight.
- If a future feature is blocked by a genuine unknown, we revisit this. Nothing
  on the current roadmap is.

## The three sources, honestly

| Source | What it is genuinely good at | What we take | What we refuse |
|---|---|---|---|
| **Lark Player** | Local-first speed, motion design, folder/video handling, EQ, dark palette | Everything local: scan, tabs, minibar→player animation, EQ, video, sleep timer, density | Its ad surfaces, its cloud upsell, its telemetry |
| **Spotify** | Library model, playlists, queue semantics, search feel, device handoff | Playlists + smart lists, queue, likes, search, Connect-style handoff, synced lyrics | Its catalogue, its algorithm, its DRM, its account wall, its social layer |
| **SnapTube** | The download loop: paste → pick → save → play offline | Save-for-offline, format choice, queue, progress, storage management | Its ads, its bundling of extractors, its hosted proxies |

## The matrix

Legend: ✅ shipped · 🟡 partial · ❌ missing · 🚫 deliberately not taking.

### Local-first (Lark's loop)

| Capability | Status | Where |
|---|---|---|
| Recursive library scan, incremental rescan | ✅ | `features/library/data/file_system_scanner.dart`, `media_store_*` |
| Six-tab library (Videos · Songs · Playlists · Folders · Artists · Albums) | ✅ | `features/library/presentation/main_screen.dart` |
| Folder view, hidden folders, `.nomedia` | ✅ | `video_folders_screen.dart`, `hidden_files_screen.dart` |
| Cover art (embedded + sidecar) | ✅ | `album_art_cache.dart` (+ `cover.jpg`/`folder.jpg` fallback) |
| Playback: queue, shuffle, 3-state repeat, seek, speed | ✅ | `core/audio/audio_handler.dart` |
| Minibar → full player motion | ✅ | `features/player/presentation/player_shell.dart` |
| EQ with presets | 🟡 | `features/equalizer` — wired on Android; desktop is a no-op |
| Video playback, fullscreen, landscape | ✅ | `features/video` |
| Sleep timer, theme/accent, density, font scale | ✅ | `features/settings` |
| Multi-select + bulk actions | ✅ | Songs tab + playlist detail (batch remove/add) |
| Lock screen / notification controls | ✅ | `audio_service` |

### Library model (Spotify's loop)

| Capability | Status | Where |
|---|---|---|
| Playlists: create, add, drag-reorder | ✅ | `playlist_detail_screen.dart` |
| Smart lists: Liked, Recently played, Continue listening | ✅ | `smart_tracks_screen.dart`, `continue_listening_screen.dart` |
| Search — local library | ✅ | `features/search` |
| Search — YouTube (NewPipe / yt-dlp) | ✅ | `features/streaming` |
| Playlist import — YouTube + Spotify | ✅ | `yt_dlp_online_playlist.dart`, `spotify_playlist.dart` |
| Playlist import - local `.m3u` / `.m3u8` | ✅ | `m3u_import.dart` (desktop; scans music folders) |
| Playlist export - playlist → `.m3u8` file | ✅ | `m3u_export.dart` (desktop; Playlist ⋮ → Export as M3U) |
| Device handoff (phone remote → desktop plays) | ✅ | `features/connect` (LAN + Supabase relay) |
| Identify - recognize music via the paired PC (shazamio) | 🟡 | MVP shipped: protocol, helper/recognizer, history, host gating + limits, Android mic, phone client, one-shot flow and screen (entry, progress, cancel, result card, recently heard, clear). Deferred: "Play on PC" and "Open track" (need host-side APIs); on-device unverified — [`M11-recognize-design.md`](M11-recognize-design.md) |
| Remote library - stream either device's files over the LAN, no copy | 🟡 | P1 browse, P2a server, P2b host wiring, P2c Android playback, desktop-client playback and phone-as-host done (`/media/` live, grants minted/revoked); PC client → phone host verified on device; Save offline (P4) open — [`M12-remote-library.md`](M12-remote-library.md) |
| Word-level lyrics (SyncLRC / TTML) + karaoke rendering + LRC fallback + online lookup | ✅ | `features/lyrics` (incl. `lyrics_metadata.dart` query cleanup), `lyrics_page.dart` |
| **Save YouTube audio for offline** | ✅ | `features/downloads` (desktop) |
| Discovery / recommendations / "made for you" | 🚫 | deliberately no algorithm; see below |
| "More from this artist" (uploader search) | ✅ | online action sheet → `/search?q=` |
| Radio / autoplay continuation | ❌ | — |
| Crossfade, gapless, ReplayGain | ❌ | `just_audio` supports some; no UI |
| Social, following, sharing | 🚫 | no server-side identity we want to own |

### Download loop (SnapTube's loop)

| Capability | Status | Where |
|---|---|---|
| Resolve a URL to playable audio | ✅ | `stream_resolver.dart` |
| Paste URL / import playlist | ✅ | search screen import sheet |
| **Download audio-only stream** | ✅ | `download_engine.dart` — `bestaudio`, no ffmpeg |
| Download queue + progress | ✅ | serial queue, `--newline` progress, cancel |
| Retry a failed / cancelled download | ✅ | one-tap requeue on the row (`DownloadEngine.retry`) |
| Pause/resume an in-flight download | ❌ | yt-dlp restarts; cancel + retry is the honest UI |
| Format / quality choice for downloads | 🚫 | best audio is the only sane default without ffmpeg |
| "Available offline" state on rows | ✅ | search row badge, `MediaSourceKind.downloaded` |
| Manage downloaded storage / delete | ✅ | `downloads_screen.dart` (size, delete, play) |
| Save video files | ❌ | needs muxing + ffmpeg; audio only today |
| Browser-embedded link capture | 🚫 | Android share-target is the honest version; no creepy capture |
| Android downloads (NewPipe) | ❌ | `yt_extractor` exposes no download API |

### Platform integrity

| Capability | Status | Where |
|---|---|---|
| Single-instance lock (desktop) | ✅ | `core/platform/single_instance.dart` |
| yt-dlp discovery + verified download + Tools screen | ✅ | `features/streaming/yt_dlp_binary.dart`, `yt_dlp_downloader.dart` |
| Album-art cache budget (256 MiB, LRU) | ✅ | `album_art_cache.dart` |
| Backup / restore (JSON) | ✅ | `features/settings/data/backup_service.dart` |
| Listening stats, media info | ✅ | `listening_stats_screen.dart`, `media_info_screen.dart` |
| Windows installer + first-run tools | 🟡 | `installer/spotilark.iss` — written, not yet compiled |
| Linux build target | ❌ | code is ready, no `linux/` runner |
| iOS | 🚫 (ours) | community port; see [`PLATFORMS.md`](PLATFORMS.md) |
| Web app | 🚫 | `dart:io` + local files make it a different product |
| Media keys / SMTC / tray (desktop) | ❌ | would make Windows feel native; needs packages (blocked offline) |
| M3U import | ✅ | Playlists tab → Import M3U (desktop) |
| Release script (analyze → test → build → setup → SHA-256) | 🟡 | `tool/build-release.ps1` — written, needs the SDK path to verify |
| On-device smoke checklist | ✅ | [`SMOKE-TEST.md`](SMOKE-TEST.md) — user-run, 13 Windows + 5 Android steps |
| Duplicate finder | ✅ | Settings → Duplicate files; groups by title/artist/length, hides copies |
| Audio editor | ❌ | v3 at the earliest |

## Deliberate exclusions (and why)

These are **decisions**, not backlog. Re-opening one needs a reason better than
"it would be cool".

1. **No hosted media.** No uploads, no proxies, no server-side transcoding. The
   app plays local files and direct stream URLs. This is the line that keeps a
   hobby project out of distribution trouble.
2. **No ads, no paid tier, no feature-gated donations.** The download feature
   must never be the thing money is exchanged for.
3. **No DRM.** Nothing touches Netflix/Spotify/Apple audio.
4. **No required account.** LAN Connect works signed out; Supabase is only for
   the optional relay.
5. **No algorithm.** Discovery, if built, is "more from this artist / related
   search", not a recommendation engine with a taste profile.
6. **No reverse engineering of Spotify or SnapTube.** See Method.
7. **No telemetry.** Diagnostics are copy-to-clipboard, user-initiated.

## The download slice — the one that matters

This is the biggest real gap and the only place where "SnapTube parity" is
literal. **Shipped in Session 33** (desktop).

**Key design fact:** yt-dlp can save the audio-only stream as-is — `.m4a` or
`.webm` bytes, no re-encode. **ffmpeg is not required.** Conversion and
tag-embedding would need it; playback does not. So the feature ships without a
70 MB encoder in the installer.

Shape (as built):

- `MediaSourceKind` gained `downloaded`; the id stays `youtube:<id>` and the
  file URI rides in `extras['streamUrl']`, so the player needs no new path.
- Downloads land in `<app support>/downloads/<videoId>.<ext>`, never in the
  user's music folders. Metadata is a small `index.json` (no drift migration).
- One queue, serialised. Each job is one `yt-dlp` process:
  `-f bestaudio[ext=m4a]/bestaudio/best --newline`, progress parsed per line.
- `findAudioFile` ignores `.part`/`.ytdl`, deletes stale partials, and adopts
  the finished file; a killed download never becomes playable.
- Deleting a download leaves the library row intact (it becomes online-only).
- Android has no download API in `yt_extractor`, so the action is desktop-only
  and the Downloads screen says why.

Acceptance criteria:

1. Download one song → appears in the queue → completes → plays with Wi-Fi off.
2. Kill the app mid-download → no partial file is treated as playable.
3. Delete the download → the song remains in playlists and plays online again.
4. No ffmpeg on PATH is required for any of the above.

## Discovery-lite — no algorithm

Spotify's loop includes discovery. The honest free version is not a
recommendation engine: it is **the search a person would run**.

- The online action sheet has **"More from <uploader>"**. It pushes
  `/search?q=<uploader>`, which pre-fills the query and searches at once.
- No taste profile, no watch history, no "because you listened to…".
- Related-artist or radio-style continuation would need a similarity source;
  until one exists, the uploader search is the feature.

## Playlist files from other players

A "3-in-1" player has to accept playlists people already own. The M3U reader
takes `.m3u` / `.m3u8` files found in the library folders, resolves each entry
against the tracks the scanner already indexed, and skips what is not there:

- Full paths, relative paths and `file://` URLs are all understood.
- When the path moved (playlist copied from another machine), a file name that
  matches exactly one library track counts as a match. Ambiguous names are
  never guessed.
- YouTube entries in the same file stay online entries, so a mixed playlist
  survives.
- Missing tracks are counted, not invented: the snackbar says "Imported 9 of 12
  tracks — 3 not in your library".
- Desktop only. Android's scoped storage would need a document picker this
  build does not ship; the row is absent there rather than broken.

## Order of work

| # | Slice | Why now |
|---|---|---|
| 1 | **Downloads** (above) | ✅ shipped — the missing core loop |
| 2 | **Installer + first-run tools** | 🟡 scripts written; needs Inno Setup + a Release build to verify |
| 3 | **Discovery-lite** | ✅ shipped — "More from <artist>" is an uploader search, no profile |
| 4 | **Desktop polish** | Media keys/SMTC, tray, drag-and-drop folders |
| 5 | **Publish hygiene** | ✅ GPLv3 `LICENSE`, `docs/PLATFORMS.md`, installer licence page |
| 6 | **v1.1 extras** | ✅ M3U import + M3U export + duplicate finder + smart lyrics chain; AI lyrics sync (BYOK) still open |

## Maintenance rule

When a slice lands, flip its row in this file in the same commit. A matrix that
drifts from the code is worse than no matrix — it becomes a wish list wearing a
status column.
