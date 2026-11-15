# M7 — Video playback (media_kit / libmpv)

_Status: implemented (Dart + Gradle deps), pending device verification._
Scope per PLAN.md roadmap row **M7: "Video playback, fullscreen, landscape"**.

---

## 1. Engine decision (PLAN §2.3)

One music engine (just_audio + audio_service), one **video** engine:
`media_kit` (libmpv) — best format coverage (MKV/AVI/codec zoo), the
predecessor app's proven-on-this-machine set:

| Package | Constraint | Resolved |
|---|---|---|
| `media_kit` | ^1.1.11 | 1.2.6 |
| `media_kit_video` | ^1.2.5 | 1.3.1 |
| `media_kit_libs_video` | ^1.0.5 | 1.0.7 (native .so AAR) |
| `screen_brightness` | ^2.1.11 | 2.1.11 (left-edge gesture) |

Notable: **no direct `wakelock_plus` dependency** — `media_kit_video`'s
`Video` widget holds a wakelock ref while playing by default
(`video_texture.dart`: `wakelock = true`), and brings wakelock_plus
transitively. Manifest needed no change (INTERNET / READ_MEDIA_VIDEO /
READ_EXTERNAL_STORAGE(maxSdk 32) all present since M0/M4).

`main()` calls `MediaKit.ensureInitialized()` before `runApp`.

## 2. Architecture: the engine seam

```
lib/features/video/
  data/video_engine.dart          VideoEngine interface + MpvVideoEngine
                                  + videoEngineFactoryProvider
  presentation/video_player_screen.dart   the screen + VideoArgs
  presentation/widgets/video_controls.dart  the control layer (pure)
```

`VideoEngine` (abstract interface): position/duration/playing/completed/
error streams + imperative transport + `buildSurface()`. Production =
`MpvVideoEngine` (one `Player` + `VideoController` per screen; `Video`
letterboxed with `NoVideoControls` — the control layer is Lark's, not
media_kit's). Tests inject a fake through `videoEngineFactoryProvider`
(native libmpv does not exist under `flutter test`).

## 3. Screen ↔ Lark §7.1 mapping

| Lark id (`activity_video_player` / `video_player_item`) | Spotilark |
|---|---|
| `MainProcessVideoPlayerActivity` (portrait-first, immersive) | `VideoPlayerScreen` — `setPreferredOrientations(portraitUp)` + `immersiveSticky` on entry; portrait + manual UI mode on dispose. Lark's activity declares no `screenOrientation`, so it starts in the current (normally portrait) orientation and Rotate chooses landscape; we make portrait explicit. |
| `iv_back` / `tv_title` | head bar back / 1-line title |
| `iv_speed` (0.5×…2.0×) | speed chip cycling `kVideoSpeeds` = 0.5/0.75/1.0/1.25/1.5/2.0 |
| `iv_more` (settings sheet) | **shipped M8e** — aspect-ratio sheet: Fit (contain) / Fill (cover) / Stretch (fill); picking applies live and closes |
| `iv_play` / `iv_play_previous` / `iv_play_next` | center transport; prev/next grey at list bounds |
| `pgs_current` / `seekbar` / `pgs_total` | bottom row, live-scrub slider (start/update/end all seek) |
| `ll_lock` / `ll_unlock` | lock → only the Unlock pill remains (all gestures+controls dead) |
| `ll_switch_orientation` ("Rotate") | **shipped M8e** — portrait ↔ landscape toggle; the player opens portrait (letterboxed) and Rotate is the explicit landscape choice. Percentage gesture zones keep working in both. |
| `ll_play_as_audio` ("Listen") | **deferred** (needs media-session handoff between engines) |
| `ll_playlist` ("Queue") | the queue IS the Videos tab's sorted order; sheet **deferred → M8** |
| Online YouTube video (MP4) | **shipped** — `VideoArgs.onlineVideoId` navigates to `/video`; `video_player_screen` resolves the stream URL via `StreamResolver.resolveVideo` (NewPipe Android / yt-dlp desktop) before opening media_kit; signed URLs expire ~6 h so resume-after-pause re-resolves and seeks back; auto-pause at ~5h30m prevents mid-stream expiry |
| gesture overlay (edge swipes, double-tap, drag) | see §4 |

## Online video playback (§7.1 extension)

Online YouTube videos share the same `VideoPlayerScreen` / `media_kit` engine as local videos:

| Step | What happens |
|---|---|
| Tap "Play video (MP4)" | Search screen or track action sheet pushes `/video` with `VideoArgs(videos: [], onlineVideoId: videoId)` |
| `initState` | Detects `onlineVideoId != null`, skips local path resolution |
| `_openCurrent` | Calls `StreamResolver.resolveVideo(videoId, quality: p720)` — resolves signed video URL via NewPipe / yt-dlp |
| `engine.open(url)` | media_kit/libmpv opens the HTTP stream URL directly |
| Resume after long pause | If `sourceResolvedAt` > ~5h45m old, re-resolves URL, re-opens engine, seeks back to `_pausePosition` |
| Auto-pause | Timer at ~5h30m pauses before the URL expires mid-stream |

Signed URLs are **not cached** for online video — each open re-resolves fresh. This avoids mid-stream expiry on long videos.
| `player_error_overlay` | error screen: "Can't play this video" + message + Try again |
| double-tap preview bubble / arc Lottie ripples | **shipped M8e** — edge double-tap seeks ±10 s with an animated arc ripple + label; the gesture pills still carry brightness/volume/scrub |

## 4. Gesture map (§7.1 "Wiring" line)

| Gesture | Action |
|---|---|
| left-edge vertical swipe | brightness (`ScreenBrightness.setApplicationScreenBrightness`; seeded async from current value) |
| right-edge vertical swipe | volume (`engine.setVolume`, seeded sync) |
| horizontal drag (anywhere) | live scrub — delta/duration → `engine.seek` |
| double-tap centre | play/pause |
| single-tap centre | toggle controls (auto-hide: 4s, only while playing, re-armed by any interaction) |
| double-tap left/right | **shipped M8e:** ±10 s seek with the arc ripple (left 40% / right 40%; centre 20% stays play/pause). Lark's press-hold 5 s seek remains a deliberate deviation — double-tap is cheaper and discoverable |

Layering: outer `GestureDetector` (drags) wraps an inner one (taps); the
gesture arena resolves movement→drag, timeout→tap.

## 5. Cross-cutting contracts

- **Shell hidden** (`shellHiddenProvider`, playback_providers.dart): the
  PlayerShell renders ABOVE the Navigator (MaterialApp.builder), so its
  minibar would otherwise float over the fullscreen route. The screen flips it
  true (initState) and false (dispose). The hidden branch hides only the
  player chrome — **`widget.child` (the Navigator) stays mounted**. Removing
  the Navigator tears down the pushed route; GoRouter then rebuilds `/video`
  from its URL, which has no `extra`, so the remounted screen gets
  `VideoArgs.empty` ("No video selected") and hides the shell again — an
  endless remount loop. Session 27 fixed the original `SizedBox.shrink()`
  early return; `player_shell_test` now asserts the content survives.
- **Path reconstruction**: the DB stores no path column (M0 decision);
  playback path = `folderPath + '/' + fileName` (scanner splits MediaStore
  `DATA`). Direct path reads are granted by READ_MEDIA_VIDEO (13+) /
  READ_EXTERNAL_STORAGE (≤12).
- **Music is paused, never touched otherwise**: `audioHandlerProvider.pause()`
  before the first open. No auto-resume on exit (Lark behaviour; the
  predecessor's auto-resume was its own choice).
- **Auto-advance**: `completed` → next item in the tab list; stops at the
  last (Lark queue at list end).
- **Error policy**: `_error` only latches while `!ready` (nothing decoded
  yet) — libmpv's late warnings after playback started are ignored, matching
  Lark's open-failure-only overlay.

## 6. Test plan (12 new tests, 62 → 74)

- `video_controls_test` (5): labels/m:ss/speed formatting, enabled-state at
  bounds, seek lifecycle callbacks, locked state, disabled slider at zero
  duration.
- `video_player_screen_test` (6): open-path reconstruction + shell hidden +
  music pause + orientation channel contract (entry + dispose restore);
  transport routing + speed ladder; prev/next + auto-advance + stop at end;
  error overlay + retry + late-warning immunity; right-edge volume drag;
  empty-args defensive state.
- `player_shell_test` (+1): `shellHiddenProvider` hides the player chrome
  while the routed content stays mounted (Session-27 regression).
- `video_route_test` (Session 27): the real Videos tab → card → `go_router`
  `/video` path with `PlayerShell` in place; asserts the engine is created
  once with the tapped path and the empty state never appears. This is the
  test that would have caught the Navigator-teardown loop before a device run.

## 7. Device checklist (user's `flutter run` — Gradle deps changed)

1. Videos tab → tap a card → player opens **portrait + immersive**, music
   (if playing) pauses, screen stays awake. Rotate switches to landscape and
   back; the video is letterboxed in portrait.
2. Controls: tap toggles; auto-hide after ~4s while playing; back returns to
   the **portrait** library with the minibar restored (no video leftovers).
3. Transport: play/pause, prev/next walk the grid order, speed chip (audible
   at 2.0×), lock/unlock pill.
4. Gestures: right-edge swipe changes volume (audible + pill), left-edge
   changes brightness, horizontal drag scrubs, double-tap centre pauses.
5. Completion auto-advances to the next grid video; stops at the last.
6. A deliberately corrupt file (if any) → error overlay + Try again.
7. MKV/AVI files play (libmpv codec coverage — the whole reason for media_kit).
