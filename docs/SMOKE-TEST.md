# On-device smoke test

Run this once before calling a build "good". It takes about 20 minutes on
Windows and 10 on Android. Nothing here is automated: the point is to catch the
things only a real machine shows (file locks, UAC, a console window flashing).

Copy this file, tick the boxes, and paste back anything that fails with the
step number. Steps marked **⚠** are the ones most likely to break.

## Prerequisites

```powershell
flutter pub get
flutter run -d windows          # debug run, fastest loop
# or, for the release test:
tool\build-release.ps1
```

The release run needs `build\windows\x64\runner\Release\spotilark.exe`; the
installer needs Inno Setup 6. Both are optional for steps 1–8.

## Windows

| # | Step | Expected |
|---|---|---|
| 1 | Launch the app with an empty library. | The Music tab shows the empty state; no red screen, no spinner stuck forever. |
| 2 | Settings → Music folders → make sure your music folder is listed, then rescan. | Tracks appear; the status line stops moving. |
| 3 | Play a song, pause, drag the progress bar, skip, open the full player. | Audio starts once, never doubles; the seek lands; the mini player and full player show the same track. |
| 4 | Search a song that is not in your library (YouTube section). | YouTube rows appear after the pause; a tap plays audio. |
| 5 | **⚠** Settings → Tools → YouTube engine. | The version is shown; Update/Download works (or says the binary is missing in plain words). |
| 6 | On a YouTube row: ⋮ → **Download for offline**. | The queue shows a percentage; **no console window flashes**. If it does, note the step — it is a known watch item. |
| 7 | Wait for "Saved", then open Settings → Offline → Downloads. | The track is listed with a size; tapping it plays from disk. |
| 8 | **⚠** Disconnect the network (or turn off Wi-Fi), then play the downloaded track. | It plays. The same track's "Delete download" asks first, and afterwards plays online again. |
| 9 | **⚠** Disconnect during a download, let it fail, then tap the retry button on the failed row. | It re-queues once, not twice; reconnecting lets it finish. |
| 10 | Put a `.m3u` file in a music folder (export one from foobar2000 or VLC), then Playlists → **Import M3U playlist**. | The file is listed with a track count; importing shows "Imported N of M tracks — K not in your library". |
| 11 | **⚠** Launch the app a second time while the first is running. | The second copy exits immediately. Nothing in the database is corrupted. |
| 12 | Close everything, start the app again. | Library, playlists, downloads and settings are still there. |
| 13 | (Installer only) Run `Spotilark-1.0.0-setup.exe`, accept the licence, install, launch from the Start menu. | App starts; yt-dlp task works or fails soft; uninstall leaves your library in `%APPDATA%`/`%LOCALAPPDATA%`. |

## Android

| # | Step | Expected |
|---|---|---|
| 1 | Launch, grant audio permission. | Library scans; no ANR. |
| 2 | Play a song, lock the screen. | The notification/lock screen shows the track and controls work. |
| 3 | Search YouTube, play a result. | Audio plays through the NewPipe path. |
| 4 | Open a YouTube row's ⋮ menu and Settings → Offline. | **No download action**; the Downloads screen explains it is desktop-only. |
| 5 | Rotate the phone, switch apps, come back. | Playback continues; the UI does not reset to the library root. |

## What to report

For each **⚠** step that fails, paste:

1. the step number,
2. what you saw (a screenshot or the exact snackbar text),
3. whether it also happens in the debug run (`flutter run -d windows`).

Debug-run failures are code bugs; release-only failures usually mean a missing
native file or the installer, not Dart.
