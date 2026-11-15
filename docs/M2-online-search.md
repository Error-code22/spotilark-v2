# M2 — Online Search + Playback

Status: audio search and single-track playback implemented; the library stays
local-first.

The entry point is a scoped source control in the existing Search screen, not
a global Online/Offline mode. Local search keeps working with no network; only
the YouTube side of the switch talks to the network.

## UI contract

- Search screen → segmented control: **Local | YouTube**.
- **Local** is the original instant library filter (titles, artists, albums).
- **YouTube** debounces the query by 450 ms, searches online, and shows video
  results with thumbnail, title, uploader and duration.
- The **link button** next to the control accepts a full YouTube URL,
  `youtu.be` link or an 11-character id.
- Tapping a result resolves its audio stream and starts playback through the
  existing audio session. The button turns into a spinner while resolving.
- Errors stay inside the YouTube pane: connection failure, rate limit and
  timeout each get a readable message plus Retry. The Local pane is unaffected.
- Nothing from the library, playlists or player requires network.

## Architecture

```
SearchScreen (Local | YouTube)
   │ query
   ▼
OnlineSearch (platform backend)
   ├─ Android: YtExtractorOnlineSearch   (NewPipe, keyless)
   └─ Desktop: YtDlpOnlineSearch         (yt-dlp ytsearchN)
   │ List<OnlineTrack>
   ▼ tap
onlineMediaItemFor(StreamResolver)
   │ resolveAudio → selected MediaStream
   ▼
MediaItem(id: youtube:<videoId>, extras: streamUrl/artUrl/…)
   │
   ▼
PlaybackHandler.setQueueAndPlay([item])
   └─ _sourceFor() prefers extras['streamUrl'] over MediaItem.id
```

### Why search is separate from resolution

Search returns lightweight metadata and does not mint signed URLs. Only the
tapped result is extracted, so a page of results costs one request, not 25.
`StreamResolver`'s 6-hour cache then makes replaying the same result instant.

### Search backends

- Android: `YtExtractorOnlineSearch` uses NewPipe through `yt_extractor` with
  `SearchFilter.videos`, 30 s timeout. No YouTube API key or quota.
- Desktop: `YtDlpOnlineSearch` runs
  `yt-dlp -J --flat-playlist "ytsearch25:<query>"`. No download; flat search
  often omits thumbnails, so the mapper falls back to
  `i.ytimg.com/vi/<id>/mqdefault.jpg`.
- Both mappers reject non-video results and anything that is not an
  11-character YouTube id.

### Session item

Online items use `MediaItem.id = 'youtube:<videoId>'` so local-only features
(favorites, lyrics, listening stats, resume checkpoints) correctly treat them
as not-a-library-track. The signed URL, optional request headers, video id and
thumbnail live in `MediaItem.extras`.

`PlaybackHandler._sourceFor` reads `extras['streamUrl']`; when absent it keeps
the original `content://` behaviour. Online items also carry a stable title,
uploader, duration and `artUrl`, which the player shell uses for its cover.

## Deliberately deferred

- **Online queue:** tapping a result replaces the queue with that one track.
  just_audio needs every source URL up front, so a multi-result queue would
  require one extraction per row before the first note. Lazy online queues
  need a resolver-aware source and are the next playback milestone.
- **Proactive URL refresh during long playback:** the resolver refuses URLs
  inside its 15-minute expiry margin, but it does not yet re-resolve a stream
  that expires while already playing. A failed `PlayerException` currently
  stops that track.
- **Downloads/offline saves:** online playback is streaming only.
- **Favorites/media-info for online tracks:** the heart is a no-op until
  online tracks get database rows or a remote identity table.
- **True 256 kbps:** still limited by `yt_extractor` 0.1.0 (see
  `M1-stream-resolver.md`).

## Verification

```powershell
flutter analyze --no-pub
flutter test test\online_search_test.dart test\online_playback_test.dart `
  test\search_screen_test.dart test\stream_selection_test.dart `
  test\stream_url_cache_test.dart test\yt_dlp_parser_test.dart `
  test\stream_test_screen_test.dart test\player_shell_test.dart
```

All 43 tests passed on 2026-11-15. Device verification of real NewPipe search
and stream playback is pending.
