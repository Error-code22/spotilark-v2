# Windows installer

Two files, no bundling:

| File | Job |
|---|---|
| `spotilark.iss` | Inno Setup 6 script: app files, shortcuts, optional tasks |
| `seed-ytdlp.ps1` | Optional post-install download of `yt-dlp.exe` into `<app>\tools` |

## Build

```powershell
flutter build windows --release
iscc installer\spotilark.iss
# -> build\installer\Spotilark-1.0.0-setup.exe
```

`iscc` is on `PATH` when Inno Setup 6 is installed; otherwise run
`"C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\spotilark.iss`.

**Status:** the script is written but not yet compiled on a machine with Inno
Setup, and `build\windows\...\Release` did not exist when it was written. Treat
the first build as a test, not a release.

## What the installer does

1. Copies `build\windows\x64\runner\Release\*` to the chosen folder.
2. Adds a Start-menu entry, an uninstaller, and an optional desktop icon.
3. **Download yt-dlp now** (checked): runs `seed-ytdlp.ps1`, which fetches
   `yt-dlp.exe` from the official `latest` release, checks SHA-256 against
   `SHA2-256SUMS`, and writes it to `<app>\tools\yt-dlp.exe`. Uncheck it for an
   offline install; Settings → Tools → YouTube engine can do the same later.
4. **RTSS exclusion** (unchecked, opt-in): runs `tool\rtss-exclude.ps1` with
   `-NoElevate`, which adds a per-app profile for `spotilark.exe` only. Games
   keep their overlay, and nothing global changes. On an unelevated install the
   script skips silently instead of raising a second UAC prompt; the user can
   run `tool\fix-afterburner-overlay.bat` later.

## What it deliberately does not do

- **No extractor bundling.** yt-dlp is fetched from its own release at install
  time or from inside the app. Spotilark does not ship it.
- **No media, no codecs, no ffmpeg.** Downloads save the audio stream as-is.
- **No user data in `{app}`.** The library database, settings, album art and
  downloads live in the app-data folder, so uninstalling leaves them intact.
  Delete that folder to get a clean slate.
- **No bundled media or codecs.** Spotilark itself is GPLv3 (see `LICENSE`);
  the setup shows that licence once and requires accepting it. yt-dlp is
  fetched separately and keeps its own license.

## Identify (Shazamio helper)

- The helper `tools/shazamio_helper.py` ships into `{app}\tools\`, next to
  `spotilark.exe`, so the app can resolve `<exe dir>\tools\shazamio_helper.py`
  at runtime (with a parent-directory walk as a dev fallback).
- Python 3 must be on `PATH` and the user must run `pip install shazamio`
  themselves: shazamio is user-installed, never bundled, and not a repo
  dependency. Without it, Identify reports an `import` error and fails soft.
- Identify is off by default and no audio is stored: the helper prints exactly
  one JSON line and exits 0.
- A future build must keep `tools/shazamio_helper.py` in the installed tree
  (the `[Files]` entry in `spotilark.iss`).

## Signing

The setup is unsigned, so SmartScreen shows "Windows protected your PC" until
the project has a code-signing certificate. There is no way around that for a
free project other than reputation over time.
