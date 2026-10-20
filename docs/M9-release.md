# M9 — release build (signing, arm64, checklist)

_Status: the Gradle/signing configuration and the arm64 ABI filter are in the
repo (Session 24). The **release build itself is run by the user** — this
machine does not run Gradle while the phone build is the source of truth._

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
flutter build apk --release
```

Output: `build\app\outputs\flutter-apk\app-release.apk`.

- The APK contains **arm64-v8a only** (`ndk.abiFilters` in
  `android/app/build.gradle.kts`). That is the v1 target; libmpv alone would
  otherwise add ~40 MB per ABI.
- No minify/shrink in v1 (media_kit/audio_service keep rules would need device
  testing first).
- `versionName`/`versionCode` come from `pubspec.yaml` (`version: 1.0.0+1`).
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

## 4. v1 verification pass (device)

Everything from M6-M8 is still pending your device check. On the release build
verify, in order:

1. Library scan + audio playback + notification/lock-screen controls
   (`POST_NOTIFICATIONS` prompt appears on the first play on Android 13+).
2. EQ (wired headset), presets, enable/disable.
3. Lyrics: synced LRC, tap-to-seek, online fetch (needs INTERNET — present in
   the release manifest since M8d) and the Settings toggle.
4. Video: landscape, lock, speed, **rotate**, **aspect sheet**, **double-tap
   seek ±10 s with the arc ripple**, completion auto-advance.
5. Search (head magnifier), multi-select (Songs), playlists, hidden-songs
   restore.
6. Settings → Playback: "Prevent music stop" opens the exemption dialog and the
   row flips to Allowed; "Playback notifications" reflects the real permission.
7. Migrations: an install that had a v4/v5 database must open at v6 with the
   library and settings intact (hot restart is enough for a schema bump, but
   the M8f Kotlin channel needs this full rebuild anyway).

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
flutter test          # 145/145 at M9
```
