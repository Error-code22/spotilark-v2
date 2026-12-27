# M9 — release build (signing, arm64, checklist)

_Status: M0–M8 are code-complete; M9 is the only **v1 shipping** milestone
left. The Gradle/signing configuration and the arm64 ABI filter are in the repo
(Session 24); the release keystore and the device pass are the user's. This
machine does not run Gradle while the phone build is the source of truth._

**M10 is post-v1.** The offline-hardening plan (`PLAN.md` §9: incremental scan,
queue restore, artwork cache, playback edge cases) must not delay this build.
Only pull an M10 item forward if this device pass reproduces a real defect.

## 1. One-time signing setup

Generate a keystore **once** and back it up (password manager + offline copy).
Without it, future updates cannot be installed over the current app.

```powershell
keytool -genkey -v -keystore android\spotilark-release.jks `
  -keyalg RSA -keysize 2048 -validity 10000 -alias spotilark
```

Then:

```powershell
Copy-Item android\key.properties.example android\key.properties
notepad android\key.properties     # fill the four values
```

| Key | Meaning |
|---|---|
| `storePassword` | keystore password (the one keytool asked for) |
| `keyPassword` | key password (Enter = same as the keystore) |
| `keyAlias` | `spotilark` (or whatever `-alias` used) |
| `storeFile` | `../spotilark-release.jks` — relative to `android/app`, so this is `android/spotilark-release.jks` |

`android/key.properties`, `*.jks` and `*.keystore` are gitignored — verify with
`git status` that none of them ever appear before committing.

## 2. Build

```powershell
flutter build apk --release --split-per-abi
```

Outputs: `build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`,
`app-armeabi-v7a-release.apk` and `app-x86_64-release.apk` (share the
**arm64-v8a** one with modern phones; each is ~40-50 MB).

- **Do not add `ndk.abiFilters` to `android/app/build.gradle.kts`.** Android's
  Gradle plugin rejects it when `--split-per-abi` sets ABI splits
  (`Conflicting configuration : 'arm64-v8a' in ndk abiFilters cannot be present
  when splits abi filters are set`). A plain universal `flutter build apk
  --release` carries all three ABIs (~126 MB); the old arm64 filter did not
  actually remove the other ABIs from the universal build. Removed 2026-12-18.
- No minify/shrink in v1 (media_kit/audio_service keep rules would need device
  testing first).
- `versionName`/`versionCode` come from `pubspec.yaml` (currently `1.1.1+3`).
  With `--split-per-abi`, Flutter offsets each APK's `versionCode` by ABI
  (`1000`/`2000`/`4000 + build`), so installed arm64 `2003` reports
  `buildNumber = 2003`; the updater strips that offset before comparing tags.
  Bump both for every distributed build.

## 3. Install

Install the APK on the phone (file manager or your usual install flow), or:

```powershell
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

**Signature trap:** while `key.properties` is absent, the release build falls
back to the **debug key** (so `flutter run --release` keeps working). Switching
from that APK to a keystore-signed one requires an uninstall first — different
signatures cannot update each other. The same applies to any previous
debug-signed install.

**Icon/asset trap:** launcher icons and bundled images are APK resources, not
Dart code. Hot reload/hot restart cannot change them; reinstall after a build.
If Android keeps showing the old icon, uninstall/reinstall or restart the
launcher. The v1 icon is the neon mark on black, not the old white-card tile.

## 4. v1 verification pass (device)

M0–M8 are code-complete; this device pass is the last M-series gate. Verify on
the signed release build, in this order:

1. **Install + migration.** Open an install that already has a v4–v8 database:
   it must migrate to v9 with library, playlists, likes, recents, lyrics,
   settings and (from v9) resume checkpoints intact. Then confirm a fresh
   install scans correctly.
2. **Library + first tap.** Scan a real MediaStore library; play from Songs,
   Albums, Artists, Folders. Check notification/lock-screen controls, queue
   order and first-tap latency after a cold start. The queue fix removed the
   O(library) metadata serialization; report if a large library is still slow.
   While playing, watch the full-player waveform and minibar line through play,
   pause, seek, track change and rotation — the position must never snap back
   to 0 mid-song. The minibar line hovers below the sheet's top edge and stops
   short of the buttons; the expanded transport is [like] [−10 s] [prev] [play]
   [next] [+10 s] and collapses on swipe-down / back only (no header chevron).
3. **Long-form resume.** Play a 10+ minute narration/podcast partway, switch
   tracks and return; force-stop the app after backgrounding and confirm the
   last checkpoint; finish it and confirm it leaves Continue listening. Short
   songs and videos must not appear there.
4. **Video.** Portrait-first open, Rotate to landscape, lock, speed, aspect
   sheet, double-tap seek ±10 s with the arc ripple, completion auto-advance.
   Open Videos → folder button, then a folder card: the folder grid is the
   player queue, and video plays increment "Most played". Test a 2K/4K file and
   note dropped frames/heat/device model.
5. **Lyrics.** Synced LRC overlay, tap-to-seek, session offset, inline editor
   and save; optional online fetch (INTERNET is in the release manifest) and
   the Settings toggle. Sidecar `.lrc` files still win when present.
6. **EQ + background survival.** Wired headset, presets, enable/disable;
   "Prevent music stop" opens the exemption dialog and the row flips to
   Allowed; "Playback notifications" reflects the real permission.
7. **Library tools.** Search (title/artist/album/folder, multi-token AND),
   multi-select Like, playlists (reorder, covers, rename/delete, save queue),
   hidden/removed restore, backup export/import round-trip, ringtone, tag edits
   and rescan survival.
8. **Settings + polish.** Theme page (mode/accent/font/cover shape/wallpaper),
   scan filters, onboarding once-only, About identity + licenses, the new
   "The mark" section, and the Share/Copy diagnostics actions.
9. **Branding.** Launcher icon is the neon mark on black at all densities; the
   no-cover placeholder and About logo match. If the old icon persists, the
   launcher cache is the cause, not the APK.

## 5. Secrets

- `GENIUS_ACCESS_TOKEN` (and the client id/secret) came from the reference
  APK's leaked resources — **rotate them** before any public build. They are
  only ever passed at build time (`--dart-define`), never committed.
- `android/key.properties` and the keystore never enter git (`.gitignore`).
- The release manifest declares INTERNET (lyrics) and
  `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (M8f); debug manifests are not a
  substitute — check the release APK, not `flutter run`.

## 6. Pre-build gate

```powershell
flutter analyze
flutter test --concurrency=1   # 193/193, schema v9, resume included
```

## 7. 1.1.0+2 addendum (2026-12-19)

- **Live invite links:** `AndroidManifest.xml` declares an exported
  `VIEW`/`DEFAULT`/`BROWSABLE` intent filter for `spotilark://live`; the router
  maps `spotilark://live`, `spotilark://live/join`, `spotilark://join` and
  legacy `/join` to `/live` with query parameters preserved. Reinstall the
  rebuilt APK (not a Dart-only hot reload) before testing invite links.
- **Windows firewall:** `installer/spotilark.iss` now creates an inbound
  `netsh advfirewall` rule for TCP 8787 during installation, so normal users
  do not configure Windows Firewall manually for Connect/Live LAN. The
  portable `spotilark.exe` has no installer rule; only the setup adds it.
- **Rebuild all artifacts after 1.1.0+2 fixes:** Windows release, split APKs
  (`flutter build apk --release --split-per-abi`) and Inno Setup installer
  (`iscc installer\spotilark.iss`). Source changes since the first 1.1.0
  artifacts include cover-art guards, 15 s default scan filter, live QR/share
  and deep links, audio+video search prefetch, online seek fix, collapsible
  library search header, non-blocking notification artwork and the long-audio
  resume-jump fix (`currentIndexStream` repeat filter + 2 s resume tolerance;
  `test/long_form_resume_jump_test.dart`).
- **Validation:** 209 targeted tests passed, plus 3 new resume-jump tests and
  80 playback-suite tests; `flutter analyze --no-pub` has only accepted
  info/warning noise plus pre-existing `remote_offline_download_test.dart`
  `engine` errors. Device verification pending (phone disconnected).
- **Artifacts rebuilt again 2026-12-19** after the long-audio resume-jump fix into
  `build/release-upload/`: arm64-v8a 44.66 MB, armeabi-v7a 40.59 MB, x86_64
  50.27 MB APKs; fresh Windows build (`data\app.so`, stub exe 0.14 MB);
  `Spotilark-1.1.0-setup.exe` 26.41 MB with firewall rule. Draft `v1.1.0+2`
  assets still need re-upload/publish and phone testing.

## 8. 1.1.1+3 update-compatibility pass (2026-12-19)

- **Version bump:** `pubspec.yaml` `1.1.0+2` → `1.1.1+3`; installer
  `MyAppVersion` `1.1.1`; Android `versionName=1.1.1`, split versionCodes
  `1003` (armeabi-v7a), `2003` (arm64-v8a), `4003` (x86_64); Windows
  `FileVersion`/`ProductVersion` `1.1.1+3`. The semantic patch bump is required
  for already-installed 1.1.0 apps to see the update: Android reports its
  split `versionCode` (`2002` on arm64) as `buildNumber`, and the old release
  code compares tag build directly (`v1.1.1+3` wins on patch, not build).
- **Updater normalization:** new `normalizeInstalledBuild` in
  `update_models.dart` strips Flutter's `--split-per-abi` ABI offset
  (`1000`/`2000`/`4000`) on Android before comparing with the release tag, so
  installed 1.1.1 split APKs (arm64 `2003` → `3`) are correctly up to date on
  `v1.1.1+3` and still detect `v1.1.1+4`. Unit tests cover this in
  `test/updater_models_client_test.dart`.
- **GitHub upload (done 2026-12-19):** published release tagged
  `v1.1.1+3` (not draft); attach
  `Spotilark-1.1.1-arm64-v8a.apk`,
  `Spotilark-1.1.1-armeabi-v7a.apk` and `Spotilark-1.1.1-setup.exe`
  (Windows updater only selects `*setup*.exe`); repo `Error-code22/spotilark-v2`
  is public (was private), so unauthenticated checks work. Published
  `v1.1.1+3` with the two APKs and the setup exe; x86_64 was skipped
  (emulator-only, and the updater's asset scoring never selects it). Shipped
  1.1.1+3 still throttles auto-checks to once per 24 h; source now uses a 1 h
  window for the next build. Manual
  Settings → About → Check for updates works immediately.
- **Artifacts rebuilt 2026-12-19** into `build/release-upload/` (only 1.1.1
  files remain): arm64-v8a 44.66 MB, armeabi-v7a 40.59 MB, x86_64 50.27 MB
  APKs, `Spotilark-1.1.1-setup.exe` 26.41 MB, runner stub exe 0.14 MB.

## 9. 1.1.1+3 published + hourly check (2026-12-19)

- **Release live:** `v1.1.1+3` published (not draft) on the now-public
  `Error-code22/spotilark-v2` with `Spotilark-1.1.1-arm64-v8a.apk`,
  `Spotilark-1.1.1-armeabi-v7a.apk` and `Spotilark-1.1.1-setup.exe`. Asset
  sizes and SHA-256 digests match `build/release-upload/` byte-for-byte.
- **End-to-end check:** the real `GithubReleaseClient`, unauthenticated, against
  the public API resolves installed `1.1.0`/build `2002` (Android) to the
  arm64 APK and installed `1.1.0`/build `2` (Windows) to the setup exe, both at
  `1.1.1+3`.
- **Cadence:** `UpdateController.throttleWindow` is now `1 h` (was `24 h`).
  Installed 1.1.1+3/1.1.0+2 binaries keep the 24 h window until they install a
  build made from this source. Unauthenticated GitHub API allows 60 requests
  per hour per IP; one check is one request.
## 10. Post-1.1.1+3 fixes (2026-12-20, uncommitted, not in the shipped build)

- **Connect host commands:** host session role promotion on authenticated frames + `_requirePaired` command guards restore pause/seek/prev/next/library browsing for paired clients (`test/connect_service_test.dart` 35 pass).
- **Online rooms:** migration `20261220120000_fix_live_room_create_crypto.sql` schema-qualifies pgcrypto in `live_room_create` and is applied to the linked Supabase project; remote probe confirmed room create, guest join and `live:<roomId>` topic access.
- **Desktop video thumbnails:** raw FFI COM shell frame extraction + in-Dart PNG encoder, persisted in `<appData>/video_thumbs` by track id (`test/album_art_source_test.dart` covers extraction/cache hit/miss). Real-file probe verified valid PNG frames for mp4/mkv.
- **Live layout/sidebar:** narrow-phone code chip scaling, scrollable QR sheet, long online-code guard, and `/live` routing fix; `test/live_layout_test.dart` adds 5 layout tests.
- **Guest start delay/online clock:** LAN room frames carry the host's resolved YouTube stream URL/headers and guests reuse them if fresh; relay frames omit signed URLs. Guest clock offset uses RTT midpoint and online guests send ping frames through the relay immediately and every 15 s (`test/room_protocol_test.dart` covers stream fields).
- **Status:** 77 targeted tests pass; analyze has only accepted deprecation/info noise. No rebuild/reinstall or commit/push was done for these fixes; shipped `v1.1.1+3` remains the current release until a rebuild is requested.
- **Debug hot restart media_kit crash:** on Flutter 3.38+ hot restart while audio/video is playing, Dart deletes the old isolate FFI trampolines while media_kit 1.2.6's libmpv handles keep running, aborting with `Callback invoked after it has been deleted`. First attempt (`clearStaleMediaKitPlayers()` in `lib/core/platform/media_kit_hot_restart.dart`) is superseded and removed: the new isolate loses the race against a live libmpv handle. Instead `tool/dev_run.ps1` wraps `flutter run`: `r` forwards hot reload, `R` kills the `flutter run` process tree and relaunches (full reload), `q`/Ctrl+C quit; `pc.cmd`, `phone.cmd`, and `flutter.cmd run` use the wrapper. Wrapper arg forwarding verified with `pc.cmd --help`; interactive keys pending a fresh launch.
- **Phone-to-phone Connect:** LAN pairing already works; the guest screenshot showed it connected Local to "Android phone" with host now-playing, while the host ignored commands/library because it ran a pre-fix build (shipped `v1.1.1+3`/old debug lacks the host session-role promotion). `connect_screen.dart` now uses device-neutral host copy, clarifies that same-Wi-Fi Connect needs no relay approval, and notes that relay browsing is metadata-only (host-local audio needs same Wi-Fi). Tested: 70 connect/remote-library tests pass; host phone must run the current debug build (APK rebuilt 11:45 or newer). Android `/media` serving still needs the Kotlin ContentResolver channel for scoped storage.
