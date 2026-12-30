; Inno Setup 6 script for the Windows build of Spotilark.
;
; Build order (see installer/README.md):
;   1. flutter build windows --release
;   2. iscc installer\spotilark.iss
;
; Output: build\installer\Spotilark-<version>-setup.exe
;
; Design notes:
;   - yt-dlp is NOT bundled. The "Download yt-dlp now" task fetches the
;     official binary from its GitHub release, verifies SHA-256, and writes it
;     to {app}\tools, which is exactly where the app looks for a bundled copy.
;     The same task installs QuickJS (qjs.exe), the JavaScript runtime yt-dlp
;     needs for YouTube since 2026. Skipping the task leaves the app fully
;     usable; Settings > Tools can download both later.
;   - The RTSS task is opt-in and unchecked. It only changes a per-app profile
;     for spotilark.exe; games and the global Afterburner/RTSS setup are left
;     alone.
;   - User data (library database, settings, album art, downloads) lives in
;     %APPDATA%/LOCALAPPDATA, not {app}, so upgrades and uninstalls keep it.

#define MyAppName "Spotilark"
#define MyAppVersion "1.1.1+4"
#define MyAppPublisher "Spotilark"
#define MyAppExeName "spotilark.exe"

[Setup]
AppId={{8E4C3F2A-6B1D-4A57-9F3C-2D1B7A5E9C04}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\{#MyAppExeName}
OutputDir=..\build\installer
OutputBaseFilename=Spotilark-{#MyAppVersion}-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
; The GPLv3 text is shown once and must be accepted before files are written.
LicenseFile=..\LICENSE
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; Lowest privilege installs per-user under %LOCALAPPDATA%\Programs; the user can
; choose an all-users install on the privileges page. Either way the tools
; folder is writable by the user who will run the app.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "downloadytdlp"; Description: "Download yt-dlp now (YouTube search and offline downloads)"; GroupDescription: "YouTube engine:"
Name: "rtss"; Description: "Exclude Spotilark from the MSI Afterburner overlay (RTSS) — restart Spotilark after install"; GroupDescription: "Overlay:"; Flags: unchecked

[Files]
; Flutter's Release folder: spotilark.exe, flutter_windows.dll, data\, plugins.
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; Scripts that live next to the app so the Tools screen and the user can re-run
; them. seed-ytdlp.ps1 writes to {app}\tool\..\tools.
Source: "seed-ytdlp.ps1"; DestDir: "{app}\tool"; Flags: ignoreversion
Source: "..\tool\rtss-exclude.ps1"; DestDir: "{app}\tool"; Flags: ignoreversion
Source: "..\tool\fix-afterburner-overlay.bat"; DestDir: "{app}\tool"; Flags: ignoreversion

; Shazamio "Identify" helper: the app loads <exe dir>\tools\shazamio_helper.py
; at runtime (with a parent-directory walk as a dev fallback). shazamio itself
; is user-installed and never bundled.
Source: "..\tools\shazamio_helper.py"; DestDir: "{app}\tools"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{#MyAppName} tools"; Filename: "{app}\tool"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
; Both scripts fail soft: the install succeeds even offline or without RTSS.
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\tool\seed-ytdlp.ps1"""; \
  StatusMsg: "Downloading the YouTube engine (yt-dlp + QuickJS)..."; \
  Flags: runhidden waituntilterminated; Tasks: downloadytdlp

; -NoElevate keeps this from raising a second UAC prompt during setup: an
; unelevated install simply skips the exclusion and points at the .bat helper.
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\tool\rtss-exclude.ps1"" -NoElevate"; \
  StatusMsg: "Adding the RTSS exclusion..."; \
  Flags: runhidden waituntilterminated; Tasks: rtss

; Allow Spotilark to accept inbound LAN connections (phone → PC on port 8787).
; If the installer is not elevated this silently fails and Windows will prompt
; the user the first time Spotilark listens — either way the user never has to
; open Advanced Firewall manually.
Filename: "netsh"; \
  Parameters: "advfirewall firewall add rule name=""Spotilark Connect"" dir=in action=allow program=""{app}\{#MyAppExeName}"" enable=yes profile=any"; \
  StatusMsg: "Allowing Spotilark through Windows Firewall..."; \
  Flags: runhidden waituntilterminated skipifdoesntexist

Filename: "{app}\{#MyAppExeName}"; \
  Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; \
  Flags: nowait postinstall skipifsilent

[UninstallRun]
; Undo only the per-app profile this installer added, if it was added.
Filename: "powershell.exe"; \
  Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\tool\rtss-exclude.ps1"" -Uninstall -NoElevate"; \
  Flags: runhidden waituntilterminated
