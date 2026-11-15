# M1 — Stream Resolver

Status: implemented (backend + tests), not yet wired to a screen/player.

The resolver turns a YouTube video id into a signed, playable URL without a
backend server. Extraction happens on the device; signed URLs expire after
roughly six hours, so the resolver caches the **extraction** (metadata + all
renditions) and re-extracts before expiry.

## Flow

```
videoId
  │
  ▼
StreamResolver ──cache hit?──► MediaExtraction ──selectAudio/Video──► ResolvedMedia
  │                                    ▲
  │ miss / stale                       │
  ▼                                    │
MediaExtractor (platform backend) ─────┘
  ├─ Android: YtExtractorMediaExtractor  (NewPipe via yt_extractor)
  └─ Desktop: YtDlpMediaExtractor        (system yt-dlp -J)
```

## Files

| File | Responsibility |
|------|----------------|
| `lib/features/streaming/stream_models.dart` | `AudioQuality`, `VideoQuality`, `MediaStream`, `MediaExtraction`, `ResolvedMedia`, errors, id normalisation |
| `lib/features/streaming/media_extractor.dart` | Backend interface |
| `lib/features/streaming/yt_extractor_media_extractor.dart` | Android/NewPipe backend |
| `lib/features/streaming/yt_dlp_media_extractor.dart` | Desktop yt-dlp backend + JSON normaliser |
| `lib/features/streaming/stream_selection.dart` | Pure rendition selection (data-saver caps) |
| `lib/features/streaming/stream_url_cache.dart` | 6 h TTL, 15 min refresh margin, in-flight dedupe |
| `lib/features/streaming/stream_resolver.dart` | Cache + selection application service |
| `lib/features/streaming/streaming_providers.dart` | Riverpod wiring |
| `tool/stream_smoke.dart` | Desktop smoke test against real yt-dlp |

## Quality policy

- `AudioQuality`: 32 / 64 / 128 / 256 kbps ceilings.
- Selection picks the highest stream under the ceiling, with one exception:
  a stream up to 10 % above the ceiling wins when the next stream below is
  much farther away. YouTube often reports a nominal 128 kbps track as
  129–130 kbps; dropping to 48 kbps for those 2 kbps would be worse.
- AAC/MP4 wins over Opus/WebM on a bitrate tie (safer across Android codecs).
- If every stream is above the ceiling, the lowest one is returned and
  `audioWasCapped` is true; data-saver degrades instead of failing.
- Video picks the tallest stream at or below the target; `best` ignores the
  ceiling. At equal height a muxed stream wins.
- Video-only selections return a separate audio stream for the playback
  layer to merge (DASH).

## Cache contract

- Keyed by video id; one extraction feeds every quality choice.
- TTL comes from `MediaExtraction.ttl` (default 6 h).
- Entries inside the 15 min refresh margin are treated as stale.
- Concurrent requests share one in-flight future.
- `forceRefresh: true` bypasses a still-valid entry; the playback layer will
  use it for long videos when the remaining TTL gets low.
- The cache is in memory. App restart re-extracts; signed URLs are not
  persisted on purpose.

## Platform notes

### Android

- `yt_extractor: ^0.1.0` wraps NewPipe Extractor on-device.
- Android build needs the JitPack repository and core-library desugaring;
  both are configured in `android/build.gradle.kts` and
  `android/app/build.gradle.kts`.
- Mobile never invokes yt-dlp.

### Desktop

- Uses `yt-dlp` from `PATH`, or `SPOTILARK_YTDLP` for an explicit binary.
- Optional cookie file: `SPOTILARK_COOKIES=/path/to/cookies.txt`.
- Bundling a yt-dlp binary next to the app is a later packaging step; the
  extractor already accepts an explicit path.

### 256 kbps / cookies

`yt_extractor` 0.1.0 does not expose authentication, cookies, or `po_token`.
The `high256` ceiling is therefore "best available, up to 256 kbps" on
Android — currently ~130 kbps Opus/AAC for typical videos. True 256 kbps
requires a cookie-aware Android extractor or a plugin fork; that is deferred
and should be tracked separately.

## Verification

```powershell
flutter analyze --no-pub
flutter test test\stream_selection_test.dart test\stream_url_cache_test.dart test\yt_dlp_parser_test.dart

# Desktop only, needs yt-dlp + network:
dart run tool\stream_smoke.dart
```

The smoke test prints real title/duration plus audio/video renditions. On
2026-11-15 it returned 4 audio and 23 video renditions for
`dQw4w9WgXcQ` (the 720p/1080p renditions are video-only, as expected for
DASH).

## Next

1. Wire `streamResolverProvider` into playback/search (M2).
2. Merge separate video+audio DASH streams for video playback.
3. Add the data-saver setting UI and persist the selected quality.
4. Cookie-aware Android extraction for true 256 kbps.
5. Bundle/locate yt-dlp for desktop release builds.

## Resume-refresh (added after M1 hand-off)

Signed YouTube URLs expire ~6 h. If a user pauses a stream and resumes after
the URL has expired, playback would fail. To prevent this:

- `PlaybackHandler` records `_sourceResolvedAt` whenever `setQueueAndPlay`
  loads a new queue.
- On `play()` after a pause, if the source is older than ~5h45m, the handler
  calls `onRefreshSource` (supplied by `main()` via `StreamResolver`) to
  fetch a fresh signed URL, re-opens the source via `setQueueAndPlay`, and
  seeks back to the paused position.
- An auto-pause timer fires at ~5h30m so the URL never expires mid-stream.
  The user taps resume to re-resolve and continue.
- `onAutoPaused` fires when the timer pauses playback; the UI can use it for
  a snackbar.
- The same tracking exists in `video_player_screen.dart` for online video
  (no-op for now since local file paths never expire; ready when online
  video playback is wired).

### Files changed

| File | Change |
|------|--------|
| `lib/core/audio/audio_handler.dart` | `_sourceResolvedAt`, `_pausePosition`, `_autoPauseTimer`, `onRefreshSource`/`onAutoPaused` callbacks, stale-refresh in `play()`, auto-pause in `skip*`/`stop`/`disposePlayer` |
| `lib/main.dart` | Creates `StreamResolver`, passes `onRefreshSource` and `onAutoPaused` to `initAudioService` |
| `lib/features/video/presentation/video_player_screen.dart` | `_sourceResolvedAt`, `_pausePosition`, `_currentPath`, auto-pause timer, stale-refresh on resume |
