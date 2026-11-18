#requires -version 5.1
<#
.SYNOPSIS
    Stops MSI Afterburner's on-screen display from drawing over Spotilark.

.DESCRIPTION
    Afterburner's OSD is rendered by RivaTuner Statistics Server (RTSS).
    RTSS hooks the Direct3D 11 swapchain that Flutter creates through ANGLE,
    so it treats Spotilark like a 3D application and overlays it.

    This script creates an RTSS per-application profile
    (Profiles\spotilark.exe.cfg) whose application detection level is "None".
    RTSS then ignores the process entirely, while every other profile -
    games, your overclock, your OSD hotkey - is left alone.

    Safe to run more than once. Does nothing if RTSS is not installed.
    Needs elevation because RTSS lives under Program Files; the script
    re-launches itself with a UAC prompt when it is not already elevated.

.PARAMETER ExeName
    Executable to exclude. Default: spotilark.exe

.PARAMETER Uninstall
    Delete the exclusion profile instead of creating it.

.PARAMETER Force
    Replace an existing spotilark.exe.cfg. Without this the script refuses
    to touch a profile it did not create.

.PARAMETER NoElevate
    Never ask for elevation. When the process is not already elevated the
    script prints what it would do and exits 0. The installer uses this so an
    unelevated setup cannot raise a second UAC prompt.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tool\rtss-exclude.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tool\rtss-exclude.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [string]$ExeName = 'spotilark.exe',
    [switch]$Uninstall,
    [switch]$Force,
    [switch]$NoElevate
)

$ErrorActionPreference = 'Stop'

# --- elevation -------------------------------------------------------------

$principal = New-Object Security.Principal.WindowsPrincipal(
    [Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    if ($NoElevate) {
        Write-Host 'Not running elevated; skipping the RTSS exclusion.'
        Write-Host 'Run tool\fix-afterburner-overlay.bat later to apply it.'
        exit 0
    }
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($ExeName -ne 'spotilark.exe') { $arguments += @('-ExeName', $ExeName) }
    if ($Uninstall) { $arguments += '-Uninstall' }
    if ($Force) { $arguments += '-Force' }
    Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments -Verb RunAs
    exit 0
}

# --- locate RTSS -----------------------------------------------------------

function Find-Rtss {
    $candidates = New-Object System.Collections.Generic.List[string]

    $keys = @(
        'HKLM:\SOFTWARE\WOW6432Node\Unwinder\RTSS',
        'HKLM:\SOFTWARE\Unwinder\RTSS',
        'HKCU:\Software\Unwinder\RTSS'
    )
    foreach ($key in $keys) {
        if (-not (Test-Path -LiteralPath $key)) { continue }
        $properties = Get-ItemProperty -LiteralPath $key
        foreach ($name in @('InstallPath', 'InstallDir', 'Path', 'ExePath')) {
            $property = $properties.PSObject.Properties[$name]
            if ($null -eq $property -or [string]::IsNullOrWhiteSpace($property.Value)) { continue }
            $path = [string]$property.Value
            if ($path -like '*.exe') { $path = Split-Path -Parent $path }
            $candidates.Add($path)
        }
    }

    $process = Get-Process -Name 'RTSS' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path } | Select-Object -First 1
    if ($process) { $candidates.Add((Split-Path -Parent $process.Path)) }

    foreach ($base in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if ([string]::IsNullOrWhiteSpace($base)) { continue }
        $candidates.Add((Join-Path $base 'RivaTuner Statistics Server'))
    }

    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        if (Test-Path -LiteralPath (Join-Path $candidate 'Profiles') -PathType Container) {
            return $candidate
        }
    }
    return $null
}

# --- INI helper ------------------------------------------------------------

function Set-IniValue {
    param(
        [System.Collections.Generic.List[string]]$Lines,
        [string]$Section,
        [string]$Key,
        [string]$Value
    )
    $header = "[$Section]"
    $sectionIndex = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i].Trim() -ieq $header) { $sectionIndex = $i; break }
    }
    if ($sectionIndex -lt 0) {
        $Lines.Add($header)
        $Lines.Add("$Key=$Value")
        return
    }
    $end = $Lines.Count
    for ($i = $sectionIndex + 1; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i].Trim().StartsWith('[')) { $end = $i; break }
    }
    for ($i = $sectionIndex + 1; $i -lt $end; $i++) {
        if ($Lines[$i] -imatch "^\s*$([regex]::Escape($Key))\s*=") {
            $Lines[$i] = "$Key=$Value"
            return
        }
    }
    $Lines.Insert($end, "$Key=$Value")
}

function Restart-RtssIfNeeded {
    param([bool]$WasRunning, [string]$InstallDir)
    if (-not $WasRunning) { return }
    $exe = Join-Path $InstallDir 'RTSS.exe'
    if (Test-Path -LiteralPath $exe) {
        Start-Process -FilePath $exe | Out-Null
        Write-Host '  RTSS restarted.'
    }
}

# --- main ------------------------------------------------------------------

$rtss = Find-Rtss
if (-not $rtss) {
    Write-Host 'MSI Afterburner / RivaTuner Statistics Server not found.'
    Write-Host 'Nothing to do: Spotilark will not be overlaid on this machine.'
    exit 0
}

$profilesDir = Join-Path $rtss 'Profiles'
$profilePath = Join-Path $profilesDir "$ExeName.cfg"
Write-Host "RTSS:    $rtss"
Write-Host "Profile: $profilePath"

$rtssWasRunning = @(Get-Process -Name 'RTSS' -ErrorAction SilentlyContinue).Count -gt 0
if ($rtssWasRunning) {
    Write-Host '  Closing RTSS so it cannot overwrite the profile on exit...'
    Get-Process -Name 'RTSS' -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Milliseconds 800
}

if ($Uninstall) {
    if (Test-Path -LiteralPath $profilePath) {
        Remove-Item -LiteralPath $profilePath -Force
        Write-Host "  Removed $ExeName exclusion. The overlay will come back."
    }
    else {
        Write-Host '  No exclusion profile was present.'
    }
    Restart-RtssIfNeeded -WasRunning $rtssWasRunning -InstallDir $rtss
    exit 0
}

if ((Test-Path -LiteralPath $profilePath) -and -not $Force) {
    Write-Host '  A profile for this executable already exists; leaving it alone.'
    Write-Host '  Re-run with -Force to replace it.'
    Restart-RtssIfNeeded -WasRunning $rtssWasRunning -InstallDir $rtss
    exit 0
}

# Start from RTSS's own exclusion template when it ships one for a similar
# media app, otherwise from the global profile. Either way we only change
# two values, so the rest of the profile matches this RTSS version.
$lines = New-Object System.Collections.Generic.List[string]
$template = $null
foreach ($name in @('VLC.exe.cfg', 'mpc-hc64.exe.cfg', 'spotify.exe.cfg')) {
    foreach ($dir in @($profilesDir, (Join-Path $rtss 'ProfileTemplates'), (Join-Path $rtss 'ProfileTemplates\Profiles'))) {
        $candidate = Join-Path $dir $name
        if (Test-Path -LiteralPath $candidate) { $template = $candidate; break }
    }
    if ($template) { break }
}
if (-not $template) {
    foreach ($name in @('Global', 'Config')) {
        foreach ($dir in @($profilesDir, (Join-Path $rtss 'ProfileTemplates'))) {
            $candidate = Join-Path $dir $name
            if (Test-Path -LiteralPath $candidate) { $template = $candidate; break }
        }
        if ($template) { break }
    }
}
if ($template) {
    Write-Host "  Base profile: $template"
    Get-Content -LiteralPath $template | ForEach-Object { $lines.Add($_) }
}

# AppDetectionLevel 0 = the UI's "Application detection level: None".
# EnableOSD 0 is belt and braces: no overlay even if a hook still attaches.
Set-IniValue -Lines $lines -Section 'Hooking' -Key 'AppDetectionLevel' -Value '0'
Set-IniValue -Lines $lines -Section 'OSD' -Key 'EnableOSD' -Value '0'

if (Test-Path -LiteralPath $profilePath) {
    Copy-Item -LiteralPath $profilePath -Destination "$profilePath.bak" -Force
    Write-Host "  Backed up the old profile to $profilePath.bak"
}
Set-Content -LiteralPath $profilePath -Value $lines -Encoding ASCII

Write-Host "  Wrote $ExeName exclusion (application detection level: None)."
Restart-RtssIfNeeded -WasRunning $rtssWasRunning -InstallDir $rtss
Write-Host 'Done. Launch Spotilark and the Afterburner overlay should be gone.'
