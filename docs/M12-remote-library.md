# M12 — Remote library (stream the other device's files over the LAN)

**Status: PARTLY SHIPPED (P1, P2a-P2c, P5).** Design locked 2026-11-28. Browse,
the host `/media/` route, grants, Android playback, desktop-client playback and
the Android host role work. The PC client → phone host path was verified on real
hardware. Save offline (P4) remains. Build from this file; it is meant to be
skimmed, not re-discussed.

---

## 0. TL;DR

One paired device browses and plays the other's local files over the LAN. Control is JSON on the existing Connect WebSocket; audio is HTTP from a new `/media/` route on the same `HttpServer`, port 8787, with mandatory `Range`. Nothing is copied, nothing is cached on disk, and no remote row enters `tracks` unless the user taps **Save offline**.

Why this shape: 15,000 tracks on a PC, a phone with no room for them. The PC already hosts `LanConnectHostTransport` (`HttpServer.bind(InternetAddress.anyIPv4, 8787)`, WebSocket upgrade on `/connect`), so the second channel is one route, not a second server. Audio through the WebSocket was rejected: no `Range` means no seeking, and base64 frames are megabytes per track.

Build order: **P1 paged browse, P2 Range endpoint + playback, P3 queue and errors, P4 Save offline, P5 phone-as-host.**

---

## 1. What it is / is not

**Is:** one paired peer serving its local library to the other over Wi-Fi, both directions eventually. PC-host first, phone-host last. Same code path: whichever device is the Connect host serves the media.

**Is not:** sync or backup. Nothing is copied automatically, nothing is mirrored, deleting on one side does not touch the other. Not cloud: audio never goes through the Supabase relay and never leaves the local network. Not Spotify Connect: no account, no cloud queue, no handoff between speakers. Also not a transcoder, not a remote file browser, and not a way to play arbitrary paths — the client can only ask for track ids that exist in the host's library.

---

## 2. Locked decisions

| # | Decision | Why |
|---|---|---|
| 1 | **Both directions, sequenced.** PC-host first, phone-host later. Same code path. | One implementation, two deployments. Both roles now ship; the phone host serves its library through the same `/media/` path. |
| 2 | **Control over WebSocket, bytes over HTTP.** One `HttpServer`, one port (8787), a new route. | `Range` over WebSocket does not exist; base64 frames are megabytes per track and block the control channel. HTTP gives range, `HEAD` and streaming for free. |
| 3 | **`Range` is mandatory.** `Accept-Ranges: bytes`, `206` + `Content-Range`, chunked read from disk, never load a file into memory. `HEAD` included. Bad or unsatisfiable range returns `416` + `Content-Range: bytes */<size>`. | Without Range the feature "works" until someone drags the scrubber. That is the one bug users will always hit. |
| 4 | **Per-session token**, not per-track. 256-bit random, minted only over the paired WebSocket, bound to the peer, memory only, `no-store`, 12 h cap, revoked on disconnect or unpair. URL is `/media/<token>/<trackId>`. | A short per-track token can expire while a track is paused mid-playback, so resume fails. A session token avoids that, needs no grant per track, and is simpler. |
| 5 | **LAN only.** Never over the Supabase relay. | Streaming 15,000 tracks through a third-party relay is slow, costly and a privacy leak. The relay stays control-only. |
| 6 | **Remote tracks are not imported into `tracks`.** They live in a paged remote view. Only **Save offline** inserts a row. | Keeps the local library, duplicate finder and counts honest. A bulk import would also collide with MediaStore ids, which are the local primary key. |
| 7 | **No disk cache by default.** | Not caching is the feature: the phone stays small. **Save offline** is the cache, and the user decides per track. |
| 8 | **Library browsing is paged.** Default 100, max 200 rows per message. | 5,000 rows in one frame is a multi-megabyte parse and a jank spike. Paging is also what makes cursors cheap. |
| 9 | **No transcoding in v1.** Serve the bytes as they are. | Transcoding means ffmpeg on the host and a CPU/quality policy nobody asked for. Consequence, said in the UI: old phones may stutter on large FLAC, and Save offline is not a transcoder either. |

---

## 3. Topology

```
 📱 Phone (client)                          🖥 PC (Connect host)
 Library tab → "On your PC"
   hello (capabilities)          WS         LanConnectHostTransport
   libraryPage ────────────────────────►    :8787 /connect   (control, JSON)
   libraryPageResult ◄──────────────────
   mediaGrant (token, 12 h) ◄───────────

   just_audio GET /media/<token>/<id>       :8787 /media/...  (bytes)
     Range: bytes=1048576-    ──────────►   track id → library row → file
     ◄──── 206 + Content-Range + chunked File.openRead(start,end)
```

The host answers **404** for every path except `/connect` today; `/media/` is added in `_onRequest` before that fallback. No second `HttpServer`, no second port, no firewall change beyond what pairing already needs.

---

## 4. Protocol additions (`connect_protocol.dart`)

### 4.1 Capability

```dart
static const remoteLibrary = 'remote-library';
static const all = <String>[remoteControl, playOnHost, resolveDelegate, remoteLibrary];
```

Kebab-case like the existing constants. Do **not** bump `connectProtocolVersion` (still `1`): the decoder throws on any other version and would break existing pairings. `remoteLibrary` joins `all`, but not the v1 trio used as the fallback for a missing `capabilities` field — M11's fix for that fallback must land first, or an old host looks like it can serve files.

### 4.2 Messages (v1 envelope: `{v,type,payload}`)

```json
{"type":"libraryPage","payload":{"requestId":"lp-1","cursor":null,"limit":100,"query":"","sort":"title"}}
{"type":"libraryPageResult","payload":{"requestId":"lp-1","total":15000,"nextCursor":"dGl0bGU6ODEyMw",
  "items":[{"id":8123,"title":"…","artist":"…","album":"…","durationMs":214000,"sizeBytes":8341234,
            "mimeType":"audio/mpeg","bitrate":320,"trackNumber":3,"year":1997,"albumId":88}]}}
{"type":"mediaGrant","payload":{"token":"<43-char base64url>","expiresAtMs":1795000000000}}
```

`requestId` correlates the reply; a reply with an unknown id is dropped, so a stale page cannot overwrite a newer query. `nextCursor: null` means end. `total` is sent only when `cursor` is null. `mediaGrant` is host to client, once per connection after `welcome`; the client keeps it in memory and builds `http://<host>:8787/media/<token>/<id>`.

Error codes via the existing `ConnectError`: `notAllowed` · `badRequest` · `badCursor` · `tooLarge` · `gone` (token revoked, re-request).

### 4.3 Limits

| Check | Value | Failure |
|---|---|---|
| Page `limit` | default 100, clamp 200 | `tooLarge` above 200 |
| Reply size | 512 KB | `tooLarge` |
| `query` | 64 chars, server-side match on title/artist/album | `badRequest` |
| Cursor | opaque, decodes to `sortKey:id` from this host | `badCursor` |
| Grants | one token per connection, reused by later pages | — |
| Token TTL | 12 h hard cap | `gone` on next media request |
| Media load | 8 streams per peer, 200 req/min | `429` on HTTP |
| Client rows | 2,000 in memory, oldest page dropped | — |

---

## 5. The `/media/` endpoint

### 5.1 Path and methods

`GET|HEAD /media/<token>/<trackId>[?download=1]`. `trackId` is a decimal integer; anything else is `404` without touching the filesystem. The token is the only credential — no cookie, no auth header, no query nonce.

### 5.2 Headers

| Header | 200 | 206 | Notes |
|---|---|---|---|
| `Accept-Ranges` | `bytes` | `bytes` | always, including `HEAD` |
| `Content-Length` | file size | slice length | exact, always |
| `Content-Range` | — | `bytes <a>-<b>/<size>` | 206 only |
| `Content-Type` | by extension | by extension | §5.4 |
| `Cache-Control` | `no-store` | `no-store` | token is in the URL |
| `Content-Disposition` | `?download=1` only | same | sanitized filename |

### 5.3 Status codes

| Code | When |
|---|---|
| `200` | No `Range`, full body. Also a zero-byte file. |
| `206` | Valid `Range`; body is exactly the slice. |
| `403` | Unknown, expired or revoked token, or token bound to another peer. |
| `404` | Token valid but `trackId` is not a row in this host's library. |
| `405` | Method other than `GET` or `HEAD`. |
| `416` | Malformed, multi-part or unsatisfiable range. Empty body; `Content-Range: bytes */<size>`. |
| `429` | Stream or request cap exceeded (§4.3). |

### 5.4 Range grammar that must work

| Header | Result |
|---|---|
| `bytes=0-` | whole file, `206`, `bytes 0-<size-1>/<size>` |
| `bytes=100-199` | 100 bytes, `206` |
| `bytes=-500` | last 500 bytes, `206` |
| `bytes=0-0` | one byte, `206` |
| `bytes=<size-10>-` | last 10 bytes, `206` |
| `bytes=0-999999999` | clamped to EOF, `206` |
| `bytes=-999999999` | whole file, `206` |
| `bytes=999999999-`, `bytes=5-2`, `items=0-5`, `bytes=abc` | `416` |
| `bytes=0-1,4-5` (multi) | `416` — unsupported, pretending is worse |
| any range on a 0-byte file | `416` |

> RFC 7233 says a *syntactically invalid* `Range` may be ignored (answer `200`),
> and only an *unsatisfiable* one must be `416`. We return `416` for both, on
> purpose: a broken header should fail loudly in testing rather than silently
> become a full-file download. Recorded here so a future reader does not "fix"
> it into a `200`.

Read with `File.openRead(start, endExclusive)` piped to `response.addStream`; `HttpServer` handles backpressure. **Never** `readAsBytes()`: a 60 MB FLAC must never be resident.

### 5.5 Content-Type, download, HEAD

`mp3` `audio/mpeg` · `m4a`/`mp4` `audio/mp4` · `aac` `audio/aac` · `flac` `audio/flac` · `ogg`/`opus` `audio/ogg` · `wav` `audio/wav` · `wma` `audio/x-ms-wma` · anything else `application/octet-stream`. The stored `mimeType` is not trusted (MediaStore lies); extension wins, unknown extensions become octet-stream so the player fails loudly instead of guessing.

`?download=1` adds `Content-Disposition: attachment; filename="<sanitized>"` and nothing else; Range still works so an interrupted save can resume. The filename comes from the library row's `fileName`, reduced to `[A-Za-z0-9._ -]`, max 120 chars, never a full path. `HEAD` returns the same status and headers with no body and `Content-Length` equal to what a `GET` would send (slice length when a valid `Range` is present).

---

## 6. Client playback (Android and desktop)

- `AudioSource.uri(Uri.parse('http://<host>:8787/media/...'))` into the existing `just_audio` player. Progressive HTTP, no manifest, no HLS.
- Seeking only works if the server answers `206`. `just_audio` re-requests with a new `Range` on every seek; a `200` in response to a seek means the endpoint is broken, not that seek is unsupported.
- Gapless needs **one** `ConcatenatingAudioSource` for the queue. Do not build one with 15,000 children; build it per album or per loaded page (50 to 200) and replace it at page boundaries. Cross-page gapless is not guaranteed in v1.
- Background playback, lock screen and notification are already handled by `audio_service`; remote URLs need no extra wiring. Do not add `just_audio_background`.
- `PlayerException` and `PlayerInterruptedException` map to §9. A dropped link surfaces as a stall then an exception; the client must not silently advance to the next track.
- Weak Wi-Fi: 40 MB+ FLAC stalls on 2.4 GHz. After two underruns on the same track show "This file is too big for your Wi-Fi. Save it offline." No auto-downgrade; there is no transcoder.
- Desktop uses `just_audio_media_kit`; verify it sends `Range` at all (§16). If not, desktop is browse-and-download only until it does.

---

## 7. Caching and persistence

| Cached | Key | Where | Bound | Why |
|---|---|---|---|---|
| Remote page | host id + query + cursor | client memory (LRU) | 20 pages, 5 min | Back-scrolling must not re-hit the PC |
| Media token | peer id | host memory | 12 h, revoked on disconnect | One grant per session, never on disk |
| Remote rows | `hostId:id` | client memory | 2,000 | Long scroll, but cannot grow to 15,000 |
| Artwork | none in v1 | — | — | No artwork endpoint yet; placeholder art |
| Saved file | local `tracks` row | app storage + SQLite | until user deletes | Save offline **is** the cache |
| Duplicate index | existing scan | SQLite | existing | Save offline reuses the duplicate finder |

**Deliberately not cached:** audio bytes while streaming (no disk cache, ever, by default), library pages on disk, tokens on disk or in logs, remote rows in `tracks`, remote playlists, and "PC offline" beyond the session.

**No schema change in v1.** `schemaVersion` is `10` and v11 is claimed by M11's `recognitions` table. Everything here is memory, the existing `tracks` table, or app-managed files, so M12 adds no migration and no column. Save offline inserts a normal track row after the file exists locally and MediaStore has assigned an id — the local `tracks.id` is the platform id, so the insert cannot reuse the remote id.

---

## 8. UI flow

Entry: the Library tab gains a source switcher, **On this device** / **On your PC** (label becomes "On your phone" when the PC is the client). It appears only when a paired host advertises `remoteLibrary`.

```
offline → connecting → loading page 1 → loaded
       → loading more (footer) → end of list
       → error (retry) | host switched off | empty library
```

- Rows look like local rows minus anything needing a local file: no tag edit, no folder actions, no delete. A small "PC" badge marks them.
- Search is server-side, debounced 300 ms, sent as `query` on a fresh cursor. Sorting reuses the existing sort enum and is applied by the host; the client never re-sorts a page, which would break cursors.
- Tap: play now, or queue the page/album. Long press: Play next, Add to queue, **Save offline**, Show on PC (a `command`).
- **Save offline** shows determinate progress from `sizeBytes`, then a snackbar. Duplicate check and free-space check run first and refuse before downloading a byte.
- Empty states: host library empty, sharing off, no host paired (§9). Disconnect keeps the loaded page visible with a banner and Retry re-runs `hello`.

---

## 9. Error copy (exact strings)

| Situation | Copy |
|---|---|
| No host paired | "Pair a PC to browse its library." |
| Host lacks capability | "Update Spotilark on your PC to browse its library." |
| Relay transport | "Browsing your PC only works on the same Wi-Fi." |
| Sharing off | "Your PC isn't sharing its library. Turn it on there: Connect, then Remote library." |
| Page failed | "Couldn't load your PC's library." |
| Page timed out | "Your PC took too long to answer." |
| Connection lost | "Lost the connection to your PC." |
| 403 | "Your PC refused the request. Reconnect." |
| `gone` | "Session expired. Reconnect to keep playing." |
| 416 | "Couldn't seek in this track." |
| Save offline duplicate | "Already in your library." |
| Save offline no space | "Not enough space. Free up some room first." |
| Save offline failed | "Download failed. Try again." |
| Downloads not allowed | "Your PC doesn't allow downloads." |
| Weak Wi-Fi hint | "This file is too big for your Wi-Fi. Save it offline." |
| Host library empty | "Your PC's library is empty." |

---

## 10. Settings

**Host (PC), Settings, Remote library**
- Share my library with paired devices — **off by default**.
- Allow paired devices to save files offline — **off by default**, separate row. Serving bytes is one thing; letting a peer pull 15,000 files is another.
- Port `8787`, read-only in v1, plus the LAN addresses the transport already enumerates.
- Advanced: concurrent stream cap (8), request log toggle (off).

**Client (phone), Settings, Remote library**
- Show "On your PC" in the Library tab — on when a capable host is paired.
- Clear remote cache (drops memory pages; no files involved).

---

## 11. Security and privacy

- **Token:** 256 bits from `Random.secure()`, base64url, minted only inside a paired WebSocket session, stored in a host map keyed by the paired device id (not `_ConnectPeer.id`, which is `millis-count` and per-socket). Verified on every request. Never logged, never in an error message, never persisted, never in the relay.
- **No peer-controlled paths.** The client sends an integer track id. The host does `int.tryParse`, looks the row up in its own library, and builds the path from that row's `folderPath` and `fileName`. A client path is never read, joined or echoed.
- **Traversal is impossible by construction:** no string path exists in the request. Belt and braces: resolve the file and confirm it still sits under a scanned root before opening.
- **Scope:** one peer, this session, read-only, media bytes only. The token cannot list the library (that needs the WebSocket), cannot write, cannot reach another peer's streams.
- **LAN only:** the route binds to `anyIPv4` like `/connect`, so anything on the network with the token can read it. The token is the boundary; that is why it is 256 bits and revocable.
- **No telemetry:** no stream counts, filenames or sizes leave the device.

---

## 12. Testing

| Test | Covers |
|---|---|
| `range_header_test` | every row of §5.4, suffix larger than file, clamp, `5-2`, multi-range, empty header, non-bytes unit, 0-byte file |
| `media_server_test` | 200/206/HEAD/403/404/405/416, `Content-Length` math, body length equals header, `Accept-Ranges` everywhere, streamed read (no buffer), `?download=1` filename sanitization |
| `media_token_test` | mint, verify, peer binding, 12 h expiry, revoke on disconnect and unpair, wrong-peer 403, token absent from logs |
| `library_page_test` | cursor stability across inserts, max clamp, `total` only first page, query filter, `badCursor` |
| `remote_library_controller_test` | page dedupe, stale `requestId` ignored, disconnect keeps rows, 2,000-row cap |
| `remote_browse_page_test` (widget) | all states in §8, every string in §9, Save offline progress and refusals |
| Manual | 15,000-track library, scrub while streaming, pause 10 min then resume, pull Wi-Fi mid-track, save a 50 MB FLAC |

---

## 13. Build order

| Slice | What lands | Demo |
|---|---|---|
| **P1** | `remoteLibrary` capability, `libraryPage`/`libraryPageResult`, cursor paging, read-only browse UI, host toggle | Scroll 15,000 rows on the phone, no audio at all |
| **P2** | `/media/` GET + `HEAD` + `Range`, `mediaGrant`, token lifecycle, `just_audio` playback | Play a PC track on the phone and drag the scrubber |
| **P3** | Queue/gapless per page, error copy, reconnect, weak-Wi-Fi hint, stream caps | Album plays through; pulling Wi-Fi shows the right message |
| **P4** | Save offline: duplicate check, free-space check, progress, real `tracks` insert | Save an album, play it in airplane mode |
| **P5** | ✅ Phone-as-host: host UI, settings, Android file serving | Old phone serves its library to the PC (verified on device) |

Each slice is independently committable and leaves the app working.

---

## 14. Out of scope (do not drift into these)

- Sync, backup, mirroring, or two-way library reconciliation.
- Cloud or relay streaming; any audio through Supabase.
- Transcoding, normalization or downsampling.
- Artwork over HTTP in v1 (§15).
- Editing tags, deleting files or writing playlists on the host.
- Both devices hosting at once, or more than one host at a time.
- Streaming over cellular or VPN.
- A remote file browser: only library rows are reachable.

---

## 15. Future

- **Phone as host.** Last for a concrete reason: on Android the library is MediaStore rows with `content://` URIs, and **Dart cannot open a `content://` URI** — `File` and `File.openRead` only take filesystem paths. Phone-host needs a Kotlin side (`ContentResolver.openAssetFileDescriptor` plus a `MethodChannel`, or a tiny local proxy) that yields byte slices for `(start, end)`. That is a real, testable channel, but it is a second implementation of the range reader, so it comes after PC-host is proven. Scoped storage also means the id-to-URI mapping must be resolved in Kotlin.
- **Transcoding on the host** (Opus/AAC for weak Wi-Fi), opt-in, never default.
- **Artwork endpoint** `/art/<token>/<albumId>`, same token and `no-store` rules.
- **Cross-page gapless** by lazily extending the `ConcatenatingAudioSource`.
- **`ETag`/`If-Range`** so a resumed stream can detect a replaced file.
- **Token refresh** before the 12 h cap for very long sessions.

---

## 16. Verify on device before trusting

1. Does `just_audio` on Android send `Range` on seek and accept `206` with an explicit `Content-Length`? Check a proxy log, not an assumption.
2. Does `just_audio_media_kit` stream HTTP URLs with `Range` at all? If not, desktop is download-only in v1.
3. Does `folderPath + fileName` produce a valid absolute path on Windows (separators, drive letters, UNC)? `tracks` is MediaStore-shaped, so this is unproven on desktop.
4. Real throughput on 2.4 GHz for a 40 to 60 MB FLAC: how many underruns before the hint fires, and is 8 concurrent streams too many for a laptop on Wi-Fi?
5. `HttpServer` backpressure with `response.addStream(File.openRead(a, b))` over a long seek-heavy session: memory flat, no descriptor leak.
6. Does the 12 h cap ever bite (pause overnight, resume next evening), and does one re-`hello` recover cleanly?
7. Does the WS survive the phone being backgrounded under `audio_service`, or does the token die while buffered playback continues?

---

## 17. Phone-as-host status (2026-12-20)

- Host role promotion (post-`v1.1.1+3`, uncommitted) is required on the host phone. Shipped `v1.1.1+3` pairs and broadcasts now-playing over LAN, but leaves `session.isPaired` false and silently drops `ConnectCommand` and `ConnectLibraryPage`.
- Phone/PC relay carries control and library metadata only: `_sendWelcome` mints `ConnectMediaGrant` only for authenticated LAN peers (`!session.relay`), so playing host-stored audio needs both devices on the same Wi-Fi. The client card states this when connected over relay.
- Android `/media` serving still resolves MediaStore `DATA`-derived `folderPath`/`fileName` via `File`; a Kotlin `ContentResolver` range channel is still required before host-local playback is trusted under scoped storage.
- Guest UI copy in `connect_screen.dart` is device-neutral (host address, browse host library, forget host, "This phone" on Android hosts).
