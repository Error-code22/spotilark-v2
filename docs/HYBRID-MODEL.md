# Hybrid model — local files, online YouTube, and the planned cloud/Connect layer

_Status: 2026-11-16. Hybrid search through `d14e6bc`; video resume-refresh
added the same day._
_This is the canonical description of how the offline library, YouTube streaming, and
the planned online layer fit together. It reconciles three sources: the predecessor
docs, the 2026-11-13 online design chat, and the shipped v2 code._
_Where this file conflicts with `M1`, `M2`, `M7`, `M10`, or the four predecessor docs,
this file wins for the hybrid model. The milestone docs remain detailed implementation
notes for their own slices._

---

## 0. Three layers, one source of truth

The project has three different records that all use the words "online",
"streaming" and "Connect". They are not the same thing.

| Layer | Date | What it is | How to treat it |
|---|---|---|---|
| Predecessor docs (`C:\src\spotilark-app\*.md`) | 2026-11-13 | The old app (`spotilark_app` v1.1.0+2): Provider, Supabase, Telegram, Connect, Render/yt-dlp | **Historical.** Source material, not the v2 plan |
| Online design chat (`lets talk, these 2 projects are all.txt`) | 2026-11-13 | The decisions for v2's online layer: NewPipe, desktop yt-dlp, R2, Telegram, Connect, data saver | **Design intent.** Not proof that something exists |
| Shipped v2 (`C:\src\spotilark`) | 2026-11-15/16 | The subset that was actually implemented | **Code is truth for behaviour** |
| This document | 2026-11-16 | Reconciliation of design and reality, with status | **Canonical for the hybrid model** |

The old four docs are not the online design. They describe the app the rewrite
replaced. The design chat explicitly says: **"Copy the logic, not the
architecture."** The chat is also not a specification of what shipped: it contains
a much larger wishlist, and the seven design docs it promised were never written.
This file replaces those seven docs with one record that separates *decided*,
*shipped*, *partial* and *not built*.

### Glossary

| Term | Meaning |
|---|---|
| **Local** | A library track with a real DB row and bytes on this device |
| **Online** | A YouTube item referenced by `youtube:<videoId>`; bytes arrive over the network |
| **Extraction** | One YouTube query returning metadata **and every rendition** for a video |
| **Stream URL** | A signed `googlevideo.com` URL, valid roughly 6 hours |
| **Cache** | The in-memory extraction cache. **Not** a download and not offline playback |
| **Download** | A permanent audio/video file on disk; plays with no network |
| **Connect** | The future pairing layer for remote control, handoff, and delegating work to a PC |
| **Send to PC** | A Connect action. It is not a playlist-import feature |
| **R2** | Planned Cloudflare blob storage for downloaded files and covers |
| **Telegram** | Planned backup copy of downloaded files, not a streaming CDN |
| **Online status** | A hint learned from real requests, never a mode switch |

---

## 1. The principle: one library, two origins for bytes

The app is not "offline mode" plus "online mode". It is one library, one queue,
one player, one set of playlists. An item's **origin** is data attached to the
item; it never decides the shape of the screen.

Two rules follow:

1. **A missing network must degrade, not reshape.** Local rows stay visible,
   playlists stay playable, the player stays the player. Only online rows change
   state.
2. **The offline v1 flows never touch the network.** Scan, library, local
   playback, local playlists, EQ, cached lyrics, video files. Nothing in the
   local path may wait on `StreamResolver`, `OnlineSearch`, or `yt-dlp`.

The test for a correct hybrid screen: a user cannot tell where a track came
from unless they look for the badge.

Do **not** introduce a global Online/Offline switch. If a user-facing control is
needed, it must be a constraint (Wi-Fi only, offline mode) or a filter
(All / Local / Online), never a second app shape.

---

## 2. Provenance is data

| Context | Local | YouTube | Downloaded (planned) |
|---|---|---|---|
| `MediaItem.id` | `content://media/external/audio/media/<id>` or a file path | `youtube:<videoId>` | `youtube:<videoId>` |
| Playlist `source_key` | `local:<trackId>` | `youtube:<videoId>` | `youtube:<videoId>` |
| Playable location | content URI / file path | `extras['streamUrl']` (session only) | `extras['localPath']` |
| Cache | file system | `StreamResolver` extraction cache (6 h, in-memory) | file system |
| Library actions (favorite, stats, resume row) | a real DB row | correctly "not a library track" | a real DB row when downloaded |

Rules:

- **Signed URLs are never persisted.** They live in `MediaItem.extras` and in the
  in-memory resolver cache. A DB row keeps ids and display metadata only.
- `youtube:<id>` is stable across restarts, so lyrics, queue identity and UI
  state can refer to an online item without a URL.
- `local:` / `youtube:` prefixes are the discriminator everywhere:
  `isOnlineMediaId()` in `lib/features/streaming/media_availability.dart`.
- Online items are **not** library rows. Favorites, play counts, media-info and
  resume-row actions are still no-ops for them. That is deliberate for now; it
  becomes real when downloads create a local row.

---

## 3. Search (unified since `d14e6bc`)

One query field. No segmented control, no "YouTube tab".

| State | What renders |
|---|---|
| Empty query | "Search everything" hint |
| Typing | Local results instantly; YouTube search debounced 450 ms, min 2 chars |
| Results | "In your library" section, then "On YouTube" section below it |
| Online loading | Small spinner in the "On YouTube" header; local rows untouched |
| Online error | Compact inline card ("YouTube is unreachable" + Retry) below local rows |
| Both empty | One "No matches" message, only after the online query finishes |

Import-playlist (`playlist_add`) and paste-link (`add_link`) are always in the
AppBar. Tapping an online result still asks **Play as audio (MP3)** or **Play
video (MP4)**; the choice does not change the library.

Typing invalidates any in-flight online request immediately (`_searchGeneration`),
so stale results can never land under newer text and a query cannot flash
"No matches" while its debounce is still pending. A successful online search
marks `onlineStatusProvider` available; a failure marks it unavailable.

The online section never replaces local results. That is the whole point of the
unified screen.

---

## 4. Rows, playlists and queues

- `SongTile.online` paints a 16 px cloud badge on the cover. Layout, padding and
  row height are unchanged; the badge is decoration, not a control.
- Mixed playlists are native: local and YouTube entries share one ordered table
  (`M10-playlists.md`), one drag-reorder model and one Play/Shuffle.
- `playPlaylistEntries` is progressive: the first row starts immediately, the
  filler keeps at most **two** entries queued ahead of the live index, and each
  online URL is minted only as it enters that window.
- A row that fails to resolve is **skipped**, not fatal. The filler reports it
  through `playbackNoticeProvider`
  (`lib/features/playback/data/playback_notice.dart`); reports are coalesced over
  1.2 s and `MainScreen` shows one snackbar:

  > Skipped an unavailable track.
  > Skipped 3 unavailable tracks.

  Local playback continues behind the message.
- An imported YouTube playlist stores **videoIds and display metadata only**.
  Stream URLs are resolved lazily when the row is about to play. Re-importing is
  manual; `source_url` is stored so a future re-sync has an address.

---

## 5. Availability, constraints and downloads

`lib/features/streaming/media_availability.dart`:

- `isOnlineMediaId(id)` — prefix check.
- `MediaSourceKind { local, online }` — where the bytes come from. A planned
  third case, `downloaded`, will mean "YouTube item with a local copy".
- `OnlineStatus { unknown, available, unavailable }` +
  `onlineStatusProvider` — a **hint** learned from real calls (today: search and
  resolution success/failure). It is never polled and never gates the local
  library.

Planned, in order:

1. `MediaSourceKind.downloaded` — a YouTube item with
   `extras['localPath']` prefers the local copy and needs no network.
2. **Stream only on Wi-Fi** and **Offline mode** as *constraints*: they gate
   resolution, not the widget tree. Offline mode disables online resolution;
   downloaded items still play.
3. Per-item/per-playlist **Download** as the bridge that moves an online
   playlist toward offline capability.

None of the three is built yet.

---

## 6. Playback pipelines

### 6.1 Audio (just_audio)

```
search result / playlist row
  → StreamResolver.resolveAudio(videoId, balanced128)
  → MediaItem(id: youtube:<id>, extras['streamUrl'])
  → PlaybackHandler.setQueueAndPlay
```

- A search result plays one track and replaces the queue. A playlist uses the
  progressive filler described in §4.
- **Expiry:** `PlaybackHandler` records `_sourceResolvedAt`. On `play()` after a
  pause older than **5 h 45 m** it re-resolves, reopens and seeks back to
  `_pausePosition`. A **5 h 30 m** timer auto-pauses first so the URL does not
  die mid-stream. `onAutoPaused` exists but has no UI yet.
- The resolver cache is an **in-memory extraction cache**: roughly 6 h from the
  extraction's `expiresAt`, with a 15-minute refresh margin. It is lost on app
  restart; that is acceptable because the next play re-extracts.
- `onRefreshSource` is wired in `lib/main.dart` for online audio. Audio
  resume-refresh **is shipped**.

### 6.2 Video (media_kit / libmpv — one URI)

```
/video with VideoArgs.onlineVideoId
  → StreamResolver.resolveVideo(videoId, quality)
  → media_kit engine.open(video.url)
```

- **Quality:** 360p / 480p / 720p / 1080p / Best, persisted as
  `settings.videoQuality` (`videoQualityProvider`). The chat discussed
  1440p/2160p, but the shipped enum stops at 1080p/Best; adding larger ceilings
  is a code change, not a doc change.
- **Audio in video:** YouTube's high-resolution DASH renditions are video-only.
  `selectVideoStream` therefore prefers a **muxed** rendition at or below the
  requested height (falling back to the best muxed at any height), because a
  lower-resolution muxed stream plays with audio while a taller video-only
  stream plays silently. `best` still picks the tallest stream.
- `resolveVideo` also returns a separate audio stream for video-only choices,
  but the media_kit layer opens only `video.url`; nothing merges the two URLs
  (libmpv accepts one URI). If no muxed rendition exists, the video plays silent.
- **Play as audio** hands the video's audio to just_audio at the current
  position and uses the video thumbnail as cover.
- Long videos use `h:mm:ss` labels (`652:26` becomes `10:52:26`).
- **Video expiry is wired.** The screen ages each online source from the
  extraction's `fetchedAt` (not from when the screen opened), auto-pauses at
  5 h 30 m, and on a resume at or after 5 h 45 m re-resolves with
  `forceRefresh`, opens paused, seeks back and then plays. A failed refresh
  shows the error overlay; its retry re-resolves for online sources.
  `isVideoSourceStale()` is the pure policy in
  `lib/features/video/data/video_source_expiry.dart`.
- **Quality switches preserve play/pause.** The new rendition is opened paused,
  seeked to the old position, and resumed only if the old one was playing.
  `VideoEngine.open` takes `play: false` for exactly this paused-open/seek/play
  sequence.

### 6.3 Long-form rule

The agreed behaviour is: never let a signed URL expire mid-playback. Prefer a
proactive refresh before expiry; if that is not practical, pause near expiry and
refresh on resume. Auto-pause is acceptable UX; silent failure is not.

Today:

- Audio: auto-pause at 5 h 30 m, stale refresh on resume at 5 h 45 m. Works.
- Video: the same 5 h 30 m / 5 h 45 m policy. Pause→resume after expiry
  re-resolves, seeks back and continues; a failed refresh is visible and
  retryable.
- No user-facing "your stream was refreshed" notice exists.

---

## 7. Stream resolution and caching

### 7.1 Platform matrix

| Platform | Extraction | Search | Playlist import | Downloads |
|---|---|---|---|---|
| Android | NewPipe via `yt_extractor` | yes | yes | **never runs yt-dlp**; delegated to a PC later |
| Windows / Linux / macOS | system `yt-dlp` | yes | yes | desktop yt-dlp, planned |
| iOS | post-v1 | post-v1 | post-v1 | post-v1 |
| Web | not supported | not supported | not supported | not supported |

Hard rules:

- **No Render, Railway, Cloud Run or self-managed resolver server.** The old
  app's hosted yt-dlp fallback is rejected.
- **Mobile never runs yt-dlp.** Android uses NewPipe; desktop uses the system
  binary.
- The extractor is an interface (`MediaExtractor`); `StreamResolver` owns the
  cache and quality policy. Backends only extract.

Code:

- `lib/features/streaming/media_extractor.dart` — backend interface.
- `lib/features/streaming/yt_extractor_media_extractor.dart` — Android.
- `lib/features/streaming/yt_dlp_media_extractor.dart` — desktop.
- `lib/features/streaming/stream_resolver.dart` — cache + quality policy.
- `lib/features/streaming/stream_url_cache.dart` — in-memory cache.
- `lib/features/streaming/stream_selection.dart` — pure rendition selection.

### 7.2 Cache rules

- Cache the **extraction** (metadata + all renditions), not just one URL.
- TTL is derived from the signed URL's `expiresAt`; the default refresh margin
  is 15 minutes.
- Concurrent requests for the same video share one in-flight future.
- `forceRefresh` exists for a manual retry and for a stale resume.
- The cache is **not persisted**. A restart starts empty.

### 7.3 Quality selection

- Audio: `AudioQuality { dataSaver32, dataSaver64, balanced128, high256 }`.
  Default is `balanced128`. Selection takes the highest bitrate at or below the
  ceiling, allows a 10% tolerance above it, prefers AAC on a tie, and falls back
  to the lowest stream if everything is above the ceiling (degrade, don't fail).
- There is **no user-facing audio-quality setting** yet. The enum is used by the
  resolver and the internal test screen.
- `high256` is declared but not reachable with the current `yt_extractor` 0.1.0
  path; true 256 kbps is deferred.
- Video: `VideoQuality { p360, p480, p720, p1080, best }`. The picker is in
  `video_more_sheet.dart`; the choice survives restarts.

---

## 8. The online design from the 2026-11-13 chat

This section records the decisions from the pasted chat. It is **design**, not a
claim that the code exists. §10 is the status table.

### 8.1 Backend and storage: Supabase + R2 + Telegram

The chosen shape:

```
Client
  ├─ Supabase: metadata, auth, playlists, liked songs, sync queue, Realtime relay
  └─ Cloudflare R2: audio/video blobs, covers, lyrics, backups
        ▲
        └─ Supabase Edge Function: presigned PUT/GET URLs
Telegram: backup copy of downloaded files
```

Why:

- R2 has no egress fees and a 10 GB free tier; overage is about $0.015/GB.
  Supabase Storage's 1 GB free tier is too small for audio.
- Supabase is the metadata/identity layer, not the blob store.
- Telegram is unlimited backup, but its Bot API has **no Range requests** and no
  CDN. It is not suitable for streaming or seeking.

Planned schema (compact):

- `tracks` — id, user_id, title, artist, album, duration, `r2_key`,
  `cover_r2_key`, `tg_file_id`, `storage_type`, file size.
- `playlists`, `playlist_tracks` (ordered), `liked_songs`.
- `sync_queue` — offline mutations waiting to be flushed.

Planned R2 layout:

```
r2://spotilark-prod/
  tracks/{userId}/{trackId}.{ext}
  covers/{trackId}_{size}.webp
  lyrics/{trackId}.lrc
  videos/{userId}/{videoId}.mp4
  backups/{userId}/{timestamp}.json
```

Storage rules from the chat:

- **Deduplicate by SHA-256 content hash.** One physical object per identical
  audio file, reference-counted per user/track. This stretches the free tier.
- **Do not run multiple R2 accounts** to dodge limits. It violates Cloudflare's
  terms and creates an operational mess. Pay the small overage instead.
- **Do not stitch "15 s from R2 + the rest from Telegram".** Telegram cannot
  range-request, the seam glitches, and the complexity is not worth 10 GB.
- Cloudinary was considered as a streaming backup and **rejected** for this
  purpose because its free bandwidth is not comparable to R2. It may return
  later for image transforms, not audio streaming.
- Cover art should be resized before upload (WebP, ~300×300) to keep objects
  small.

Status: **not built.** `lib/config/app_config.dart` contains unused Supabase,
Render, Cloudflare, Telegram and Cloudinary keys (including a dead
`https://spotilark-api.onrender.com` default). There is no Supabase package in
`pubspec.yaml` and no upload/sync code.

### 8.2 Downloads and "Send to PC"

The agreed split:

- **Streaming** uses a signed URL and the extraction cache. It is not a download.
- **Downloading** means a permanent file:
  - Desktop: `yt-dlp` with metadata, cover, chapters and optional SponsorBlock.
  - Mobile: **never** runs yt-dlp. It asks a paired desktop through Connect
    ("Send to PC"). The desktop downloads, uploads to R2/Telegram, writes
    Supabase metadata, and notifies the phone.
- If no PC is paired, mobile can still stream; it cannot download.
- Downloads should prefer a **muxed** MP4 rendition so the file has audio.

Status: **not built.** The online action sheet has no active "Send to PC" item;
its comment reserves that action for the Connect/pairing layer.

### 8.3 Connect

Connect is the future pairing layer. It is **not** a playlist-import feature and
must not leak into the offline path.

Goals:

1. Remote control: phone controls desktop playback.
2. Delegation: phone asks desktop to resolve or download with yt-dlp.
3. Handoff: move playback from one device to another at the same position.
4. Multi-device state: queue, shuffle, repeat and volume stay in sync.

Transport:

- **LAN WebSocket** for same-network, low-latency control. The old app used port
  8787; keep the port configurable.
- **Supabase Realtime relay** for internet pairing, so the phone can reach a PC
  at home from another network. No self-hosted relay server.

Pairing and security:

- QR code or six-digit code → handshake → per-device token.
- Encrypt the LAN channel (Noise XK was the chat's proposal) and never send
  plaintext credentials. Relay traffic relies on Supabase auth plus the device
  token.
- Pairing is explicit and revocable; unpair clears the stored token.

Protocol:

- Versioned messages, capability negotiation on hello, then:
  `pair`, `ytSearch`, `ytResolve`, `downloadRequest`, `downloadProgress`,
  `downloadComplete`, `statePatch`, `tick`, `control`, `coverRequest`.
- `statePatch` carries full state; `tick` carries position at ~250 ms.
- Start with JSON for speed of implementation; protobuf is an optimization, not
  a requirement.

Planned shape (do not port the old Provider/God object):

```
lib/features/connect/
  domain/
    connect_service.dart        Riverpod Notifier; owns pairing + state
    connect_protocol.dart       versioned message types
    playback_handoff.dart       state transfer + seek + play
    crdt_queue_sync.dart        later, for collaborative queues
  data/
    lan_transport.dart          WebSocket
    relay_transport.dart        Supabase Realtime
    crypto/noise_session.dart   later, if LAN encryption lands
  presentation/
    providers/connect_providers.dart
```

Guardrails:

- `ConnectService` is a Riverpod provider, not a static singleton.
- Transports are interfaces with fake implementations for tests.
- Connect must never block local playback. If unavailable, hide or disable its
  actions with a clear explanation.
- "Send to PC" lives here. Playlist import does not depend on Connect.
- The first useful slice is **pair + remote control + desktop yt-dlp resolve**;
  handoff and CRDT are later.

Status: **not built.** There is no `connect/` feature directory, no pairing UI,
no transport, and no download delegation.

### 8.4 Playlist import

The agreed model:

- Import a YouTube / YouTube Music playlist → store **videoIds + metadata**, not
  files and not stream URLs.
- Resolve each item lazily when it is about to play.
- Spotify: paste a playlist URL → fetch the track list → match each
  "artist - title" to a YouTube videoId → store those references.
- A playlist is a set of references; downloading is a separate user action.

What shipped:

- YouTube playlist import on Android (NewPipe) and desktop (yt-dlp flat
  playlist).
- Mixed local/YouTube playlist rows and progressive playback.
- Spotify import **desktop only, experimental**: `yt-dlp` reads metadata, then
  each track is matched to YouTube. Stock `yt-dlp 2026.06.09` has no Spotify
  extractor, so expect `Unsupported URL` unless a plugin/build adds one.
- No mobile Spotify path and no private YouTube Music import.

Viable Spotify upgrades (neither implemented):

1. Loginless HTML/`__NEXT_DATA__` scrape of a public playlist — first ~100
   tracks, no account, no API key.
2. Official Web API with PKCE — private playlists and Liked Songs; free
   developer app, but dev-mode is capped at 25 users.

Do not decrypt Spotify audio or bypass DRM. The app plays YouTube, not Spotify;
the import only maps references.

### 8.5 Data saver and 256 kbps

The chat's bandwidth ladder:

| Mode | Target | Approx. data/hour | Notes |
|---|---|---|---|
| Ultra low | 32 kbps Opus | ~15 MB | For 2G/EDGE and very bad Wi-Fi |
| Low | 64 kbps Opus | ~30 MB | Better than 64 kbps AAC |
| Normal | 128 kbps AAC | ~60 MB | Default |
| High | 256 kbps Opus | ~120 MB | Requires YouTube Premium cookies + PO token |

The idea was a "Data Saver Mode" for connections under ~1 Mbps: audio-only
default, 32/64 kbps choices, download-on-Wi-Fi-only, and a low video quality.
This is still a good differentiator, but it is **not built**:

- The `AudioQuality` enum exists and selection respects a ceiling.
- There is no settings UI, no persisted audio-quality choice, and no
  Wi-Fi-only download policy.
- `high256` is unreachable because the current `yt_extractor` path does not pass
  cookies/PO tokens. The chat's cookie-import flow is design-only.
- Video quality selection **is** shipped, which covers the most common mobile-data
  concern.

### 8.6 Video: never silent, never video-only

The chat's rule: a user who opens a video must get audio and video, never a
silent video-only DASH stream. The old app could merge separate tracks with
ExoPlayer; v2 uses media_kit/libmpv, which accepts one URI. The shipped
mitigation is to prefer a muxed rendition at or below the requested height, and
to fall back to the best muxed stream. This can lower resolution, but it keeps
audio.

If a future engine supports merging two URLs, the separate audio track returned
by `resolveVideo` becomes useful. Until then, do not claim "combined A/V" for
every video.

### 8.7 Extras that were considered

The chat's "add it all" list included playback handoff, collaborative playlists,
Last.fm scrobbling, Android Auto/CarPlay, Chromecast/DLNA, smart shuffle, a
10-band EQ, sleep timer, ringtone cutter, tag editor, and backup/restore. That
was a wishlist, not a v2 scope commitment. Some offline equivalents already
exist (EQ, sleep timer); the rest are post-v1. Do not treat their presence in
the chat as evidence that they are part of the hybrid layer.

---

## 9. Rejected or deferred

| Option | Verdict | Why |
|---|---|---|
| Render / Railway / Cloud Run resolver | **Rejected** | No managed server; on-device extraction is enough |
| Bundled `yt-dlp` on mobile | **Rejected** | No Python/FFmpeg; NewPipe is the mobile path |
| Cloudinary for audio streaming | **Rejected** | Free bandwidth does not match R2; not a CDN substitute |
| Multiple R2 accounts | **Rejected** | ToS violation and operational risk; pay overage |
| Telegram 15 s + R2 stitching | **Rejected** | Bot API has no Range; seam glitches; too complex |
| Global Online/Offline mode | **Rejected** | One library; use constraints/filters instead |
| Spotify audio decryption / DRM bypass | **Rejected** | Not needed; playback is YouTube-based |
| 256 kbps for now | **Deferred** | `yt_extractor` 0.1.0 cannot pass cookies/PO tokens |
| Video-only playback | **Rejected as UX** | Prefer muxed; silent video is a bug, not a mode |
| Seven separate design docs | **Not written** | This file replaces them with a status-aware record |

Cleanup pending: remove or clearly mark the unused cloud keys in
`lib/config/app_config.dart` so nobody assumes the backend exists.

---

## 10. Status table

Legend: **Shipped** = in the code and tested; **Partial** = some path works;
**Not built** = design only; **Deferred/Rejected** = deliberately not now.

| Capability | Status | Evidence |
|---|---|---|
| Unified local + YouTube search | **Shipped** | `d14e6bc`, `search_screen.dart` |
| Online row cloud badge | **Shipped** | `song_tile.dart`, `playlist_detail_screen.dart` |
| Mixed local/YouTube playlists | **Shipped** | `b6b7397`, `M10-playlists.md` |
| Progressive queue (2 ahead) | **Shipped** | `playlist_playback.dart` |
| Coalesced skip snackbar | **Shipped** | `d14e6bc`, `playback_notice.dart` |
| Android NewPipe streaming | **Shipped** | `e95384b`, `yt_extractor_media_extractor.dart` |
| Desktop yt-dlp streaming | **Shipped** | `yt_dlp_media_extractor.dart` |
| 6 h extraction cache | **Shipped** (in-memory) | `stream_url_cache.dart` |
| Audio resume-refresh | **Shipped** | `1d356fc`, `audio_handler.dart`, `main.dart` |
| Video resume-refresh | **Shipped** | `video_source_expiry.dart`, `video_player_screen.dart` |
| Online video playback | **Shipped** | `c8d7141`, `b4154ab`, `video_player_screen.dart` |
| Video quality picker (360–1080/Best) | **Shipped** | `video_more_sheet.dart`, `videoQualityProvider` |
| Play as audio at current position | **Shipped** | `video_player_screen.dart` |
| `h:mm:ss` long labels | **Shipped** | `2d3525e`, `format.dart` |
| YouTube lyrics for online item | **Shipped** | `dbf914b`, `lyrics_providers.dart` |
| YouTube playlist import | **Shipped** | `yt_*_online_playlist.dart` |
| Spotify import | **Partial** — desktop only, experimental | `spotify_playlist.dart`, `844e291` |
| Audio data-saver UI | **Not built** | enum exists; no settings surface |
| True 256 kbps | **Deferred** | `yt_extractor` 0.1.0 |
| Downloads / offline saves | **Not built** | no download feature |
| Supabase + R2 + Telegram storage | **Not built** | dead config only |
| Connect / pairing / Send to PC | **Not built** | no `connect/` feature |
| Playback handoff / CRDT / Last.fm / car / cast | **Not built** | chat wishlist |
| Wi-Fi-only / offline-mode constraints | **Not built** | planned in §5 |
| Favorites/stats/media-info for online | **Not built** | online items are not library rows |
| Playlist re-sync | **Not built** | manual re-import only |

---

## 11. What ships today (2026-11-16)

- One library, unified search: local rows instantly, YouTube rows inline after a
  450 ms debounce.
- YouTube audio playback from search; one track replaces the queue.
- Mixed local/YouTube playlists, YouTube import, progressive playback, and
  skip-with-snackbar.
- YouTube video via media_kit, with 360/480/720/1080/Best quality, play-as-audio,
  YouTube lyrics, and `h:mm:ss` labels.
- Audio and video stream refresh on stale resume; video quality switches
  preserve play/pause.
- Spotify playlist import on desktop as an experimental yt-dlp + YouTube-match
  path; expect `Unsupported URL` on a stock yt-dlp.
- The offline v1 library, local playback, EQ, settings, local playlists, local
  video and cached lyrics continue to work with no network.

---

## 12. Known gaps — do not assume these work

1. **Video-only DASH** — if no muxed rendition exists, video plays silent; the
   separate audio URL is not merged.
2. **Downloads / offline saves** — absent. An imported playlist is metadata only.
3. **Wi-Fi-only / offline mode** — absent.
4. **Backend/storage** — Supabase, R2 and Telegram are design only; the config
   keys are unused.
5. **Connect** — absent. No pairing, no remote control, no Send to PC.
6. **Data saver** — no audio-quality UI; 256 kbps unreachable.
7. **Spotify** — mobile path absent; desktop path unverified and dependent on a
   non-stock yt-dlp for Spotify URLs.
8. **Online library actions** — favorites, play counts, media-info and resume-row
   are no-ops.
9. **Playlist re-sync** — `source_url` is stored, but re-import is manual.
10. **Video quality ceiling** — the shipped enum stops at 1080p/Best; 1440p/2160p
    were discussed but are not options.
11. **Auto-pause notice** — `onAutoPaused` exists but has no UI.
12. **Cache persistence** — the 6 h extraction cache is in-memory only.

---

## 13. Next order

1. **Connect v1** (next major): pairing + LAN transport + remote control +
   desktop yt-dlp resolve/download delegation. Start with fake transports and a
   protocol test; handoff and CRDT come later. This is where "Send to PC" lands.
2. **Downloads bridge**: desktop yt-dlp to app storage; store `localPath`; prefer
   local bytes over a stream; downloaded badge.
3. **Backend/storage**: Supabase metadata, R2 presigned URLs, Telegram backup,
   SHA-256 dedup, offline sync queue.
4. **Constraints**: Wi-Fi-only and offline mode; downloaded items stay playable.
5. **Data saver + 256 kbps**: settings UI, bitrate ceiling, cookie/PO-token path
   when `yt_extractor` supports it.
6. **Spotify mobile**: loginless scrape first; PKCE optional for private/Liked
   Songs; then playlist re-sync.

The order is intentional: Connect unlocks downloads, downloads unlock true
offline, and the backend/storage layer is only useful once there is something to
store.

---

## 14. Document map

| File | Role |
|---|---|
| `docs/HYBRID-MODEL.md` | **This file.** Canonical hybrid model + status |
| `docs/M1-stream-resolver.md` | Resolver internals: extraction, cache, selection |
| `docs/M2-online-search.md` | Search UI and backends (note: its segmented-control section is superseded by §3 here) |
| `docs/M7-video-design.md` | Video screen and media_kit details |
| `docs/M10-playlists.md` | Mixed playlists and progressive playback |
| `C:\src\spotilark-app\ARCHITECTURE.md` | **Historical** predecessor architecture |
| `C:\src\spotilark-app\FEATURE_MAP.md` | **Historical** feature → code map |
| `C:\src\spotilark-app\FILE_STRUCTURE.md` | **Historical** file inventory |
| `C:\src\spotilark-app\QUICKSTART.md` | **Historical** setup/schema manual |
| `lets talk, these 2 projects are all.txt` | The 2026-11-13 online design chat (design intent, not a spec) |

When a milestone doc and this file disagree about the *hybrid model*, this file
wins. When they disagree about an implementation detail inside their own slice,
the milestone doc is the deeper reference — unless the code says otherwise.
