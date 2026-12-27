# Spotilark

**A local-first media player that also happens to be able to reach the cloud.**

Hybrid music + video player inspired by [Lark Player](https://play.google.com) (offline craft,
motion design) and Spotify (library model, playlists, discovery). It works instantly and fully
offline; when signed in it can additionally sync, upload, and stream.

> **Design principle:** *open app → music is already there → tap → it plays.*
> No spinner, no network wait. Everything else serves that feeling.

---

## Status

🔄 **v1 — "Offline core" — in development.** See [`PROGRESS.md`](PROGRESS.md) for what has landed
and [`PLAN.md`](PLAN.md) for the locked foundation decisions and the milestone roadmap.

| Milestone | What you'll see | Status |
|---|---|---|
| M0 Foundation | Boots on phone, theme + router + DB skeleton | ✅ |
| M1 Library | Real songs in a scrolling list | ✅ |
| M2 Playback | Tap a song → it plays | ✅ |
| M3 Player | Minibar ⇄ full player motion, transport, queue | ✅ |
| M4 Tabs | Videos / Folders / Artists / Albums + sort + density | ✅ |
| M5 Lyrics | Synced LRC overlay, seek-on-tap | ✅ |
| M6 EQ | Real wired EQ (Android) with presets | ✅ |
| M7 Video | Fullscreen + landscape playback | ✅ |
| M8 Polish | Theme picker, sleep timer, playlists, multi-select | ✅ M8a–M8f done |
| M9 Ship | Signed APK | ◐ config done (user builds) |

---

## Tech

| | Choice |
|---|---|
| Language | Dart 3 |
| Framework | Flutter ≥ 3.38 |
| State | **Riverpod** (scoped rebuilds — no rebuild storms) |
| Routing | go_router |
| Database | SQLite (drift) — local source of truth |
| Music engine | `just_audio` + `audio_service` |
| Video engine | `media_kit` (libmpv) |
| EQ | Android `audiofx` via Kotlin platform channel |
| Backend | Supabase + Railway — *v2, kept as-is* |

**Platforms:** Android (primary) → Windows (target) → Linux (code-ready, no runner) → Web (both
engines already support it). iOS is a community port only — details in
[`docs/PLATFORMS.md`](docs/PLATFORMS.md).

**Architecture rules** (full list in [`PLAN.md`](PLAN.md) §3):
one audio engine only · no file over 400 lines · every list is a builder · screens never touch the
DB or network directly · accent colour is a runtime value, never a literal.

---

## Scope

**v1 — offline core:** library scan · 6-tab library · playback + queue · minibar ⇄ full player ·
playlists · word-level lyrics · **wired EQ** · video · search · settings · sleep timer · multi-select ·
long-form resume (narrations/podcasts) · YouTube streaming (NewPipe on Android, yt-dlp on desktop)

**v1 desktop — save for offline:** one audio-only file per track, saved as-is by yt-dlp — no ffmpeg,
no re-encoding. Downloads live in app data, never in your music folders.

**1.1.1 additions/fixes:** long mixes and narrations (10+ min) no longer jump back
to saved checkpoints (online or offline), direct seek on online streams, cover-art
eligibility guards, 15 s default scan filter (short clips hidden), audio+video
search preload (desktop default on, Android off to save data), Live room
`spotilark://live` invite links/QR sharing, and automatic Windows Firewall rule
for Connect/Live LAN. Feedback reports and Live rooms landed in 1.1.0.

**1.1.0 additions:** feedback reports (with optional recent error logs), Live rooms
with LAN/online invites, QR sharing, cover-art fixes, and search preload.

**v1 import:** Spotify and YouTube playlists by link; local `.m3u`/`.m3u8` files from your music folders
(desktop).

**v1 cleanup:** duplicate finder — same title, artist and length are grouped; extra copies are hidden,
never deleted.

**v2 — connected:** cloud sync · auth · uploads · Connect protocol · social
**v3 — extras:** audio editor · iOS (community port) · Web · waveform scrubber · M3U export

---

## Development

```bash
flutter pub get
flutter run          # Android device
flutter run -d windows   # desktop
```

On Windows, `pc.cmd`, `phone.cmd`, and `flutter.cmd run` launch through
`tool\dev_run.ps1`: `r` hot reloads, `R` does a full process relaunch (works
around the media_kit debug hot-restart crash), and `q`/Ctrl+C stops the app
tree.

### Windows build + installer

```powershell
tool\build-release.ps1
```

That runs `flutter analyze`, `flutter test`, `flutter build windows --release`,
then `iscc` if Inno Setup 6 is installed, and prints the size and SHA-256 of
each artifact. `-SkipTests` / `-SkipInstaller` skip a step.

Or step by step:

```powershell
flutter build windows --release
iscc installer\spotilark.iss   # Inno Setup 6
# -> build\installer\Spotilark-1.0.0-setup.exe
```

Before calling a build good, run the manual pass in
[`docs/SMOKE-TEST.md`](docs/SMOKE-TEST.md) — it covers the things only a real
machine shows: a flashing console, a stale yt-dlp, a locked file, the second
launch.

The setup can fetch yt-dlp during installation (checksum-verified, from its own
release) and optionally adds the RTSS overlay exclusion. Details and caveats:
[`installer/README.md`](installer/README.md).

### Release build (M9)

One-time signing setup — full checklist in [`docs/M9-release.md`](docs/M9-release.md):

```powershell
keytool -genkey -v -keystore android\spotilark-release.jks `
  -keyalg RSA -keysize 2048 -validity 10000 -alias spotilark
Copy-Item android\key.properties.example android\key.properties
# fill in the four values, then:
flutter build apk --release --split-per-abi
```

Outputs: `build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`,
`app-armeabi-v7a-release.apk`, `app-x86_64-release.apk` (share the arm64-v8a
build with modern phones). Do not add `ndk.abiFilters` to
`android/app/build.gradle.kts`: Gradle rejects it together with
`--split-per-abi`.
Without `android/key.properties` the build still works but is signed with the
debug key — fine for local testing, not for distribution.

Progress is logged append-only in [`PROGRESS.md`](PROGRESS.md) — entries are added, never deleted.

---

## Troubleshooting

- **MSI Afterburner draws FPS/GPU stats over Spotilark.** Afterburner's OSD is
  rendered by RivaTuner Statistics Server, which hooks the Direct3D 11 swapchain
  Flutter renders through. Run `tool\fix-afterburner-overlay.bat` to add a
  per-app RTSS exclusion ("application detection level: None"). Games keep their
  overlay; nothing global is changed.
- **Search or YouTube playback says yt-dlp could not be started.** Open
  Settings → Tools → YouTube engine and press **Download yt-dlp**. The binary
  lands in the app-data `tools` folder (`SPOTILARK_YTDLP` and `PATH` still
  work as fallbacks). "Unable to extract" after a YouTube change is the same
  fix: update there instead of reinstalling the app.
- **Second launch does nothing.** That is the single-instance lock: two copies
  would open the same SQLite database. Only one runs at a time.
- **Connect / Live LAN from another device cannot reach the PC.** The Windows
  installer adds the inbound firewall rule for TCP 8787 automatically; no
  manual Windows Firewall setup is needed after installing `Spotilark-1.1.1-setup.exe`.
  If you run the portable build instead, allow Spotilark (or TCP 8787) once in
  Windows Firewall, and keep both devices on the same Wi-Fi/hotspot and allow
  client isolation if the router blocks peer-to-peer traffic.
- **A download fails with "yt-dlp exited with code …" or "yt-dlp was not
  found".** Open Settings → Tools → YouTube engine: an old binary is the usual
  cause ("unable to extract"), and Update fixes it. Downloads are desktop-only
  because Android's NewPipe backend has no download API in this build.
- **Where are downloads stored?** In the app-data folder next to the album-art
  cache (`…/Spotilark/downloads/`), one audio file plus `index.json`. Deleting
  that folder only removes offline copies; playlists and the library are
  untouched.

## Provenance

Built from a full reverse-engineering teardown of Lark Player v2026.10.5, whose screen spec,
decoded player animation graph, palette system and assets are used as the design source of truth.
The predecessor project (`spotilark-app`) is kept separately as a feature-memory reference.

## License

Spotilark is free software under the **GNU General Public License v3.0** — see
[`LICENSE`](LICENSE). You can use it, study it, change it and share it; if you
distribute a modified version, it stays under the same license.

Why GPLv3 and not something more permissive: the Android build links
[NewPipe Extractor](https://github.com/TeamNewPipe/NewPipeExtractor), which is
GPLv3. Any APK that includes it must be GPLv3-compatible, so the whole app is
GPLv3 rather than mixing licenses.

`yt-dlp` is **not** part of this work. It is a separate program, fetched from
its own release when the user asks for it, and carries its own license
(Unlicense). Nothing from yt-dlp is bundled or redistributed here.

Platform targets and what a port needs: [`docs/PLATFORMS.md`](docs/PLATFORMS.md).

## Known quirks (Windows)

- **FPS / GPU counter painted over Spotilark** — MSI Afterburner's RTSS
  component injects its overlay into any process it decides to track.
  If you see an FPS counter or hardware graph painted on top of Spotilark,
  right-click the RivaTuner Statistics Server icon in the system tray ->
  Exit, or add spotilark.exe to RTSS's application list and set its
  detection level to None. Spotilark cannot block this from its own code —
  RTSS hooks into the process from outside. This is unrelated to Spotilark's
  own miniplayer overlay.

