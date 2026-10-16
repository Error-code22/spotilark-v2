# Spotilark Connect — Plan 7 Design (RESEARCH + DESIGN ONLY)

> Status: DESIGN — no app code was changed to produce this file.
> Scope: phone Spotilark uses a Windows laptop Spotilark (same LAN) as a metadata/search/transport backend.
> Constraints honored: same LAN, desktop awake + app open, **zero new package dependencies** (`dart:io` `HttpServer` + `WebSocket`), desktop-only paths guarded with `Platform.isWindows`/`isDesktop` conventions, provider pattern + `lib/services/` placement + `app_router.dart` routes.

---

## 1. Architecture overview (short prose)

A single **`ConnectServer`** (new, `dart:io`) runs **only on desktop**, binding `0.0.0.0:8787` (configurable) with **two protocols on one port**: WebSocket at `/ws` for JSON messages, and plain HTTP for `GET /health` (presence probe) and `GET /c/<token>/<key>` (cover-art bytes). The **phone** runs a **`ConnectClient`** (persistent WS, auto-reconnect, heartbeat) wrapped by a **`ConnectProvider`** (`ChangeNotifier`) that the UI watches — mirroring how `MediaNotificationService` (lib/services/media_notification_service.dart:45-53) attaches a listener + 1 Hz timer to `PlayerProvider`.

Desktop observes playback by `player.addListener(...)` on the existing `PlayerProvider` — **no changes to `player_provider.dart` or `audio_handler.dart` are needed**; transport commands simply call the provider's existing public methods (`togglePlayPause`, `playNext`, `playPrev`, `seek`, `play`, `setQueue` — lib/providers/player_provider.dart:454-531). Now-playing state (track JSON, isPlaying, position, queue, lyrics) is pushed as `state.patch` on change (coalesced ≥500 ms) plus a tiny 1 Hz `state.tick`. Audio **never** traverses the LAN in v1: YouTube metadata/search is proxied through the laptop, the phone resolves and streams the CDN URL itself (existing `YouTubeService.resolveStreamUrl` pipeline), and laptop-local files play only on the laptop (their *metadata + cover bytes + lyrics* are pushed to the phone).

Both roles exist in the same binary (the codebase already runs on Windows + Android), so **platform decides role at runtime**: `Platform.isWindows || isMacOS || isLinux` → host/server, Android → client/phone. The server is additionally guarded by a successful bind, so a second instance degrades to client-only instead of crashing.

Discovery is **v1 manual**: the desktop `/connect` screen shows its LAN IPv4 list + a 6-digit PIN; the phone types `host:port` + PIN once; the desktop issues a long-lived random **token** persisted on both sides, after which reconnects use `auth` (token) with no PIN. Presence is socket liveness (ping/pong every 5 s, offline after 15 s) plus `connectivity_plus` to trigger instant reconnect when the phone's network changes — the same signal `SyncService` already consumes (lib/services/sync_service.dart:34).

---

## 2. Research summary (what exists and where it hooks in)

| Concern | Existing code | Hook for Connect |
|---|---|---|
| YT search | `YtDlpSpawner.search(query)` → `yt-dlp ytsearch10: --dump-json --flat-playlist`, returns `[{id:'yt-…', videoId, title, artist, thumbnail, duration, durationSecs, source}]` (lib/services/yt_dlp_spawner.dart:144-181) | Server calls this **directly** (not `searchLocal`, to avoid recursion). Client response reuses the **identical map shape** so all 3 callers are unchanged. |
| Search callers | `YouTubeService.searchLocal` (lib/services/youtube_service.dart:22) called from search_screen.dart:141, home_screen.dart:999 (Videos/YouTube tab), videos_screen.dart:46 | **Single insertion point**: one branch at the top of `searchLocal` → if connected, proxy to laptop; on any error/timeout → fall through to existing local→Render→Edge chain. One edit covers all 3 UIs. |
| Stream URL | `YouTubeService.resolveStreamUrl` (youtube_service.dart:111): 5 h persistent cache (`OfflineDbService.cacheStreamUrl`, offline_db_service.dart:190) → local yt-dlp (desktop only) → Render `/resolve` with 3 retries | **Second insertion point**: after cache check, before local yt-dlp — if connected, ask laptop `yt.resolve` (LAN, no Render cold start). Phone still plays the URL directly (audio_handler.dart:196-207). |
| Transport commands | `PlayerProvider`: `togglePlayPause` :454, `pause` :468, `resume` :476, `playNext` :483, `playPrev` :513, `seek` :527, `play(index)` :392, `setQueue` :304, `addToQueue` :316 | Server maps `cmd.action` → these methods. Zero player changes. |
| Now-playing state | `PlayerProvider` getters (`currentTrack`, `isPlaying`, `currentTime`, `duration`, `trackQueue`, `currentTrackIndex`, `repeatMode`, `isShuffled`) + `notifyListeners()` already throttled to 250 ms for position (player_provider.dart:179-187) | Server = `player.addListener` + coalesce 500 ms → `state.patch`; separate 1 s `Timer` → `state.tick`. Pattern copied from `MediaNotificationService.init`. |
| Lyrics | `PlayerProvider._loadLyricsForTrack` (player_provider.dart:832) already fetches/caches lyrics for the current track on play (cache file → LRCLIB → Genius → ovh, lib/services/lyrics_service.dart:265-358, cache :713-727) and `updateTrackLyrics` notifies listeners | Server reads `track.lyrics` (`List<Lyric>`, `Lyric.toJson` = `{time,text}`, track.dart:179) after it lands and pushes `lyrics.push`; desktop is the single lyrics fetcher — phone does not re-fetch. |
| Cover art | `CoverArtWidget` already renders any `http(s)` URL via `CachedNetworkImage` (cover_art_widget.dart:137-152), local file path via `Image.file`, and embedded ID3 bytes via private `_extractId3Cover` (:283) with a 100-entry memory LRU | Laptop serves cover **as an `http://<laptop-ip>:8787/c/…` URL** in `state.patch.coverUrl` → phone passes it to `CoverArtWidget` unchanged → **free disk caching, zero widget changes**. `_extractId3Cover` gets promoted to a public function (see file plan). |
| Settings storage | `SettingsService` static getters over SharedPreferences (lib/services/settings_service.dart) | Add `connectHost`, `connectPort`, `connectToken`, `connectDeviceName`, `connectEnabled`, `connectPairedAt` keys in the same style. |
| Connectivity awareness | `connectivity_plus` used by `SyncService.init` (`onConnectivityChanged`, sync_service.dart:34) and `feedback_service.dart:31` | `ConnectClient` subscribes to the same stream → immediate reconnect attempt when phone regains Wi-Fi; also drives badge staleness. |
| Auth | Supabase (`AuthProvider`, lib/providers/auth_provider.dart) | **Not used for pairing** — see §6. Plain LAN PIN → token. Works signed-out, no round trip, no coupling to RLS. |
| Desktop guards | `Platform.isWindows` (main.dart:62,149), `isDesktop = Platform.isWindows \|\| isMacOS \|\| isLinux` (main.dart:308) | Same `isDesktop` expression gates `ConnectServer.start()`; server also no-ops if bind fails. |
| Routes / settings | go_router table (lib/router/app_router.dart:71-233), settings sections `_SectionMeta` list (lib/screens/settings_screen.dart:26-33) | New routes `/connect`, `/connect-player`; new section `connect` → "Connect". |
| Full-screen player pattern | `rootNavigatorKey.currentState.push(PageRouteBuilder(...))` + `nowPlayingOpenNotifier` (mini_player.dart:52-78) | Phone opens `ConnectPlayerScreen` the same way (own notifier or plain push). |

**Key finding:** the phone already has a complete YouTube playback path (`Track(storageType: stream)` → `resolveStreamUrl` → CDN). Connect only needs to *feed it search results from the laptop* and *observe/drive the laptop's player* — no audio pipeline changes on either side.

---

## 3. Components & data flow

```
┌─────────────────── LAPTOP (Windows, isDesktop) ───────────────────┐
│  PlayerProvider ──(addListener + 1s timer)──► ConnectServer        │
│  YtDlpSpawner.search/getStreamUrl ◄── request dispatcher           │
│  LyricsService (existing _loadLyricsForTrack) ──► lyrics.push      │
│  ID3/embedded cover bytes ──► GET /c/<token>/<key>  (HTTP, same    │
│                                HttpServer as /ws)                  │
│  HttpServer 0.0.0.0:8787  ── /ws (WebSocket)  /health  /c/...      │
└───────────────────────────────▲────────────────────────────────────┘
                                │  JSON frames (metadata + commands)
                                │  phone → YouTube CDN audio (direct)
┌─────────────────── PHONE (Android) ───────────────────────────────┐
│  ConnectClient (WS, ping 5s, reconnect backoff)                   │
│      ▲                                                            │
│  ConnectProvider (ChangeNotifier: status, remoteState, remoteQueue)│
│      ├─► ConnectBadge (YouTube tab / search header)               │
│      ├─► ConnectPlayerScreen (full player, transport commands)    │
│      ├─► ConnectScreen (pairing / status / forget)                │
│  YouTubeService.searchLocal ──(branch)──► ConnectClient.ytSearch   │
│  YouTubeService.resolveStreamUrl ──(branch)──► yt.resolve          │
│  playback: PlayerProvider + audio_handler (UNCHANGED) → CDN       │
└───────────────────────────────────────────────────────────────────┘
```

**Role selection:** `ConnectProvider.start()` → if `isDesktop` → `ConnectServer.start()` (host); always → `ConnectClient` configured from `SettingsService` (phone). Both roles are the same binary, so a desktop can also *be a phone* to another laptop later (server bind failure ⇒ client-only mode).

**Transport:** one WS connection per device. Envelope is JSON text frames (Dart `WebSocket` is text/binary agnostic; JSON keeps `jsonEncode/Decode` cheap and debuggable with `print`, matching codebase style). Requests carry `id`; responses echo it; pushes have no `id`.

---

## 4. JSON message schema

### 4.0 Envelope

```jsonc
// client → server request
{"v":1,"t":"yt.search","id":"s1","q":"radiohead"}

// server → client response (success)
{"v":1,"t":"res","id":"s1","ok":true,"data":{ ... }}

// server → client response (failure)
{"v":1,"t":"res","id":"s1","ok":false,"err":{"code":"E_BUSY","msg":"search queue full"}}

// server → client push (no id, monotonically increasing where noted)
{"v":1,"t":"state.patch","seq":4112, ...}
```

- `v`: protocol version (int, `1`). Reject `!= 1` with `E_PROTO`.
- `t`: type. `res` = response, everything else = request (c→s) or push (s→c).
- `id`: client-chosen request id (string). Client keeps `Map<id, Completer>` with **20 s timeout** → `E_TIMEOUT` locally.
- Error codes (closed set): `E_PROTO`, `E_PIN`, `E_PIN_EXPIRED`, `E_TOKEN`, `E_RATE`, `E_BUSY`, `E_YTDLP`, `E_NOT_FOUND`, `E_BAD_ARG`, `E_UNAVAILABLE`.

### 4.1 Pairing / auth

```jsonc
// c→s  FIRST message on a fresh socket when the phone has no token
{"v":1,"t":"pair","id":"p1","pin":"402913","deviceName":"Pixel 7","platform":"android"}

// c→s  FIRST message when previously paired
{"v":1,"t":"auth","id":"p1","token":"9f3c…(64 hex)","deviceName":"Pixel 7","platform":"android"}

// s→c  success (both pair and auth)
{"v":1,"t":"res","id":"p1","ok":true,"data":{
  "token":"9f3c…",                 // only present for pair (rotated token also returned on auth)
  "laptopId":"a1b2…",              // stable per-install id (uuid persisted in prefs)
  "laptopName":"DESKTOP-RIG",
  "serverTime":1791150000000
}}
// after ok:true the server IMMEDIATELY pushes a full state.patch (snapshot),
// so a phone joining mid-song renders instantly.

// s→c  failures
{"v":1,"t":"res","id":"p1","ok":false,"err":{"code":"E_PIN","msg":"wrong PIN"}}
{"v":1,"t":"res","id":"p1","ok":false,"err":{"code":"E_RATE","msg":"locked for 30s"}}
{"v":1,"t":"res","id":"p1","ok":false,"err":{"code":"E_TOKEN","msg":"unpaired — pair again"}}
```

**PIN lifecycle (desktop):** 6 digits, generated at server start, **rotated every 5 minutes and after every successful `pair`**, shown on desktop `Settings → Connect` (`/connect`) alongside the LAN IP list. **Rate limit:** 3 wrong PINs → 30 s lockout + PIN rotation. **Token:** 32 random bytes hex (`Random.secure()`), persisted in `SettingsService.connectToken` on the phone and in the desktop's paired-device list; revoked by "Forget laptop" (phone) / "Unpair all" (desktop) → server pushes `{"t":"bye","reason":"unpaired"}`.

### 4.2 Heartbeat / presence

```jsonc
// c→s every 5 s
{"v":1,"t":"ping","id":"h9","ts":1791150000123}
// s→c (response piggybacks seq so the phone can detect missed pushes)
{"v":1,"t":"res","id":"h9","ok":true,"data":{"serverTime":1791150000130,"seq":4113}}

// s→c on shutdown / forced logout
{"v":1,"t":"bye","reason":"shutdown"|"unpaired"|"rotated"}
```

- **Presence rule (phone):** `online` = WS open **and** any inbound frame within last **15 s**; else `offline`. Badge derives from this, not from a separate discovery packet.
- **`GET /health` (HTTP, unauthenticated, metadata only)** → `{"ok":true,"app":"spotilark","proto":1,"name":"DESKTOP-RIG","hasTrack":true}` — used as a fallback probe when the WS handshake is refused repeatedly (distinguishes "app closed / firewall" from "auth broken"), and by tests/curl.

### 4.3 YouTube search proxy

```jsonc
// c→s
{"v":1,"t":"yt.search","id":"s1","q":"daft punk","limit":10}
// s→c  — EXACT shape of YtDlpSpawner.search() output (yt_dlp_spawner.dart:163-173)
{"v":1,"t":"res","id":"s1","ok":true,"data":{"results":[
  {"id":"yt-j5Rz2Uc0lNw","videoId":"j5Rz2Uc0lNw","title":"…","artist":"…",
   "thumbnail":"https://i.ytimg.com/vi/j5Rz2Uc0lNw/mqdefault.jpg",
   "duration":"3:45","durationSecs":225.0,"source":"youtube"}
]}}
```

- Server implementation: `YtDlpSpawner.search(q)` (desktop, has the binary). Server-side limits: **max 2 concurrent spawns**, queue beyond → `E_BUSY`; **20 s server timeout** (yt-dlp internal timeout is 60 s, search normally 2–6 s).
- Phone-side timeout 22 s → on timeout/error `searchLocal` falls through to the existing Render/Edge chain (laptop offline must be indistinguishable from today's behavior).

```jsonc
// c→s  optional stream-URL resolution via laptop (fallback when phone-side resolve fails)
{"v":1,"t":"yt.resolve","id":"s2","videoId":"j5Rz2Uc0lNw"}
// s→c
{"v":1,"t":"res","id":"s2","ok":true,"data":{
  "url":"https://rr3---sn-…googlevideo.com/videoplayback?…",
  "expiresAt":"2026-10-05T02:00:00Z",   // laptop's 5h CDN cache TTL (yt_dlp_spawner.dart:107)
  "via":"laptop-ytdlp"
}}
```

**Decision:** `yt.resolve` is a *fallback*, not the primary path. Primary: phone's existing `resolveStreamUrl` (persistent 5 h cache → laptop branch → Render). Audio always streams **phone ↔ YouTube**, never phone ↔ laptop.

### 4.4 Transport commands (phone → laptop)

```jsonc
{"v":1,"t":"cmd","id":"c1","action":"pause"}
{"v":1,"t":"cmd","id":"c2","action":"seek","arg":{"positionMs":45000}}
{"v":1,"t":"cmd","id":"c3","action":"playIndex","arg":{"index":4}}
{"v":1,"t":"cmd","id":"c4","action":"setQueue","arg":{"startIndex":0,"items":[
   {"id":"yt-abc","videoId":"abc","title":"…","artist":"…","cover":"https://…","durationSecs":225}
]}}
{"v":1,"t":"cmd","id":"c5","action":"queueAppend","arg":{ …track object… }}
// s→c
{"v":1,"t":"res","id":"c1","ok":true,"data":{"applied":true}}   // then a state.patch follows
```

| `action` | `arg` | Maps to |
|---|---|---|
| `play` / `pause` / `toggle` | – | `PlayerProvider.resume()` / `pause()` / `togglePlayPause()` |
| `next` / `prev` | – | `playNext()` / `playPrev()` |
| `seek` | `positionMs:int` | `seek(Duration(ms))` |
| `stop` | – | `clearQueue()` |
| `playIndex` | `index:int` | `play(index)` |
| `setQueue` | `items[], startIndex` | build `List<Track>` → `setQueue(...)` then `play(startIndex)` |
| `queueAppend` | track object | `addToQueue(track)` |

- Track objects on the wire use **`Track.toJson()` snake_case** (track.dart:76) so `Track.fromJson` works on both ends; `setQueue` items are the *same map shape as yt.search results* plus `videoId`, converted to `Track(storageType: stream)` on the desktop.
- Unknown action / bad arg → `E_BAD_ARG` (never throws, never partially applies).
- **Multi-controller:** commands from *any* paired phone are accepted (last-writer-wins); every command is answered then broadcast as `state.patch` so all phones converge.

### 4.5 State push (laptop → phone)

```jsonc
{"v":1,"t":"state.patch","seq":4113,
 "isPlaying":true,
 "positionMs":45120,
 "durationMs":225000,
 "positionAt":1791150000123,          // epoch ms when positionMs was sampled
 "track":{ …Track.toJson() of current track or null when idle… },
 "isLocal":true,                       // local/offline file → phone must use coverUrl bytes
 "repeat":"off",                       // off|all|one  (PlayerRepeatMode.name)
 "shuffled":false,
 "queue":{"total":12,"items":[          // items truncated to first 100
   {"i":0,"id":"…","title":"…","artist":"…","durationMs":225000,"isVideo":false}
 ]},
 "coverUrl":"http://192.168.1.23:8787/c/9f3c…/ab12ef…",  // laptop-served bytes (local files)
 //   or the original "https://i.ytimg.com/…" / Cloudinary URL (remote covers), or null
 "lyrics":[{"time":12.5,"text":"…"}, …] | null,          // hydrated only on track change
 "lyricsFor":"local-123"                                 // trackId the lyrics belong to
}

{"v":1,"t":"state.tick","seq":4114,"isPlaying":true,"positionMs":46120,"positionAt":1791150001123}

{"v":1,"t":"lyrics.push","trackId":"local-123","lyrics":[{"time":0,"text":"…"}]}  // late-arriving lyrics
```

**Push rules**
1. `state.patch` emitted on: track change, isPlaying change, duration change, queue change, repeat/shuffle change — **coalesced to ≥500 ms apart** (the provider notifies up to 4×/s for position, player_provider.dart:183-186; the server must not mirror that).
2. `state.tick` at **1 Hz** while ≥1 client connected and `currentTrack != null`. Phone extrapolates: `position = positionMs + (now − receivedAt) * (isPlaying ? speed : 0)` while `now − positionAt < 3 s`, then freezes (drift guard).
3. `seq` is a server-wide monotonic counter; clients discard patches with `seq <= lastSeq`.
4. `lyrics` are included in the patch only when (a) the track changed, or (b) `track.lyrics` transitioned from null/empty → non-empty (desktop's `_loadLyricsForTrack` lands async and calls `notifyListeners`, so the server naturally re-patches). Otherwise send `lyrics.push`.
5. **No audio bytes, no local file paths, no stream URLs of local files** ever leave the laptop in `state.patch` (local `track.sourceUrl` is stripped server-side → replaced with `""`).

### 4.6 Cover bytes — base64 vs HTTP fetch: **recommend HTTP fetch**

| | base64 in `state.patch` | **HTTP `GET /c/<token>/<coverKey>` (recommended)** |
|---|---|---|
| Size | +33 % on 100–500 KB art, inside every track-change JSON | 0 bytes in JSON — only the URL |
| JSON cost | `jsonDecode` of a 700 KB string on the phone isolate at every track change | trivial |
| Caching | none — must hand-roll an LRU + `Image.memory` | **`CoverArtWidget` already renders http URLs via `CachedNetworkImage` → disk-cached, zero changes** (cover_art_widget.dart:137) |
| Reuse | n/a | same `HttpServer` as `/ws`, no second port, no new dep |

Implementation:
- On track change the desktop computes `coverKey`:
  - `track.cover` is `http(s)` → **`coverUrl = track.cover`** (phone loads from the internet directly; no laptop hop — YouTube/Cloudinary covers).
  - `track.cover` is a local path (or track is `storageType local`) → extract bytes (promoted `extractEmbeddedCover(path)` = today's `_extractId3Cover`, cover_art_widget.dart:283, 100-entry LRU) → hold in an **in-memory** `Map<coverKey, Uint8List>` (cap ~30 entries) → `coverUrl = http://<currentLanIp>:8787/c/<token>/<coverKey>`, where `coverKey = hex(sha1(trackId + path + fileLength + mtime))` (stable → `CachedNetworkImage` dedupes).
  - No embedded art → fall back to the download's `.meta.json` thumbnail URL if present, else `null` (phone shows placeholder).
- Endpoint: `Content-Type` sniffed from magic bytes (`image/jpeg|png|webp`), `Cache-Control: max-age=86400`, `401` on wrong/rotated token, `404` on unknown/expired key (evicted). Because the URL embeds the *current* LAN IP, a laptop IP change self-heals on the next patch.
- Rejected base64 because of the table above; it remains a documented v2 option only if the transport ever moves off HTTP.

### 4.7 HTTP endpoints (same `HttpServer`)

| Path | Auth | Response |
|---|---|---|
| `/ws` | WS upgrade, then `pair`/`auth` | WebSocket |
| `GET /health` | none | `{"ok":true,"app":"spotilark","proto":1,"name":"…","hasTrack":bool}` — no user data |
| `GET /c/<token>/<coverKey>` | token in path | image bytes / 401 / 404 |

Everything else → 404. No directory listing, no file serving, no POST endpoints (POST is not needed: WS 401 keeps "attacker POSTing junk" out of scope).

---

## 5. File-by-file implementation plan

### New files (8)

| # | File | One-line description |
|---|---|---|
| 1 | `lib/services/connect_protocol.dart` (new) | Version const, message `t` constants, envelope build/parse helpers, error-code enum, `isDesktop` guard helper — shared by server + client, no Flutter imports. |
| 2 | `lib/services/connect_server.dart` (new) | Desktop host: `HttpServer.bind(anyIPv4, port)` + `WebSocketTransformer.upgrade` at `/ws`, PIN/token auth, request dispatch (`yt.search`, `yt.resolve`, `cmd`), `state.patch`/`tick` fanout, `GET /health` + `GET /c/…` cover endpoint; `attach(PlayerProvider)` wires the listener + 1 s timer (MediaNotificationService pattern); started only when `isDesktop`, skipped if bind fails (second instance). |
| 3 | `lib/services/connect_client.dart` (new) | Phone-side WS singleton (`instance`, YtDlpSpawner style): connect/auth with backoff (1→2→4→…→30 s), 5 s ping, 15 s liveness, request→`Completer` map with 20 s timeout, `connectivity_plus` subscription for instant retry, exposes `isConnected`, `ytSearch(q)`, `ytResolve(id)`, `sendCommand(...)`, `remoteState` stream — **static-accessible so static `YouTubeService` can branch without a BuildContext**. |
| 4 | `lib/providers/connect_provider.dart` (new) | `ChangeNotifier` wrapper over `ConnectClient`: `status` (disabled/offline/pairing/online), `remoteState`, `remoteQueue`, `lastError`, `pair(host, port, pin)`, `forget()`, `search(q)`, `command(...)`; registered in `main.dart` MultiProvider; owns platform role decision (`isDesktop` → start server else client). |
| 5 | `lib/screens/connect_screen.dart` (new) | Pairing/status UI: **desktop** = LAN IPv4 list, current PIN (with 5-min countdown + refresh), paired phones list, "Unpair all"; **phone** = host:port fields, PIN field, Connect button, status chip, "Forget laptop", "Open remote player" when connected. |
| 6 | `lib/screens/connect_player_screen.dart` (new) | Phone full-screen remote player: `CoverArtWidget(url: coverUrl)`, title/artist/album, `WaveformProgressBar` (position from extrapolated tick, `onSeek` → `cmd seek`), prev/play/next, repeat/shuffle indicators, queue bottom list, lyrics panel reusing `LyricLineWidget` + the same active-index loop as `PlayerProvider.activeLyricIndex`, "Playing on LAPTOP" chip, offline/empty states. |
| 7 | `lib/widgets/connect_badge.dart` (new) | Small pill: green dot + "laptop" when `ConnectProvider.status == online`, dim "laptop off" otherwise; tap → `ConnectPlayerScreen` if online else `/connect`; used on the YouTube surfaces (below). |
| 8 | `test/connect_protocol_test.dart` (new) | Pure-Dart tests: envelope round-trip, error mapping, queue truncation, coverKey stability, tick extrapolation math (no network, no mocks). |

### Modified files (9)

| # | File | Change |
|---|---|---|
| 9 | `lib/main.dart` | Add `ChangeNotifierProvider(create: (_) => ConnectProvider()..start())` to the MultiProvider (:107); after the existing post-frame wiring block (:142) call `context.read<ConnectProvider>().attachPlayer(context.read<PlayerProvider>())` — the same `MediaNotificationService.init(player)` pattern (:211); platform role selection lives inside `ConnectProvider.start()` (guards: `Platform.isWindows \|\| isMacOS \|\| isLinux`). |
| 10 | `lib/router/app_router.dart` | Add routes `/connect` → `ConnectScreen` and `/connect-player` → `ConnectPlayerScreen` (both openable from Settings/badge; not in `_cloudRoutes` — works signed-out). |
| 11 | `lib/services/settings_service.dart` | Add `connect` keys in the existing getter/setter style: `connectEnabled`, `connectHost`, `connectPort` (default 8787), `connectToken`, `connectDeviceName`, `connectPairedAt`, desktop-side `connectPairedDevices` (JSON list) and `connectLaptopName`. |
| 12 | `lib/services/youtube_service.dart` | Two guarded branches: (a) top of `searchLocal` (:22) — if `ConnectClient.instance.isConnected`, try laptop `yt.search` (22 s), fall through on any failure; (b) in `resolveStreamUrl` (:111) after the persistent-cache check — if connected, try `yt.resolve` before local yt-dlp/Render. No behavior change when unpaired/offline. |
| 13 | `lib/screens/search_screen.dart` | `ConnectBadge` next to the YouTube results section header (~:532) + optional "via laptop" subtitle when results came from the proxy. |
| 14 | `lib/screens/home_screen.dart` | `ConnectBadge` in the Videos-tab pill row (right side of the `YouTube`/`Local` `_TabPill` row, :1176-1188) — the primary "laptop online" surface. |
| 15 | `lib/screens/videos_screen.dart` | `ConnectBadge` in the YouTube-tab header row (~:329). |
| 16 | `lib/screens/settings_screen.dart` | `_SectionMeta('connect', Icons.laptop_chromebook_outlined, 'Connect', 'Laptop remote & search')` in the sections list (:26-33) → `context.push('/connect')`. |
| 17 | `lib/widgets/cover_art_widget.dart` | Promote private `_extractId3Cover(filePath)` (:283) to public `extractEmbeddedCover(filePath)` (keep the shared 100-entry LRU) so `connect_server.dart` reuses the exact same ID3 parser instead of duplicating it; update the 2 internal call sites. |

**Not modified (deliberately):** `player_provider.dart`, `audio_handler.dart`, `pubspec.yaml`, `lyrics_service.dart`, `cover_art_widget` rendering logic, `PLAN.md`, `PROGRESS.md`. Desktop state observation rides entirely on the public `PlayerProvider` surface.

**Total: 17 files (8 new + 9 modified). Zero new dependencies.**

Server skeleton (illustrative, not final code):

```dart
// lib/services/connect_server.dart
class ConnectServer {
  static final instance = ConnectServer._();
  HttpServer? _server;
  final clients = <String, WebSocket>{};        // deviceId → socket

  Future<void> start({int port = 8787}) async {
    if (!(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) return;
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    } catch (e) { debugPrint('[ConnectServer] bind failed: $e'); return; } // 2nd instance → client-only
    _server!.listen(_handleRequest);            // /ws | /health | /c/… | 404
  }

  void attach(PlayerProvider player) {
    player.addListener(_schedulePatch);         // coalesced ≥500ms → state.patch
    Timer.periodic(const Duration(seconds: 1), (_) => _broadcastTick()); // state.tick
  }
}
```

---

## 6. Pairing flow + security notes

### Pairing (v1: manual host:port + PIN)

1. **Desktop:** user opens `Settings → Connect`. Server starts (if not already), generates/rotates PIN, shows `http`-less line: `Laptop: DESKTOP-RIG  •  192.168.1.23 / 10.0.0.5  •  Port 8787  •  PIN 402913 (rotates in 04:31)`. IP list = non-loopback IPv4 from `NetworkInterface.list`, RFC1918-preferred (VPN/WSL/adapter junk filtered but still listed under "other addresses").
2. **Phone:** `Settings → Connect` → enter `192.168.1.23` (or `:8787` suffix) → **Connect** → `ConnectClient` opens `ws://host:8787/ws` (5 s connect timeout).
3. Client has no token → sends `pair` with PIN + deviceName (`Platform.operatingSystem` + model best-effort).
4. Desktop validates (rate-limited), records `{deviceId, deviceName, token, pairedAt}`, **rotates PIN immediately**, replies `res ok {token, laptopId, laptopName}` and pushes a `state.patch` snapshot.
5. Phone persists `connectHost/Port/Token/DeviceName` via `SettingsService`; UI flips to `online`; badge appears.
6. **Reconnects (every later time):** client sends `auth` with stored token → `res ok` → snapshot patch. Wrong/rotated/revoked token → `E_TOKEN` → client clears token, surfaces "Pairing expired — pair again", badge = offline.
7. **Unpair:** phone "Forget laptop" clears local token and sends `bye`; desktop "Unpair all" revokes stored tokens and pushes `bye` to live sockets.

### Security notes

**Recommendation: plain LAN PIN → long-lived token; do NOT involve Supabase auth.** Supabase identity proves *cloud account*, not *presence on this LAN*; it would add a network round trip, break signed-out use, and still not stop anyone who can reach port 8787. The PIN is the physical-presence proof (it is displayed on the laptop screen).

Threat model (v1, **no TLS** — plaintext WS on the LAN):

| Attacker capability | Outcome |
|---|---|
| Passive sniffer on LAN **after** pairing | Sees now-playing metadata, queue titles, search queries, transport commands, cover/lyrics traffic. **Cannot** read arbitrary files, run commands, get audio of local files, reach Supabase creds, or exfiltrate anything the phone couldn't already see. |
| Passive sniffer **during** a pairing window (≤5 min PIN validity) | Can capture the PIN or the freshly issued token → next time connects as a paired device. **This is the main v1 hole.** Mitigations already designed: PIN rotates every 5 min + after each pair, 3-strike/30 s lockout, revocable tokens, one-time pairing (user pairs while phone is in hand). |
| Guessing without sniffing | 6-digit PIN + 3-strike lockout ⇒ 10⁶/3 ≈ 3.3×10⁵ attempts ≈ days; combined with 5-min rotation, infeasible. |
| Random LAN host probing `/c/…` | Needs the exact token; only in-memory cover keys of the *currently playing* track exist; 401/404 otherwise. `/health` leaks only app name + "is something playing". |
| Hostile phone that *is* paired | Can search via your yt-dlp (rate-limited, 2 concurrent), control your playback, see now-playing/queue/cover/lyrics. That is the feature's intended access level. |

Hardening (documented, not v1): TLS with a pinned self-signed cert (`SecurityContext` — `dart:io` only, but cert pinning UX + fingerprint display), or PIN challenge–response HMAC. Note: `crypto` **3.0.7 is already in `pubspec.lock` as a transitive dep**, so promoting it to a direct dependency would add *no new package* — an HMAC-SHA256 `pair` handshake (`{"nonce"}` → `{"mac": HMAC(pin, nonce‖deviceId)}`) is available at effectively zero cost if the PIN-plaintext window is judged unacceptable.

Other constraints to state in code comments: server binds `0.0.0.0` (any interface) — Windows Firewall will prompt on first listen, **network profile must be Private** for inbound; never log tokens/PINs (log only `deviceId` + outcome).

---

## 7. Edge cases

| Case | Behavior |
|---|---|
| **Laptop sleeps / screen locks** | App process keeps running (TCP survives sleep in most cases). If the socket dies, phone misses 3 pings → badge `offline`; reconnect loop resumes on wake. Audio on the laptop pauses itself with sleep — phone shows the frozen snapshot, no special handling. |
| **Laptop IP changes (DHCP after wake/router reboot)** | Stored `connectHost` no longer routes → connect attempts fail → after N failures phone shows **"Can't reach laptop — check IP"** with an inline host editor (auto-suggests last-known IP). Desktop `/connect` shows the current IP list. **No auto-discovery in v1** (v2: UDP beacon/mDNS, see §9). The `coverUrl` IP self-heals on the next patch. |
| **Multiple phones paired** | Server keeps `Map<deviceId, WebSocket>`; all get identical pushes (`seq` keeps them convergent); any may send `cmd` (last-writer-wins); desktop `/connect` lists connected devices + last-seen. A phone that connects mid-session gets its own snapshot. |
| **App restarts** | Desktop: server rebinds same port, new PIN, paired-device list + tokens persisted → old phone `auth`s successfully on first reconnect. Phone: `ConnectClient` auto-starts from persisted host/token, backoff 1→30 s until desktop returns. `SettingsService.clearAll` / "Forget laptop" clears pairing. |
| **Phone joins mid-song** | `pair`/`auth` success ⇒ immediate full `state.patch` (track + position + queue + lyrics-if-loaded + coverUrl) then 1 Hz ticks. Lyrics may still be loading on the desktop → arrive later via `lyrics.push`. |
| **YT stream URL expiry (~6 h)** | **The phone owns audio, so the phone owns refresh**: `resolveStreamUrl` already caches 5 h (offline_db_service.dart:190) and re-resolves at each track load; on a mid-track playback error the phone re-runs resolution once (laptop `yt.resolve` → Render) before surfacing failure. The laptop's `yt.resolve` answer carries `expiresAt` (its own 5 h cache) — advisory only; phone never assumes a URL from >5 h ago is valid. Long-running same-track >6 h (rare) ⇒ treat player error as refresh signal. |
| **Laptop offline / app closed** | Badge offline; `searchLocal` falls through to today's Render/Edge behavior — **Connect can never make search worse**. Transport UI shows "Laptop offline" and disables controls. |
| **Two Spotilark instances on one machine** | Second `bind` fails → logged, server skipped, app continues as client-only. |
| **yt-dlp busy/bot-detected on laptop** | Server concurrency cap 2 + 20 s timeout → `E_BUSY`/`E_YTDLP` → phone falls back to cloud search (transparent degradation). |
| **Phone also playing locally while remote-controlling** | Independent `PlayerProvider` — allowed; `ConnectPlayerScreen` shows a persistent "Playing on DESKTOP-RIG" chip so the two surfaces aren't confused; the Connect mini/remote state never touches the phone's local queue. |
| **Local file with no cover / no lyrics** | `coverUrl: null` → placeholder (existing `_Placeholder`); `lyrics: null` → "No lyrics" state (same copy as `main.dart:_DesktopLyricsView`). |
| **Huge queue (>500)** | `queue.items` truncated to first 100 + `total`; phone shows "…and N more". |
| **Search requires login** (search_screen.dart:131 gate) | Unchanged — Connect doesn't alter the app's existing auth requirements; proxied search inherits the same gate. |
| **Position drift** | Phone extrapolates from `positionAt`, clamps to `durationMs`, freezes after 3 s without a tick, hard-corrects on every `state.patch` (seek/track change). |
| **Windows Firewall / Public network profile** | Inbound blocked until allowed; `/health` probe failing while `/ws` also fails surfaces "Allow Spotilark on Private network" hint in `ConnectScreen`. |

---

## 8. Test plan (manual, two devices + emulator alternatives)

**Setup A — real devices (primary):** Windows laptop + Android phone, same Wi‑Fi (Private profile, firewall allowed).

1. **Pair:** desktop `Settings → Connect` shows IPs + PIN; phone enters `IP:8787` + wrong PIN → `E_PIN` + lockout after 3; correct PIN → online, token persisted. Restart phone app → auto-`auth`, no PIN. Restart desktop app → phone auto-reconnects with old token (PIN rotated — proves token path).
2. **Presence badge:** badge green on Videos/YouTube tab + search header. Kill desktop → badge offline ≤15 s; relaunch → online ≤35 s (backoff). Toggle phone Wi‑Fi → reconnect via `connectivity_plus` trigger.
3. **Search proxy:** search on phone → laptop console logs `yt.search` + yt-dlp spawn → results render identical to today (titles/thumbs/durations). Verify **fallback:** desktop closed → search still returns results (Render/Edge path) and takes no longer than today.
4. **Playback of proxied result:** tap a result → phone plays (check: audio output is the *phone's*, `audio_handler` log shows a googlevideo CDN URL, laptop shows no local playback). Seek/prev/next from phone → laptop player reacts (it shouldn't be playing — this step verifies commands when *laptop* is playing; see 5).
5. **Remote transport:** start a track **on the laptop** → phone `ConnectPlayerScreen` opens with correct title/cover/duration; pause/next/prev/seek from phone → laptop obeys; second phone (or desktop reopen) shows the same state (`seq` convergence).
6. **Offline-file push:** laptop plays a local MP3 with embedded art + LRCLIB lyrics → phone shows metadata, cover (verify `GET /c/…` 200 in desktop log), synced lyrics highlighting in step with the laptop's. Then a local file **without** art/lyrics → placeholder + "No lyrics".
7. **Mid-song join:** start track on laptop, *then* pair the phone → snapshot appears immediately with correct position; lyrics arrive via `lyrics.push` if still loading.
8. **Expiry/refresh:** play a proxied YT track >5 h (or fake by clearing phone cache and forcing resolve) → confirm re-resolve path (laptop `yt.resolve` log) and uninterrupted playback.
9. **Security:** unpair from desktop while phone connected → phone gets `bye` → "pair again" state; `/c/<bogus>/x` → 401; `/health` from curl → JSON.
10. **Regression:** unpair everything → run today's flows (search, playback, notifications, lyrics) — byte-identical behavior expected (all Connect branches short-circuit on `isConnected == false`).

**Setup B — no second phone (emulator alternatives):**
- **Android emulator → host:** connect to `10.0.2.2:8787` (AVD's alias for the host loopback — works for the emulator's NAT; use the machine's LAN IP instead if the emulator uses a bridged adapter). Pair with PIN from the desktop window.
- **Two desktop instances:** run the built exe twice — second instance fails bind → runs client-only → pair instance A as "phone" to instance B. (Requires the `ConnectClient` to be platform-agnostic — it is.)
- **Protocol-only:** `curl http://127.0.0.1:8787/health`, and a throwaway Dart probe (`WebSocket.connect('ws://127.0.0.1:8787/ws')` → send `pair`) — covered by `test/connect_protocol_test.dart` for the pure encoding logic.

**Soak:** 30-min playback with a phone attached — watch phone FPS during ticks (`context.select` scoping), desktop RSS (cover LRU capped), seq monotonicity, no timer leaks after `dispose`.

**Tooling notes (project conventions):** `dart analyze` after every change; `flutter build windows` then run the exe ( `flutter run -d windows` is flaky per PLAN.md standing directives).

---

## 9. Deferred (listed, not designed)

1. **Laptop → phone LAN audio routing of local files** (v2): serve local audio over HTTP with Range support (`GET /a/<token>/<key>`), phone `just_audio` streams it — needs file-access security review, transcoding fallback for codecs Android can't decode, and buffering UX. This is the only path where audio would ever traverse the LAN.
2. **Outside-LAN (Tailscale / relay):** run the same WS endpoint behind a Tailscale IP (no code change beyond hostname entry) or a WebSocket relay through the existing Cloudflare Worker — revisit when HTTPS/TLS requirements are settled.
3. **QR pairing:** desktop renders `spotilark://connect?h=…&p=…&t=<token>` QR; phone scans (camera already a dep via `image_picker`/`qr` would be *new* — hence deferred under zero-dep constraint) → skips typing host+PIN.
4. **Auto-discovery:** UDP broadcast beacon (`_spotilark._udp`) or mDNS `_spotilark._tcp` to fix the IP-churn problem (needs a discovery package or raw `Datagram` listening — raw UDP broadcast is actually doable in `dart:io` and stays dependency-free; candidate for v1.1).
5. **Groq AI lyrics sync ride-along (Plan 8):** laptop transcribes + emits LRC → lands in the *existing* desktop `LyricsService` cache → picked up automatically by the `lyrics.push` path designed here (no Connect changes needed).

---

## 10. Risks / unknowns

1. **yt-dlp reliability + latency under proxy load** — bot detection (`_runYtDlp` retry path, yt_dlp_spawner.dart:471-491), 60 s internal timeout, and spawn concurrency make the proxy's tail latency (5–20 s) the most user-visible failure mode. Mitigation: 20 s server timeout, cap 2, transparent fallback to cloud search; **verify real-world latency before building the UI around "instant" search.**
2. **LAN reachability is not under our control** — Windows Firewall first-run prompt, Private-vs-Public profile, DHCP IP churn, VPN/WSL/adapter noise, AP client isolation on some routers. Without discovery (deferred), a wrong/changed IP is a dead end surfaced only as an error message. This is the most likely support issue.
3. **State-sync correctness / UX ambiguity** — two independent players (phone local vs laptop remote), 1 Hz tick extrapolation drift, multi-phone last-writer-wins, and the interaction with the existing media notification (phone notification still controls the *local* player while the remote screen controls the laptop) could confuse users. Needs `context.select`-scoped rebuilds (position ticks must not rebuild whole screens — established codebase lesson) and a persistent "remote" visual affordance.
4. **Secondary:** cover endpoint auth-in-path vs `CachedNetworkImage` cache keys after token rotation (stale cache ⇒ one-time re-download, acceptable); plaintext pairing window (§6); desktop server lifecycle on app minimize/close (v1: process-lifetime only — closing the window kills presence, which the spec accepts: "desktop must be awake with app open").
