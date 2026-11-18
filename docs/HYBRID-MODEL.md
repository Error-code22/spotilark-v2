# Hybrid model — local files, online YouTube, and the cloud/Connect layer

_Status: 2026-11-17. Hybrid search through `d14e6bc`; video resume-refresh
added the same day, followed by Connect v1 (LAN pairing, remote control and
desktop resolve delegation), LAN QR pairing, and the account-based Supabase
relay (same account on both devices, PC approval per phone, LAN-first
routing)._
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
| **Connect** | The remote-control layer for remote control and delegating work to a PC; LAN (account-free) and the account-based Supabase relay are shipped |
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

### 6.0 Local audio: one engine, two source URIs

The local library is one library on every platform. Only the **source URI**
and the **id behind it** differ, and both are produced by one seam:

```
local track row
  → TrackSourceResolver.resolve(id, folderPath, fileName)
  → MediaItem(id: <the source URI>, extras['trackId': <the library id>])
  → PlaybackHandler.setQueueAndPlay
```

| | Android | Desktop (Windows/Linux) |
|---|---|---|
| Source URI | `content://media/external/audio/media/<id>` | `file://<folder>/<name>` |
| Library id | MediaStore `_ID` | path hash (FNV-1a, 53-bit) |
| Engine | just_audio / ExoPlayer | just_audio / **media_kit** (`just_audio_media_kit`) |

- `just_audio` has **no** Windows/Linux backend of its own.
  `just_audio_media_kit` plugs media_kit into just_audio on desktop, so there
  is still exactly **one** music engine and **no extra native binaries** — the
  libmpv the video engine already loads does the work.
- The library id travels in `MediaItem.extras['trackId']`, **not** parsed out
  of the URI: a `file://` URI ends in the file NAME, so it cannot be parsed
  back into an id. The URI is still parsed as a fallback for items built
  before this existed.
- Every "is this the song that is playing?" check in the UI goes through
  `trackSourceId(ref, track)`, so the check and the queue can never disagree.
- The **scan** is a seam too (`LibraryScanner`): MediaStore on Android, a
  pure-Dart folder walker on desktop. See `docs/M1-library-design.md`.
- Desktop cover art comes from the **app data** cache the scanner filled
  while reading the tags; Spotilark never writes into the user's music
  folders.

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

Status: **not built.** `lib/config/app_config.dart` contains unused Render,
Cloudflare, Telegram and Cloudinary keys (including a dead
`https://spotilark-api.onrender.com` default). There is no upload/sync code.
The Supabase key pair is no longer unused: the pure-Dart `supabase` package is
in `pubspec.yaml` and backs the Connect account + relay slice (§8.3.1); no
other feature uses it yet.

Project wiring (2026-11-16): the repo now has `supabase/config.toml` and is
**linked to `spotilark-v1`** (`zmvnvhbbejmsiglcueim`, eu-west-1). The `.env`
`SUPABASE_URL`/`SUPABASE_ANON_KEY` match that project's anon key exactly. The
CLI link is metadata-only (no database password), so schema changes go through
the Management API instead of `db push`; that is also how the audit below ran.

Project audit (2026-11-17, via Management API SQL):

- `public` holds 18 tables with RLS enabled, including the predecessor's
  `profiles`, `devices` (playback state, `channel_secret`, `is_linked`),
  `connect_secrets`, `tracks`, `playlists`, `liked_songs`, `messages`,
  `friends`/`friendships`, `shares`, `play_events`, `feedback`,
  `user_*` tables.
- Migration history has only 3 legacy rows (`20250803124220/40/57`); those SQL
  files are not in the repo, so `db pull`/`db push` cannot reconstruct history
  without the DB password.
- `realtime.messages` has RLS enabled with no policies initially;
  `realtime.topic()` exists. The `supabase_realtime` publication was empty.
- Storage: one public `avatars` bucket. Auth: 6 email users, 21 sessions, 0
  anonymous; email sign-up with autoconfirm.
- **Anonymous sign-ins are disabled** (`external_anonymous_users_enabled =
  false`), email sign-up stays autoconfirmed, and the account-based Connect
  relay migrations are applied and recorded (see §8.3.1).
- `presence_enabled` is `false` on the project's Realtime config; do not build
  presence-based presence detection.

The REST root still returns 401 for the anon key, so `public` is not exposed
through PostgREST by accident.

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

Status: **not built.** Connect v1 can delegate a stream *resolve* to the
desktop, but there is no `downloadRequest`/progress/complete flow and the action
sheet has no "Send to PC" item yet.

### 8.3 Connect

Connect is the remote-control layer. It is **not** a playlist-import feature and
must not leak into the offline path. It has two transports over one protocol:
**LAN** (shipped, account-free) and **Relay** (shipped 2026-11-17, account
required). The larger goals below remain future slices.

Shipped LAN (phone ↔ desktop, same network):

- **Roles.** The desktop hosts; Android is the client. The mode is chosen from
  the platform, so the phone never opens a listener and the PC never tries to
  dial out.
- **Transport.** `ws://<host>:8787/connect`, configurable port, manual IP entry.
  The host binds IPv4 and shows every LAN address. There is no mDNS discovery.
  The relay is a second transport with the same JSON protocol; see §8.3.1.
- **Pairing.** One host-wide six-digit code, single-use, valid for 5 minutes,
  five wrong attempts maximum. Success, expiry or attempt exhaustion rotates the
  code immediately. The phone stores a 256-bit bearer token (base64url); the PC
  stores the token per device and compares codes/tokens in constant time.
  Revoking a phone drops its live session and invalidates the token.
- **QR pairing (LAN + optional relay).** The host renders a QR code next to the
  pairing digits, encoding
  `spotilark://connect?v=1&host=<lan-ip>&port=<port>&code=…&exp=…&hid=<host-id>`
  and, when the relay is running, `relay=<channel-uuid>` and
  `rtoken=<64 lowercase hex>`. The relay token is minted by the database,
  lives 10 minutes, works once and is never a long-lived secret; rotating the
  LAN code rotates the relay token too. The Android client scans it with
  `mobile_scanner`, validates the payload in pure Dart (`connect_qr.dart`) and
  pairs without typing; manual IP + code stays as the fallback. Camera
  scanning is Android/iOS only (`mobile_scanner` has no Windows plugin).
- **Protocol.** A JSON envelope `{v:1, type, payload}`. The client sends `hello`
  first; the host answers `pairRequired`, `paired` or `welcome`. Commands are
  `play`, `pause`, `seek`, `next`, `previous`; `playOnline` carries the YouTube
  id plus a metadata hint so the PC does not re-search. State snapshots use a
  monotonically increasing `stateSeq`, pushed after every command and on a 1 s
  tick while an authenticated LAN phone is connected. Relay phones are
  throttled to one frame per 4 s; every command still forces an immediate
  frame. Clients ignore stale sequences.
- **Remote control UI.** Connect has its own Settings screen. The phone shows
  the host's now-playing item, a seek bar, transport buttons and the host name;
  the PC shows the code, addresses, live peers and paired phones.
- **Play on PC.** While paired and connected, the YouTube action sheet gains a
  `Play on <host>` action. The desktop resolves and plays the item locally
  through its own yt-dlp path.
- **Resolve delegation.** The protocol and host bridge expose `resolve` so a
  phone can ask the desktop for a stream URL. v1 proves this path; no user
  action consumes it until the downloads slice.
- **Non-blocking by construction.** Host and client are Riverpod `Notifier`s
  with injectable transports, clock and random source. Socket work is
  asynchronous, a slow extraction cannot block local playback, and fakes drive
  the tests without opening ports.

Shipped relay (phone ↔ desktop, different networks, 2026-11-17):

- **Accounts.** Remote Connect needs an email/password account on both sides.
  The account layer is pure Dart on the `supabase` package (no
  `supabase_flutter`, no native plugin) and lives in `lib/core/auth/`. LAN
  Connect and the offline v1 library stay account-free and fully functional
  while signed out.
- **Same account in v1.** The PC owns the relay channel; the phone must use
  the same account. A different account cannot redeem the pairing token and
  cannot join the channel. Cross-account invites are a later slice.
- **PC approval.** The QR token redeems into a `pending` membership. The PC
  shows the phone in a "Waiting for approval" list with **Allow**/**Deny**;
  only `active` members may subscribe to the private topic or send frames.
  The host polls pending members every 2 s and the phone polls its approval
  state every 2 s. Every new phone needs an explicit PC approval, and a new
  sign-in session needs a fresh QR plus a new approval.
- **Routing.** LAN is preferred; the relay is the fallback when the LAN
  address is unreachable or the LAN socket fails. The connected card shows
  **Local** or **Relay** so the user always knows which path is live. Signing
  out stops remote control but leaves the LAN listener untouched.
- **Relay transport.** Supabase Realtime private Broadcast on the topic
  `connect:<channel-uuid>`, carrying the same Connect frames as JSON. The
  relay API is an injectable interface (`ConnectRelayApi`) so controllers and
  tests never touch Supabase directly, and the relay never blocks local
  playback or the LAN listener.

Guardrails (all upheld):

- Controllers are providers, never static singletons.
- Transports are interfaces with in-memory fakes.
- Connect must never block local playback. If unavailable, its actions are
  hidden or disabled with an explanation.
- "Send to PC" will live here. Playlist import does not depend on Connect.

Remaining limitations (v1):

- **LAN traffic is plaintext.** The bearer token and playback state cross the
  wire unencrypted. Use trusted Wi-Fi only. Noise/QUIC-style encryption and
  pinned keys are **not built**. The relay path is encrypted by TLS, but it
  is still the same account-only trust model.
- **No handoff or CRDT queue sync.** v1 is remote control plus resolve
  delegation. Moving playback position between devices and collaborative queues
  are later.
- **No download delegation.** `downloadRequest`/progress/complete do not exist,
  so "Send to PC" downloads are **not built**.
- **No discovery, one host.** QR pairing removed the typing, but there is still
  no mDNS/device discovery and the client keeps one saved host at a time. The
  QR embeds a LAN address as the preferred route; the relay channel id is the
  fallback for when that address is unreachable.
- **Host keeps listening until disabled.** Leaving the Connect screen does not
  stop the listener; the toggle (or quitting the app) does. A Windows firewall
  prompt may be required on first use.

Shape (do not port the old Provider/God object):

```
lib/core/auth/
  account_gateway.dart               account interface + user model
  supabase_account_gateway.dart      pure-Dart Supabase email/password auth
  account_providers.dart             Riverpod account state
lib/features/connect/
  domain/
    connect_models.dart           snapshots, pairings, constants
    connect_protocol.dart         versioned message types + validation
    connect_host_controller.dart  pairing, auth, commands, broadcasts
    connect_client_controller.dart pair/reconnect, ordered frames, resolve
    connect_playback_bridge.dart  playback seam
    connect_relay_models.dart     channel/member/pairing models
    playback_handoff.dart         later
    crdt_queue_sync.dart          later
  data/
    connect_store.dart            settings/token persistence
    connect_transport.dart        transport interfaces
    lan_connect_transport.dart    dart:io WebSocket
    relay_connect_transport.dart  Supabase Realtime client/host transports
    connect_relay.dart            ConnectRelayApi + RPC-backed service
    fake_connect_transport.dart   in-memory test network
    connect_providers.dart        Riverpod wiring
    playback_handler_connect_bridge.dart
  presentation/
    connect_screen.dart           host + client panels
    connect_sign_in.dart          reusable email/password sign-in card
```

Status: **LAN v1 + account relay shipped** (on-device QR scan and the final
device round-trip still need a manual restart of the two `flutter run`
instances). Tests: `account_gateway_test.dart` (15), `connect_qr_test.dart`
(17), `connect_store_test.dart` (16), `connect_sign_in_test.dart` (9),
`connect_service_test.dart` (29), `connect_screen_test.dart` (9); the whole
suite is 368 passing tests. The relay database was verified separately through
the Management API with role simulation (see §8.3.1).

#### 8.3.1 Relay backend + client (database applied 2026-11-17)

The remote-control path for phone and PC on **different networks**. No inbound
ports and no self-hosted relay: both sides talk to Supabase Realtime.

- **Schema.** Three migrations are applied to `spotilark-v1` and recorded in
  `supabase_migrations.schema_migrations`:
  - `20261116121500_connect_relay.sql` — the original tables and RLS skeleton
    (channels, members, commands, state, private-topic policies). It still
    carries the legacy `connect_relay_commands`/`connect_relay_state` tables;
    the shipped transport uses Broadcast frames, not those queues.
  - `20261117120000_connect_accounts.sql` — account-owned channels and
    approval: the `secret` column is dropped, `connect_relay_channels` gains
    `host_device_id` (one live channel per owner + PC device), members gain
    `status` (`pending`/`active`/`blocked`), `email` and `approved_at`, and
    `connect_relay_pairings` stores only SHA-256 hashes of 10-minute,
    single-use tokens.
  - `20261117130000_connect_session_binding.sql` — members gain `session_id`
    and the topic/member helpers require an `active` row for the **current**
    auth session, so a new sign-in session needs a fresh QR and a new PC
    approval.
  - RPCs (all `SECURITY DEFINER`, `search_path = public, pg_temp`):
    `connect_relay_create_channel`, `connect_relay_ensure_host_member`,
    `connect_relay_create_pairing`, `connect_relay_redeem_pairing`,
    `connect_relay_approve_member`; helpers `connect_relay_is_member(uuid)`
    and `connect_relay_topic_allowed(text)` back the RLS policies without
    recursion.
- **Security model.** There is no long-lived channel secret any more. The QR
  carries a channel uuid plus a short-lived, single-use pairing token that is
  redeemed into a `pending` membership; only the PC can approve it, and only
  `active` members of the same account and auth session pass
  `connect_relay_topic_allowed`. The Realtime topic is `connect:<channel_id>`
  (private Broadcast); `realtime.messages` keeps the `relay topic read` /
  `relay topic send` policies, and non-`connect:` topics are refused.
- **Identity.** Remote Connect requires a real email/password account on both
  sides. Anonymous sign-ins are **disabled** on the project
  (`external_anonymous_users_enabled = false`); the six existing email users
  were preserved. LAN Connect and the offline v1 library never touch auth.
- **App client.** `lib/core/auth/` (pure-Dart Supabase auth),
  `lib/features/connect/data/connect_relay.dart` (the `ConnectRelayApi`
  facade over the RPCs) and `lib/features/connect/data/relay_connect_transport.dart`
  (client + host Realtime transports and the composite LAN+relay host) are
  shipped. The host polls memberships every 2 s, the phone polls approval
  every 2 s, and relay state frames are throttled to one per 4 s while
  commands force an immediate frame.
- **Verified 2026-11-17.** The original Relay backend was verified with the
  official `realtime_client` 2.9.0 (member/non-member subscribe, broadcast
  delivery, Postgres Changes, RLS with `SET ROLE authenticated` + JWT
  claims). The account model was then verified through the Management API
  with role simulation: **19/19** checks passed for v2 (create channel, redeem
  → pending, approve → active, different account refused, used/expired token
  refused, deny → blocked, owner-only RPCs, limits, anon access denied) and
  **18/18** for v3 (session binding: pending phone is refused while the host
  session passes, approval activates only the current session, a new session
  must be re-approved). All test rows were removed; six email users remain and
  anonymous sign-ins stay disabled.
- **Caveats.**
  - `presence_enabled` is `false` on this project, so the relay must not
    depend on Presence (Broadcast only).
  - `realtime.messages` is range-partitioned by day; if the project is idle
    across a date boundary the first join can fail with `MissingPartition`
    until the Realtime service creates the new partition (observed once,
    self-healed on the next connect).
  - The helpers require the `session_id` JWT claim. If a token has no
    `session_id`, relay access fails closed.
  - Owner RPCs stay account-scoped, so a modified client running under the
    same account is not a hard boundary against the owner; the app enforces
    the per-phone approval and the session binding, and invites are a later
    slice.
  - LAN remains the preferred transport; the relay is the fallback.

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
| LAN encryption (Noise) for Connect | **Deferred** | LAN stays trusted-Wi-Fi plaintext; the relay path is account-gated and TLS-protected |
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
| Supabase + R2 + Telegram storage | **Partial** — schema inspected, relay migrations applied | `supabase/migrations/20261117120000_connect_accounts.sql`, `20261117130000_connect_session_binding.sql`; R2/Telegram not built |
| Connect pairing + LAN remote control | **Shipped** | `connect_host_controller.dart`, `connect_client_controller.dart`, `connect_screen.dart` |
| Connect QR pairing (LAN + relay fields) | **Shipped** | `connect_qr.dart`, `connect_qr_image.dart`, `connect_qr_scanner.dart` |
| Play on PC (remote play) | **Shipped** | `online_track_action_sheet.dart`, `playback_handler_connect_bridge.dart` |
| Connect resolve delegation | **Shipped** (protocol only) | `connect_protocol.dart`, `PlaybackHandlerConnectBridge.resolve` |
| Connect account layer (email/password, pure Dart) | **Shipped** | `lib/core/auth/*`, `test/account_gateway_test.dart` |
| Connect relay backend (DB, RLS, Realtime) | **Shipped** | account + session-binding migrations; verified with role simulation |
| Connect relay client / QR relay pairing / PC approval | **Shipped** (code) — device round-trip pending | `connect_relay.dart`, `relay_connect_transport.dart`, `connect_screen.dart` |
| Send to PC downloads / handoff / CRDT | **Not built** | later Connect slices |
| Playback handoff / CRDT / Last.fm / car / cast | **Not built** | chat wishlist |
| Wi-Fi-only / offline-mode constraints | **Not built** | planned in §5 |
| Favorites/stats/media-info for online | **Not built** | online items are not library rows |
| Playlist re-sync | **Not built** | manual re-import only |
| Desktop local library (scan, tags, `file://` playback, cover cache) | **Shipped** (code) — device pass pending | `file_system_scanner.dart`, `audio_metadata.dart`, `track_source.dart`, `scan_roots.dart` |
| Desktop music-folder picker | **Partial** — typed path, no native picker | `scan_folders_sheet.dart` (a native picker can be swapped in later) |
| Linux build target | **Not built** | no `linux/` runner folder in the repo; the shared code is ready |

---

## 11. What ships today (2026-11-18)

- One library, unified search: local rows instantly, YouTube rows inline after a
  450 ms debounce.
- **The local library works on Windows and Linux too**: the app scans the
  default music folder plus the folders you add in Settings → Library → Music
  folders, reads the tags in pure Dart, plays the files through a `file://`
  URI and shows the cover art from an app-data cache. Android is unchanged
  (MediaStore). Tag editing and "Set as ringtone" remain Android-only.
- YouTube audio playback from search; one track replaces the queue.
- Mixed local/YouTube playlists, YouTube import, progressive playback, and
  skip-with-snackbar.
- YouTube video via media_kit, with 360/480/720/1080/Best quality, play-as-audio,
  YouTube lyrics, and `h:mm:ss` labels.
- Audio and video stream refresh on stale resume; video quality switches
  preserve play/pause.
- Connect over trusted Wi-Fi: pair an Android phone with the desktop by
  scanning the QR code on the Connect screen (or typing the address and the
  six-digit code), control play/pause/seek/next/previous, and send a YouTube
  item to play on the PC. The protocol also delegates desktop yt-dlp resolves.
  Remote Connect over the internet uses the same QR: sign in with the same
  email account on both devices, approve the phone on the PC, and the client
  falls back to the Supabase relay when the LAN address is unreachable. The
  connected card shows **Local** or **Relay**.
- Spotify playlist import on desktop as an experimental yt-dlp + YouTube-match
  path; expect `Unsupported URL` on a stock yt-dlp.
- The offline v1 library, local playback, EQ, settings, local playlists, local
  video and cached lyrics continue to work with no network.
- Behind the app: the `spotilark-v1` Supabase project holds the Connect relay
  schema (account-owned channels, pending/active/blocked members, hashed
  single-use pairing tokens, RLS, private topic policies). The Flutter app
  talks to it through the pure-Dart `supabase` package; anonymous sign-ins are
  disabled.

---

## 12. Known gaps — do not assume these work

1. **Video-only DASH** — if no muxed rendition exists, video plays silent; the
   separate audio URL is not merged.
2. **Downloads / offline saves** — absent. An imported playlist is metadata only.
3. **Wi-Fi-only / offline mode** — absent.
4. **Backend/storage** — R2 and Telegram are still design only. Supabase is
   linked and its schema has been inspected: 18 `public` tables with RLS,
   `avatars` bucket, email auth only (anonymous sign-ins disabled). The
   Connect relay account + session-binding migrations are applied, and the
   Flutter app now talks to Supabase for **Connect only**; the rest of the app
   is still local-first.
5. **Connect** — LAN pairing and remote control are shipped; the account relay
   (same account on both devices, PC approval per phone, LAN-first routing) is
   shipped in code but still needs an on-device round trip: restart the Windows
   and Android `flutter run` instances and verify the QR scan, sign-in,
   approval and remote control. There is still no LAN encryption, no
   cross-account invites, no handoff, no CRDT sync and no Send to PC download
   delegation. Camera scanning is Android/iOS only, and the client keeps one
   saved host.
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

1. ~~**Connect v1**~~ — **shipped**: pairing, LAN remote control, Play on PC and
   desktop resolve delegation.
2. ~~**Connect relay backend**~~ — **shipped**: account-owned channels,
   hashed single-use pairing tokens, pending/active/blocked memberships, PC
   approval, session-bound topic policies; verified with role simulation.
3. ~~**Connect relay client**~~ — **shipped in code**: pure-Dart Supabase auth,
   relay QR fields, LAN-first routing with a relay fallback, per-phone PC
   approval, Local/Relay UI. **Next:** device-test it (restart both
   `flutter run` instances, scan, sign in, approve, control).
4. **Send to PC / downloads**: `downloadRequest` + progress/complete over
   Connect; desktop yt-dlp into app storage; store `localPath`; prefer local
   bytes over a stream; downloaded badge. Then handoff and CRDT queue sync.
5. **Backend/storage**: Supabase metadata, R2 presigned URLs, Telegram backup,
   SHA-256 dedup, offline sync queue.
6. **Constraints**: Wi-Fi-only and offline mode; downloaded items stay playable.
7. **Data saver + 256 kbps**: settings UI, bitrate ceiling, cookie/PO-token path
   when `yt_extractor` supports it.
8. **Spotify mobile**: loginless scrape first; PKCE optional for private/Liked
   Songs; then playlist re-sync.
9. **Connect hardening**: LAN encryption/pinned keys, cross-account invites,
   mDNS discovery and multiple hosts.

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
