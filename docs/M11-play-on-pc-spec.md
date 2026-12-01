# M11 Play on PC + Open track

## Goal
From the phone's Identify result card (and any track row), tap **"Play on PC"** to start playback on the PC's speakers, regardless of whether the source is a local phone file, a YouTube result, or a Spotify import. Tap **"Open track"** to open the track detail page on both devices.

This extends the existing `playOnHost` (YouTube-only) into a general "cast to PC" for any track reference.

---

## 1. Protocol additions (`connect_protocol.dart`)

### New capabilities
```dart
static const playLocalTrack = 'play-local-track';
static const openTrack = 'open-track';
```
Add both to `ConnectCapabilities.all`.

### New message: `ConnectPlayTrack` (client → host)
```dart
class ConnectPlayTrack extends ConnectMessage {
  const ConnectPlayTrack({
    required this.trackRef,   // JSON map: {kind, id, title, artist, album, ...}
    this.quality = 'balanced128',
  });
  static const typeName = 'playTrack';
  final Map<String, dynamic> trackRef;
  final String quality;
  // toJson / fromPayload / factory
}
```
`trackRef` kinds:
- `kind: 'local'` — `id` = host library track id (int). PC resolves via its drift DB → file path → `/media/` URL.
- `kind: 'youtube'` — `id` = YouTube videoId. PC uses existing yt-dlp path.
- `kind: 'spotify'` — `id` = Spotify track id. PC resolves via Spotify importer (future; returns not-yet error for v1).
- `kind: 'url'` — `id` = direct HTTP audio URL.

### New message: `ConnectOpenTrack` (client → host or host → client)
Bidirectional:
- Phone → host: open track detail on PC (`trackRef` identifies PC library track)
- Host → phone: open track detail on phone (`trackRef` identifies phone library track)

```dart
class ConnectOpenTrack extends ConnectMessage {
  const ConnectOpenTrack({
    required this.trackRef,
    required this.target,   // 'host' | 'client'
  });
  static const typeName = 'openTrack';
  final Map<String, dynamic> trackRef;
  final String target;
}
```

### Decoder registration
Add `ConnectPlayTrack.typeName => ConnectPlayTrack.fromPayload` and `ConnectOpenTrack.typeName => ConnectOpenTrack.fromPayload` to the `ConnectMessage.decode` switch.

---

## 2. Host side (desktop)

### New capability advertised
`welcome` includes `play-local-track` and `open-track` when the host build supports them (desktop always; Android never — no local audio engine for PC playback).

### Host handler (`connect_host_controller.dart`)
- `case final ConnectPlayTrack request:` → `_onPlayTrack(session, request)`
- `case final ConnectOpenTrack request:` → `_onOpenTrack(session, request)`

### `_onPlayTrack`
Switch on `trackRef['kind']`:
- `local`: look up `trackRef['id']` in host drift DB → `folderPath`+`fileName` → build `http://host:port/media/token/trackId` URL → `PlaybackHandler.setQueueAndPlay([mediaItem])`.
- `youtube`: delegate to existing `playOnline` path (`PlaybackHandlerConnectBridge.playOnline`).
- `spotify`: return `ConnectPlayTrackFailed` with code `notSupported` ("Spotify import not yet supported on PC").
- `url`: play the direct URL.

Failure reply: `ConnectPlayTrackFailed(id, code, message)`.

### `_onOpenTrack`
- `target == 'host'`: open host track-detail route `/media/:id` (existing route).
- `target == 'client'`: not applicable on host (host doesn't run phone UI); return notSupported.

---

## 3. Phone side (client)

### New controller methods (`connect_client_controller.dart`)
```dart
/// Casts any track reference to the PC. Returns false if not connected or
/// the host lacks play-local-track.
bool playTrackOnHost({
  required Map<String, dynamic> trackRef,
  String quality = 'balanced128',
});

/// Asks the PC (or the phone, depending on target) to open a track detail.
bool openTrack({
  required Map<String, dynamic> trackRef,
  required String target,   // 'host' | 'client'
});
```

### Gates
- `canPlayTrackOnHost` = `isConnected && !isRelay && _supports(play-local-track)`
- `canOpenTrack` = `isConnected && !isRelay && _supports(open-track)`

### Transport
Send `ConnectPlayTrack` / `ConnectOpenTrack` JSON via `transport.send(...)`. On `ConnectPlayTrackFailed`, show the failure message as a snackbar/toast.

---

## 4. Phone UI

### Identify result card (identify_page.dart)
Add two optional actions below "Find on YouTube":
- **"Play on PC"** — shown when `canPlayTrackOnHost` and `result` has a usable trackRef. Builds `trackRef` from recognition: `kind: 'youtube'` if we can resolve to YouTube (future), else `kind: 'local'` won't work (phone doesn't have host's library id). For v1 MVP: show it only when the recognition flow can produce a YouTube-compatible ref, or when the host advertises `play-local-track` and we fall back to searching YouTube on the PC.

Actually simpler v1: **"Play on PC"** sends `trackRef: {kind: 'youtube', id: <youtubeVideoId>}` reusing `ConnectPlayOnline` under the hood when a YouTube videoId is known; otherwise it resolves via the host's `resolveDelegate` (Send-to-PC slice). For the Identify card, we don't have a YouTube id from shazamio, so v1 plays the *search* result: host searches YouTube for "artist title" and plays the first match.

Hmm — that's the resolveDelegate path. Let me keep it concrete:

**Identify result card v1 actions:**
1. "Find on YouTube" — existing (phone search).
2. "Play on PC" — host searches YouTube for `<artist> <title>` and plays the first result. Uses `playOnHost`-style `ConnectPlayOnline` with a resolved videoId, OR a new `ConnectPlayTrack` with `kind: 'youtube'` + a placeholder id that the host resolves via search.

I'll go with: **"Play on PC"** sends `ConnectPlayTrack(trackRef: {kind: 'youtube-search', query: '<artist> <title>'})`. Host resolves the search via its existing YouTube search and plays the first result.

3. **"Open track"** — shown when `matchedTrackId != null`. Sends `ConnectOpenTrack(trackRef: {kind: 'local', id: matchedTrackId}, target: 'host')` → PC opens `/media/:id`. On phone, matchedTrackId is the PC's id so "Open track on phone" is hidden.

### Track detail pages
- PC: `/media/:id` already exists (GroupTracksScreen / media_info). Reuse it.
- Phone: new `/track/:id` route showing track detail (title, artist, album, art, play button). Minimal v1: a simple scaffold with the fields.

### Library rows (remote_library_page.dart)
Add long-press context menu on PC library rows:
- "Play on PC" — redundant (already on PC), hide.
- "Open track" — opens `/media/:id` on PC.
Local library rows:
- "Play on PC" — sends `ConnectPlayTrack(trackRef: {kind: 'local', id: trackId})`.
- "Open track" — opens phone `/track/:id`.

---

## 5. What is NOT in v1
- Spotify track resolution on PC (returns notSupported).
- Background PC playback when app is closed.
- Phone opening a PC track id (cross-platform id mismatch).

---

## 6. Tests (deferred to test session)
- Protocol encode/decode for ConnectPlayTrack / ConnectOpenTrack.
- Host `_onPlayTrack` with local/youtube/spotify/url kinds.
- Phone `playTrackOnHost` / `openTrack` gates and transport sends.
- Widget tests for Identify card actions and library long-press menu.
