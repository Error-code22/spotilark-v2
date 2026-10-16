# Spotilark — AI context briefing (exported from mimocode, 2026-10-04)

> **How to use:** Read this file first. It contains durable project knowledge plus the final state of the mimocode chats.
> Only dig into `transcript.md` (full chronological user/assistant text of the same chats) when you need exact wording or code-level detail — grep it.
> Raw history stays in `C:\Users\Droner-Inventer\mimocode\mimocode.db` (sessions `ses_1404b39f7ffejjohH3OOB5rhct`, `ses_1388f6ba8ffeYtm2dN1kiZEWVS`).

## Project snapshot

- **Project**: `C:\src\spotilark-app` — Flutter music/video player (Windows desktop + Android + web), **offline-first hybrid**: local files, cloud, YouTube streams.
- **Reference app**: Lark Player decompiled sources at `C:\src\spotilark-app\larkplayer-broken-up\` (package `com.dywx.larkplayer`, custom `com.snaptube.exoplayer`); real-device screenshots at `larkplayer-screenshots\`; comparison notes in `LARK_PLAYER_VS_SPOTILARK.md`.
- **Related**: `C:\src\spotilark-api` (remote `github.com/Error-code22/spotilark-api`), `spotilark-web-src\`, `railway-backend\`, `supabase\`; download output in `C:\Users\Droner-Inventer\Music\Spotilark\Downloads\`.
- **Stack**: Provider, go_router, Supabase + Render API + Cloudflare Worker proxy, just_audio + audio_service, video_player, `.env` config in `lib/config/app_config.dart`.
- **Scale** (June 2026): 26 screens, 18 widgets, 21 services, 6 providers.

## Migrated chat history (mimocode, June 2026)

| # | Session | id | when (local) | what was done |
|---|---------|----|--------------|---------------|
| A | Study spotilark-app | `ses_1404b39f7ffejjohH3OOB5rhct` | 2026-06-13 09:39–15:35 | Codebase study; SoundCloud/Splayer-style waveform progress bar in mini player; marquee title; duration labels; shuffle/repeat next to like; custom volume slider; desktop lyrics view (`lyricsOpenNotifier`); `.meta.json` sidecars for downloads; started desktop now-playing panel simplification |
| B | Spotilark app reference | `ses_1388f6ba8ffeYtm2dN1kiZEWVS` | 2026-06-14 18:41–21:14 | Video-in-songs feature (badge, shared `_SongsTab`); ported Lark Player video player (aspect modes, lock, pinch-zoom, ops panel, 10s seek); fixed local-file playback order bug in `audio_handler.dart`; stream fallback for downloaded YouTube MP4s showing 00:00; native Windows video thumbnails via Shell API → BMP |

**Open items at the last checkpoint (B):**

1. Test the stream fallback for downloaded YouTube MP4s — `flutter run -d windows`, tap red video badge on a downloaded YT MP4, watch console for `[VideoPlayer] Local file has 0 duration` / `[VideoPlayer] Falling back to stream for YouTube track`.
2. Local video cover art unverified — platform channel `com.spotilark/thumbnails` (`windows\runner\flutter_window.cpp` → `ExtractVideoThumbnail()`, GDI+ BMP save), watch for `[CoverArtWidget] Video thumbnail extraction`.
3. From session A — desktop now-playing panel cleanup not started: remove `_PanelTimeRow`, `_PanelPlaybackControls`, `_PanelSecondaryControls`, `_PanelVolumeSlider`; enlarge lyrics section to fill the panel; then `dart analyze`.

**Directives carried out of the chats:**

- Offline-first: downloaded YouTube files play locally first, fall back to `YouTubeService.resolveStreamUrl()` → network URL only when local playback fails (missing file / 0 duration).
- Desktop and mobile must share identical functionality (same `_SongsTab` widget for both).
- Study Lark Player patterns, do **not** copy decompiled code.
- Run `dart analyze` after every change.
- `flutter run -d windows` is flaky on this machine — use `flutter build windows` and run the exe directly.
- User wants plain-English explanations, no stopping mid-task, no confirmation prompts for obvious steps.

## What follows in this file

1. **Durable project knowledge** — verbatim copy of mimocode `memory\projects\global\MEMORY-spotilark.md`
2. **Checkpoint: Study spotilark-app** (session A) — verbatim
3. **Checkpoint: Spotilark app reference** (session B) — verbatim

## Other mimocode sessions mentioning spotilark

- `Casual greeting` (`ses_138021045ffeZN1VLeW68desOv`, 2026-06-14) — turned into a full Lark Player → Flutter rebuild at `C:\src\lark-player-flutter` (separate project; dark-red/maroon theme taken from the screenshots).
- `Flutter work discussion` (`ses_11211988cffeICg4s9syGxZcZJ`, 2026-06-22) — actually Jot-Flutter dark-mode work, unrelated to Spotilark despite one passing mention.

---

# 1. Durable project knowledge (MEMORY-spotilark.md)

# Spotilark / Lark Player — Discovered durable knowledge (spillover)

Extracted from MEMORY.md "Discovered durable knowledge" section. Large historical cluster of Flutter app entries, less relevant to current focus tasks.

---

**Spotilark (Flutter app)**:
- Lark Player (by Wandoujia/Snaptube) feature set to target for parity: 12 EQ presets (Custom, Bass Booster, Vocal Booster, Treble Booster, Rock, Electronic, Classic, Hiphop, Dance, Jazz, Pop, R&B), 7 reverb modes (None, Small Room, Medium Room, Large Room, Medium Hall, Large Hall, Plate), bass booster + virtualizer + LUFS loudness normalization, crossfade with duration slider, gapless/skip silence, ringtone editor (waveform + trim markers), synced karaoke-style lyrics with multi-source search, video player with gesture controls/speed/orientation/floating mode, playlist cover art editing (camera/gallery), media scan with ContentObserver, app widget, power saving mode, shortcut badges, FCM push notifications, okdownload for file downloads, beaglebuddy MP3/APE/ID3 metadata parsing, share to social, premium billing (Google Play), window mode (split-screen/PiP).
- `CoverArtWidget` supports three sources: network URL (`url`), local file path (`localFilePath` for embedded ID3 art), and `coverHint` color. Always pass `localFilePath` as fallback when displaying cover art for local tracks.
- Desktop detection pattern: `Platform.isWindows || Platform.isMacOS || Platform.isLinux`
- PlayerProvider `notifyListeners()` fires on every position/duration/playing stream tick — throttle position to 250ms and use `Selector`/`context.select` to narrow rebuilds
- HomeScreen must NOT use `Consumer2<LibraryProvider, PlayerProvider>` on the entire scaffold — split into `Consumer<LibraryProvider>` + selective `context.read`/`context.select` for player to avoid rebuilding all 6 IndexedStack tabs on every player tick
- ID3 cover art extraction is expensive (file I/O + binary parse); cache results in a top-level `Map<String, Uint8List?>` keyed by file path
- Desktop layout pattern: `Stack(Row(Expanded(content), DesktopNowPlayingPanel), Positioned(miniPlayer at bottom full-width))`. Mini player spans full window width, overlapping the desktop panel.
- Mini player Spotify-style layout: Left section (cover+title+like+shuffle+repeat), Center (waveform constrained to 500px with duration labels on both ends), Right (prev/play/next). Desktop = Row, Mobile = Row with Expanded waveform. Desktop panel simplified to track info + enlarged lyrics only.
- `WaveformProgressBar` API: `currentTime`, `duration`, `trackId`, `onSeek`, optional `activeColor`/`inactiveColor`/`height`(32)/`barCount`(180)/`barGap`(1.0). Used in mini player and now-playing screen.
- Desktop now-playing panel has no standalone seek bar — seeking is done via the mini player waveform
- **Flutter Slider always uses `OverlayPortal`** and cannot be suppressed via SliderTheme (`overlayRadius: 0` doesn't work). Any `Slider` inside a `Stack > Positioned` hierarchy will throw "no overlay widget found". Workaround: custom `GestureDetector` + `CustomPaint` slider.
- Mini player volume slider: desktop only, custom painter (`_VolumeBarPainter`), positioned between waveform and playback controls.
- `_MarqueeText` pattern: measures via `RenderBox.size.width` in `addPostFrameCallback`, animates `Transform.translate` with `repeat(reverse: true)` for bidirectional scrolling.
- `IconButton` with `tooltip` requires an Overlay ancestor — if the button is inside a `ValueListenableBuilder` or `Stack > Row > Expanded` without an Overlay, it throws "no overlay widget found". Remove the `tooltip` parameter in those contexts.
- YouTube downloads save `.meta.json` files (title, artist, thumbnail URL) alongside the media file. `_openFolder` in folders_screen.dart reads these on-the-fly for cover art.
- Desktop now-playing panel: simplified to track info + enlarged lyrics. Playback controls (play/prev/next, shuffle, repeat, like) all live in mini player. `lyricsOpenNotifier` toggles lyrics view on left side.
- Mini player has duration labels on both ends of waveform: `formatDuration(currentTime)` left, `formatDuration(duration)` right, 10px with `FontFeature.tabularFigures()`.
- 26 screens, 18 widgets, 21 services, 6 providers
- **Video-in-songs feature (IMPLEMENTED)**: Videos appear in songs list with a visual badge (▶ play icon on cover, `YT`/`VIDEO` source badge next to artist). Tap cover = audio-only, tap badge = video player. Filter removed from `home_screen.dart:411-412`. Video count shown in track count label. Desktop + mobile share `_SongsTab` widget.
- **Video player features ported (IMPLEMENTED)**: `video_player_screen.dart` now has: aspect ratio modes (Fit/Fill/Crop/4:3/16:9), screen lock (disables all gestures + controls, shows "Tap to unlock" pill), pinch-to-zoom (0.5x–3.0x, resets on video change), operations panel (Share via share_plus, Info bottom sheet), 10s double-tap seek (was 5s). Desktop MouseRegion hover controls preserved.
- **Video cover art via Windows Shell API**: `flutter_window.cpp` has `ExtractVideoThumbnail()` using `IShellItemImageFactory::GetThumbnail()` + WIC. Platform channel `com.spotilark/thumbnails` with `getVideoThumbnail` method. Dart side in `cover_art_widget.dart`. Fallback: video icon placeholder (camera/music_note icon).
- **Video icon placeholder**: `cover_art_widget.dart` detects video files by extension (`mp4`, `mkv`, `avi`, `mov`, `wmv`, `flv`, `webm`, `m4v`, `3gp`). Shows `Icons.videocam` placeholder instead of `Icons.music_note` for video files without extracted thumbnails.
- **Home screen video badge**: Red ▶ badge (26px, with shadow) on top-right of cover art for tracks with `videoUrl`. Tap badge → `onOpenVideo?.call(track)`. Tap row body → audio-only playback.
- **Lark Player decompiled sources**: `C:\src\spotilark-app\larkplayer-broken-up\` — package `com.dywx.larkplayer` (modules, features, media, data), `com.snaptube.exoplayer` (custom ExoPlayer with OpenSL, LUFS, equalizer). Comparison file at `C:\src\spotilark-app\LARK_PLAYER_VS_SPOTILARK.md`.
- **Dart getter syntax**: `Type get _name { ... }` is correct. `Type _get Name { ... }` is invalid — `_get` becomes a field name, not a getter keyword. Always use `get` after the access modifier.
- **FFmpegKit crashes on Windows**: `ffmpeg_kit_flutter` causes `node.built: is not true` rendering tree errors on Windows desktop. Do not use for video thumbnail extraction. Use native Windows Shell API (`IShellItemImageFactory::GetThumbnail()`) instead.
- **Audio handler URL processing order**: Local file detection MUST happen BEFORE any URL rewriting. The old code converted local paths (`/Users/...`) to cloud API URLs (`https://...`) because `startsWith('/')` check ran before `isLocalFile` detection. Gate: `isLocalFile` check → return early → then do URL rewriting.
- **Downloaded YouTube videos are local files**: IDs start with `yt-` but downloaded files have `storageType: StorageType.local`. Audio/video handlers must detect local file path and play locally, not try stream resolution. `isYouTube` getter returns true but doesn't mean "stream this".
- **Video player file existence check**: Always verify `File(path).exists()` before calling `VideoPlayerController.file()`. Show error state if file not found instead of crashing or showing 00:00.
- **VideoPlayerController.file() fails silently on Windows**: Some yt-downloaded video codecs (WebM/VP9) cause `controller.initialize()` to succeed but `controller.value.duration` = 0. Always check duration after init. For YouTube content, fall back to `YouTubeService.resolveStreamUrl()` → `VideoPlayerController.networkUrl()`.
- **Stream fallback pattern for downloaded YouTube content**: When local file playback fails (file missing, 0 duration, exception), check `track.isYouTube` → resolve stream URL via `YouTubeService.resolveStreamUrl(videoId)` → play via network. Non-YouTube local files show error state.
- **BMP over PNG for Windows native thumbnails**: Simplified from WIC+ComPtr PNG save to GDI+ BMP save using `<shobjidl_core.h>` + `<objbase.h>`. Reduces compilation dependencies. Larger file size but simpler implementation.
- **Duplicate code blocks cause silent class closure in Dart**: When an edit replaces code but doesn't remove the old version, orphaned code can close the class early. Fast diagnostic: count `{` vs `}` — imbalance means structural corruption. Watch for partial match on `oldString` in Edit tool.
- **Offline-first philosophy**: User stated "this spotilark is a hybrid player...so offline first" — downloaded YouTube files should play locally, but stream fallback is needed when local codec fails.


---

# 2. Checkpoint: Study spotilark-app (session A, 2026-06-13)

Topic: Mini player, desktop panel, download metadata, lyrics view, and UI simplification

# Session checkpoint
_Generated by checkpoint writer; structure preserved across updates. Edit only content under italic instructions._

## §1 Active intent
_User's most recent explicit request, verbatim block-quoted from the conversation. The verbatim quote is the ground truth for what to do — do not paraphrase._

> "in the bottom styled music indicator. can u put the durations on the ends of that slider, functional too. next to the like button, ad dthe shuffle and repeat buttons to, and if they are placed, they indicate, u know what i mean. then you see the right side now playing, remove the volume slider, the timer, shuffle, repeat, play, next, prev. then enlarge the lyrics section"

(All prior requests completed: download cover images/video playback fix, skeleton now-playing, desktop lyrics view with close button.)

## §2 Next concrete action
_User's next step, or what needs to happen next._

1. **Desktop panel removals** — Remove `_PanelTimeRow`, `_PanelPlaybackControls`, `_PanelSecondaryControls`, `_PanelVolumeSlider` from the desktop now-playing panel layout (lines ~84-94). Keep only track info + lyrics preview. This makes the lyrics section fill the entire panel.
2. **Enlarge lyrics section** — The `_PanelLyricsPreview` should take up all remaining space in the panel (use `Expanded` instead of fixed height). May need to make it a full scrollable lyrics view rather than just a 3-line preview strip.
3. **Verify mini player changes** — The duration labels + shuffle/repeat buttons were just added; may need analyzer pass to confirm no errors.

> "remove the volume slider, the timer, shuffle, repeat, play, next, prev. then enlarge the lyrics section"

## §3 Directives (this session)
_Session-specific working style. Project-wide rules are in MEMORY.md — do not duplicate._

- Use `dart analyze` after every change to verify compilation

## §4 Task tree
_Hierarchical view of tasks with current focus marked. Pulled from task tool's DB; one bullet per top-level task with status + summary._

(none — all work done inline without task tool registration)

## §5 Current work
_Description of what was being done immediately before this checkpoint._

**Mini player duration labels + shuffle/repeat (just completed):**
- `_WaveformCenter` in `mini_player.dart` now wraps waveform in a `Row` with `formatDuration(currentTime)` on the left and `formatDuration(duration)` on the right. Text uses 10px, `FontFeature.tabularFigures()`, 0.5 alpha.
- `_TrackInfoLeft` now has three action buttons after the track info: like (heart), shuffle (toggle), repeat (cycle off/all/one). Active state uses `theme.colorScheme.primary`, inactive uses 0.35 alpha.
- Added `import '../utils/duration_formatter.dart'` to `mini_player.dart`.

**Desktop panel changes (not yet started):**
- Need to remove: `_PanelTimeRow` (lines 85-86), `_PanelPlaybackControls` (lines 88-89), `_PanelSecondaryControls` (lines 90-91), `_PanelVolumeSlider` (lines 93-94)
- Need to enlarge lyrics section to fill remaining space

**Previously completed this session:**
- Download cover images fix: `_openFolder` loads `.meta.json` alongside downloaded files for cover/artist
- Video playback fix: `_openFolder` sets `videoUrl` on video tracks, routes to `VideoPlayerScreen`
- `yt_download_manager.dart` saves `.meta.json` (title, artist, thumbnail) alongside audio/video downloads
- Skeleton empty state for desktop now-playing panel
- Desktop lyrics view: `lyricsOpenNotifier` toggles `_DesktopLyricsView` on left side with close button, auto-scroll, synced/plain lyrics

## §6 Files and code sections
_Files actively being read or edited. List with one-line purpose._

- `lib/widgets/mini_player.dart` — **EDITED**: Added marquee text, centered waveform, custom volume slider, duration labels on waveform, shuffle/repeat buttons next to like.
- `lib/services/yt_download_manager.dart` — **EDITED**: Saves `.meta.json` alongside audio (audio dir) and video (video dir) downloads with title/artist/thumbnail.
- `lib/screens/folders_screen.dart` — **EDITED**: `_openFolder` loads `.meta.json` for cover/artist, sets `videoUrl` on video tracks, routes videos to `VideoPlayerScreen`. Added `dart:convert` and `video_player_screen.dart` imports.
- `lib/widgets/desktop_now_playing_panel.dart` — **EDITED**: `_EmptyState` replaced with skeleton layout; lyrics preview tap toggles `lyricsOpenNotifier` instead of pushing route. Added `app_router.dart` import.
- `lib/main.dart` — **EDITED**: Desktop layout uses `ValueListenableBuilder` on `lyricsOpenNotifier` to show `_DesktopLyricsView` on left side. Full lyrics view with close button, auto-scroll, header with track info.
- `lib/router/app_router.dart` — **EDITED**: Added `lyricsOpenNotifier` (`ValueNotifier<bool>`).
- `lib/widgets/waveform_progress_bar.dart` — **EDITED (prior)**: Splayer-style 180-bar center-aligned waveform with playhead line, hover preview, drag-to-seek.
- `lib/utils/duration_formatter.dart` — Read: `formatDuration(Duration)` returns `m:ss` string.

## §7 Discovered knowledge (cross-task)
_Facts learned during this session that may apply to future tasks._

- **Flutter Slider always uses OverlayPortal**: Cannot be suppressed via SliderTheme. Any `Slider` inside a `Stack > Positioned` or certain widget hierarchies will throw "no overlay widget found". Workaround: build a custom slider with `GestureDetector` + `CustomPaint`.
- **Mini player layout pattern**: Desktop = `Row` with `_TrackInfoLeft` (cover+title+like+shuffle+repeat), `Expanded(Center(ConstrainedBox(maxWidth:500)(Waveform)))`, `_VolumeSlider`, `_PlaybackControls`. Mobile = `Row` with `_TrackInfoLeft`, `Expanded(Waveform)`, `_PlaybackControls`.
- **`_MarqueeText` pattern**: Measures text via `RenderBox.size.width` in `addPostFrameCallback`, compares to container width. If overflow, animates `Transform.translate` back-and-forth with `repeat(reverse: true)`.
- **IconButton tooltip requires Overlay ancestor**: `IconButton` with `tooltip` parameter creates an Overlay widget internally. If the IconButton is inside a widget tree without an Overlay (e.g., inside `ValueListenableBuilder` in a `Stack > Row > Expanded`), it throws "no overlay widget found". Fix: remove the `tooltip`.
- **Download metadata persistence**: YouTube downloads save `.meta.json` files (title, artist, thumbnail URL) alongside the media file. `_openFolder` in folders_screen.dart reads these on-the-fly when listing downloaded files.

### Discovered
(none)

## §8 Errors and fixes
_Errors encountered this session and how they were resolved._

- **"no overlay widget found" on volume Slider** — Flutter's `Slider` always uses `OverlayPortal` internally; setting `overlayRadius: 0` didn't help. Fix: replaced with custom `_VolumeSlider` using `GestureDetector` + `_VolumeBarPainter` (CustomPaint).
- **"no overlay widget found" on close IconButton in _DesktopLyricsView** — `IconButton` with `tooltip` parameter requires an Overlay ancestor. The lyrics view was inside a `ValueListenableBuilder` without one. Fix: removed `tooltip: 'Close lyrics'` from the IconButton.
- **Analyzer: unused import `lyrics_screen.dart`** in `desktop_now_playing_panel.dart` — lyrics preview no longer pushes `LyricsScreen`, now toggles `lyricsOpenNotifier`. Fix: removed unused import.
- **Hot restart accessibility bridge error** — harmless, known Flutter Windows issue during hot restart.

### Dead ends
(none)

## §9 Live resources
_Runtime state: branch, uncommitted files, running processes, temp artifacts._

- Working directory: `C:\src\spotilark-app`
- Files modified this session: `lib/widgets/mini_player.dart`, `lib/services/yt_download_manager.dart`, `lib/screens/folders_screen.dart`, `lib/widgets/desktop_now_playing_panel.dart`, `lib/main.dart`, `lib/router/app_router.dart`
- Reference project: `C:\src\Splayer-main\Splayer-main` (Splayer — React/TypeScript music player with SoundCloud-style waveform)

### Execution context
(none)

### Live resources
- Working directory: `C:\src\spotilark-app`
- Reference: `C:\src\Splayer-main\Splayer-main\artifacts\music-player\src\components\WaveformScrubber.tsx`

### Session metadata
- Session ID: ses_1404b39f7ffejjohH3OOB5rhct
- Project: Spotilark (Flutter music streaming app)
- Platform: win32

## §10 Design decisions and discussion outcomes
_Decisions reached through discussion that produced no code/file artifact. Promote to MEMORY.md when proven cross-session-durable._

- **Custom volume slider over Flutter Slider**: Replaced Flutter's built-in `Slider` with `GestureDetector` + `CustomPaint` to avoid `OverlayPortal` dependency.
- **Marquee text on track title only**: Title gets `_MarqueeText` (scrolls when > 140px), artist stays as static `Text` with `TextOverflow.ellipsis`.
- **Volume slider on desktop only**: Desktop layout has volume slider; mobile relies on system volume.
- **Desktop lyrics view as left-panel replacement**: Toggling lyrics replaces the main content area on the left side (not a popup/overlay). Close button in header sets `lyricsOpenNotifier.value = false`.
- **Desktop now-playing panel simplification**: Remove playback controls (play/prev/next), secondary controls (EQ/speed/sleep/queue), volume slider, and time row from the right panel. Keep only track info + enlarged lyrics. All playback controls live in the mini player.
- **Mini player as primary control surface**: Shuffle, repeat, like, and playback controls (play/prev/next) all live in the mini player. Desktop panel becomes a lyrics/info display.
- **Duration labels on waveform**: Left shows `formatDuration(currentTime)`, right shows `formatDuration(duration)`, both 10px with tabular figures for stable width.

## §11 Open notes
_Writer-curated catch-all for items that don't fit §1-§10. May be empty._

(none)


---

# 3. Checkpoint: Spotilark app reference (session B, 2026-06-14)

Topic: Spotilark — Local/YouTube file playback fixes, video player stream fallback
# Session checkpoint
_Generated by checkpoint writer; structure preserved across updates. Edit only content under italic instructions._

## §1 Active intent
_User's most recent explicit request, verbatim block-quoted from the conversation. The verbatim quote is the ground truth for what to do — do not paraphrase._

> "offline videos fully work both as mp3 and mp4. its the cover arts thats still not being found. then i add musics mp3 and it plays too. now in youtube search downloaded mp3 only, works, and downloaded video also plays as mp3, but i go press the red play of video of the youtube downloaded one, it takes me to video player but still doesnt play, still showing 00:00 . when i go in youtube search results and choose play video, it actually plays it"

Paraphrase: Two remaining bugs: (1) local video files still have no cover art (Shell API not verified), (2) downloaded YouTube MP4 shows 00:00 in video player even though audio plays fine. YouTube search "Play Video" works because it uses stream URL, not local file.

## §2 Next concrete action
_Derived from §1 and current state. Include verbatim quote when the user gave one._

Test the stream fallback that was just added for downloaded YouTube MP4s in the video player:
1. `flutter run -d windows`
2. Download YouTube MP4 → tap red badge → should now fall back to stream URL when local file fails (VideoPlayerController.file returns 0 duration or throws)
3. Check console for `[VideoPlayer] Local file has 0 duration` or `[VideoPlayer] Falling back to stream for YouTube track` debug messages
4. Test local video cover art — check console for `[CoverArtWidget] Video thumbnail extraction` messages

## §3 Directives (this session)
_This session's specific working style. Project-level rules are in projects/<pid>/MEMORY.md — do not duplicate them here. Only put items that are session-specific._

- User explicitly stated: "i hope both desktop and mobile will share the same functionality" — the video-in-songs feature must work identically on both platforms
- User confirmed they do NOT want to copy Lark Player code verbatim — they want to study patterns and build their own implementation
- User explicitly requested: "port the whole video player system from lark player" — comprehensive video player feature port
- User clarified app philosophy: "this spotilark is a hybrid player...so offline first" — offline/local playback is the primary use case

## §4 Task tree
_Hierarchical view of tasks with current focus marked. Pulled from task tool's DB; one bullet per top-level task with status + summary._

- ✅ T1: Implement video-in-songs feature — videos appear in songs list with badge, play audio-only, tap badge opens video player. Desktop + mobile.
- ✅ T2: Port Lark Player video player features — aspect ratio modes, screen lock, pinch-to-zoom, ops panel, 10s seek.

## §5 Current work
_Description of what was being done immediately before this checkpoint. Mention specific file paths and code locations._

**Testing and fixing remaining playback bugs after initial implementation:**

**Bug fix applied — Local songs don't play audio when tapped:**
Root cause in `audio_handler.dart:80-82`: the `if (audioUrl.startsWith('/'))` URL fix was running BEFORE the local file check, converting local Unix paths to cloud API URLs.
Fix applied: moved `isLocalFile` detection to top of `playTrack()` before any URL processing. Added file existence check with `File(localPath).exists()` and a `Uri.file()` fallback.

**Bug fix applied — Downloaded YouTube MP4 shows 00:00 in video player:**
Root cause: `VideoPlayerController.file()` silently fails on Windows for some video codecs (WebM/VP9 downloaded by yt-dlp), returning 0 duration.
Fix applied at `video_player_screen.dart:116-171`: Added three-layer fallback:
  1. Try `VideoPlayerController.file()` → if duration is 0, fall back
  2. For YouTube tracks (`track.isYouTube`), call new `_playAsStream()` method that resolves stream URL via `YouTubeService.resolveStreamUrl()` and plays via `VideoPlayerController.networkUrl()`
  3. If not YouTube or stream resolution fails, show error state
Added `_playAsStream()` method and `YouTubeService` import.

**Bug fix applied — Video player shows 0 duration but no error:**
Added explicit check at `video_player_screen.dart:142-155`: after `controller.initialize()`, if `controller.value.duration.inMilliseconds == 0`, dispose the controller and try stream fallback for YouTube tracks, or show error.

**Build error fixes this session:**
- `audio_handler.dart`: Missing `import 'dart:io';` for `File` class — added
- `video_player_screen.dart:172-198`: Duplicate orphaned code block from old local file handler left behind during replacement edit — removed. This caused brace mismatch (130 opens vs 131 closes) and all methods after line 264 appearing outside the State class
- Native thumbnail code simplified: replaced WIC PNG save (required `<wincodec.h>` + `<wrl/client.h>`) with simpler GDI+ BMP save (uses only `<shobjidl_core.h>` + `<objbase.h>`)

**Cover art for local videos — still not working:**
Windows Shell API native code (`flutter_window.cpp`) with `ExtractVideoThumbnail()` has been simplified but not yet tested. Platform channel `com.spotilark/thumbnails` needs verification.

## §6 Files and code sections
_Files actively being read or modified. List with one-line purpose._

- `C:\src\spotilark-app\lib\services\audio_handler.dart` — Added `dart:io` import. Local file detection before URL processing, file existence check, Uri.file fallback
- `C:\src\spotilark-app\lib\screens\video_player_screen.dart` — Added stream fallback for YouTube downloads, `_playAsStream()` method, YouTubeService import, removed duplicate code block, error state for 0-duration videos
- `C:\src\spotilark-app\lib\widgets\cover_art_widget.dart` — Video thumbnail extraction via platform channel, `_isVideoFile()` helper, `_videoThumbCache`, video icon placeholder
- `C:\src\spotilark-app\windows\runner\flutter_window.cpp` — Simplified native thumbnail: BMP save via GDI+ instead of WIC PNG, Shell API `IShellItemImageFactory::GetThumbnail()`
- `C:\src\spotilark-app\windows\runner\flutter_window.h` — Thumbnail channel member and includes

## §7 Discovered knowledge (cross-task)
_Facts learned during this session that may apply to future tasks. Items here are candidates for promotion to projects/<pid>/MEMORY.md if they prove durable._

### Discovered

- **VideoPlayerController.file() fails silently on Windows for some codecs**: Downloaded YouTube videos may use WebM/VP9 which Windows Media Foundation can't decode. Result: `controller.initialize()` succeeds but `controller.value.duration` is 0. Must check duration after init and fall back to stream playback for YouTube content.
- **YouTube search "Play Video" works differently from downloaded MP4**: Search play creates a Track with HTTP stream URL and `StorageType.local` (bug — should be stream type). Downloaded MP4 creates Track with local file path. The search play bypasses the file player entirely.
- **Duplicate code blocks cause silent class closure**: When an edit replaces code but doesn't remove the old version, the orphaned code can close the class early. Brace counting is a fast diagnostic: `{` vs `}` imbalance means structural corruption.

### Dead ends

- **FFmpegKit for Windows video thumbnails**: Causes `node.built: is not true` rendering errors. Cannot extract frames on Windows desktop. Use Shell API instead.

## §8 Errors and fixes
_Errors encountered this session and how resolved. Newest first._

- **Missing `dart:io` import in audio_handler.dart**: `File` class not defined. Added `import 'dart:io';` at top.
- **Duplicate orphaned code block in video_player_screen.dart**: Lines 172-198 were old local file handler left behind during replacement edit. Caused brace mismatch (125 open, 125 close after fix — was 130/131). All methods after line 264 appeared outside State class, causing `mounted`, `setState`, `_controller` undefined errors. Removed duplicate block.
- **WIC PNG save compilation complexity**: Original native thumbnail code used `<wrl/client.h>` (ComPtr), `<wincodec.h>` (IWICImagingFactory), and GUID_ContainerFormatPng. Simplified to BMP save using only `<shobjidl_core.h>` + `<objbase.h>` + GDI+ BITMAPFILEHEADER.
- **Local songs don't play audio**: `audio_handler.dart` was converting all `/` paths to cloud API URLs before the local file check. Fixed by moving `isLocalFile` detection to top of `playTrack()`.
- **Downloaded YouTube MP4 shows 00:00**: `VideoPlayerController.file()` fails for some yt-dlp formats. Added duration check after init + stream URL fallback via `_playAsStream()`.

## §9 Live resources
_Runtime state: branch, uncommitted files, running processes, temp artifacts. Most volatile — don't dwell on details that change every minute._

### Execution context

- Working directory: `C:\src\spotilark-app`
- Git repo: Yes (`.git/` present)

### Live resources

- Stream fallback for YouTube MP4 just added — needs testing with `flutter run -d windows`
- Cover art Shell API native code simplified but unverified
- No running processes

### Session metadata

- Session type: Implementation + bug fix session — video-in-songs feature, video player port, then multi-round bug fixing
- Primary goals: (1) Video-in-songs ✅ (2) Video player port ✅ (3) Fix local video cover art 🔄 (4) Fix audio playback for local files ✅ (5) Fix video player for downloaded MP4s 🔄 (stream fallback added)
- Lark Player decompiled sources at: `C:\src\spotilark-app\larkplayer-broken-up\`

## §10 Design decisions and discussion outcomes
_Decisions reached through discussion that produced no immediate code/file artifact. Captures user intent or trade-off rationale future agents need to understand "why we did it this way". Promote to MEMORY.md ## Architecture decisions when proven cross-session-durable._

- **Offline-first philosophy**: User clarified "this spotilark is a hybrid player...so offline first" — downloaded YouTube files should play locally, but stream fallback is needed when local codec fails
- **User chose NOT to port entire Lark Player** — Desktop view already exists in Spotilark, so full port would waste effort. Focus on specific high-value features.
- **Video player is the priority port target** — User said "debugging my spotilark was pain" for video. Lark Player's video player has gesture controls, speed, orientation, PiP — all worth porting.
- **Video-in-songs is the killer feature** — This is what inspired Spotilark. Videos appear in songs list with a badge, play audio-only by default. Implemented first.
- **Both platforms must share the code** — User explicitly stated desktop and mobile should have identical video-in-songs functionality. Used the same `_SongsTab` widget for both.
- **No code copying from decompiled source** — User agreed to study patterns and rebuild with own implementation. Legal-safe approach.
- **Stream fallback pattern for downloaded content**: When `VideoPlayerController.file()` fails (0 duration, exception), YouTube downloads fall back to `YouTubeService.resolveStreamUrl()` → `VideoPlayerController.networkUrl()`. Non-YouTube local files show error state.
- **BMP over PNG for native thumbnails**: Simplified from WIC+ComPtr PNG save to GDI+ BMP save to reduce compilation dependencies and potential issues.

## §11 Open notes
_Writer-curated catch-all for items that don't fit §1-§10. Quotes from conversation, unresolved questions, micro-observations, miscellaneous._

- User described Lark Player's video-in-songs: "videos popping up in the songs section but with an indicator that its video, and it plays the audio of the video so i dont have to convert the video to audio just to listen to it with screen off."
- The `accessibility_bridge.cc(114)` error during hot restart is a known Flutter Windows engine bug — harmless.
- YouTube search "Play Video" creates Track with `storageType: StorageType.local` but uses an HTTP stream URL — this works because the video player checks URL patterns, not just storageType. Could be a future bug if storageType logic changes.
- The native thumbnail extraction uses BMP format which is larger than PNG but simpler to implement without WIC dependencies. May need optimization for disk space.
