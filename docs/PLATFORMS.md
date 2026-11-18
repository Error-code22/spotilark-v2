# Platform status

Spotilark is one Flutter codebase. The library, playlists, playback, search,
lyrics, Connect and downloads (where supported) are shared code — not separate
ports.

| Platform | Status | Notes |
|---|---|---|
| **Android** | ✅ primary target | NewPipe backend for YouTube (no account, no API key). Downloads are absent: the extractor has no download API. |
| **Windows** | ✅ desktop target | yt-dlp backend. Release build + installer scripted (`installer/`), not yet compiled here. |
| **Linux** | 🟡 code-ready, unbuildable | Same desktop code as Windows, but the `linux/` runner folder is not committed, so `flutter build linux` has nothing to build. Adding it is `flutter create --platforms=linux .` plus a review of the native bundle. |
| **macOS** | ❌ not targeted | Would need a `macos/` runner plus the same yt-dlp tool flow. Untested. |
| **Web** | ❌ not targeted | Both audio and video engines can run on web, but the app assumes a real filesystem (scan, downloads, database) and has no web store. |
| **iOS** | ❌ community port | See below. |

## iOS

There is no `ios/` runner in this repo, and the project does not claim iOS
support. Three reasons:

1. **No side-loading.** Getting the app onto a phone needs an Apple developer
   account (paid for TestFlight/App Store) or a 7-day self-signed build. That
   contradicts "free, no account".
2. **Background audio + file access** need entitlements and a different
   library-scan story (iOS has no shared music folder).
3. **YouTube extraction** on iOS would need a different backend than either
   NewPipe or yt-dlp.

A community port is welcome: the shared `lib/` code is platform-neutral except
for the explicit `Platform.is…` checks (`downloadsSupportedProvider`, the
yt-dlp locator, the single-instance lock). Those are the seams to replace.
Publish the port under the same licence as this repo.

## Desktop dependencies

| Need | How it works | Extra install? |
|---|---|---|
| YouTube metadata + streams | `yt-dlp` found next to the exe, in app-data `tools/`, on `PATH`, or via `SPOTILARK_YTDLP` | Fetched by the installer or Settings → Tools |
| Audio playback | `just_audio` + media_kit (libmpv, bundled) | No |
| Video playback | media_kit (libmpv, bundled) | No |
| Saving audio offline | `yt-dlp -f bestaudio` — the stream is kept as-is | **No ffmpeg** |
| Installer | Inno Setup 6 (`iscc`) at build time only | Build machine only |
