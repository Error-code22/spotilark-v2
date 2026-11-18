# Downloads the official yt-dlp binary into <app>\tools.
#
# Used by the installer's optional "Download yt-dlp now" task. It is the same
# file the in-app Tools screen fetches, from the same release, with the same
# SHA-256 check against SHA2-256SUMS. Nothing is installed when the checksum
# cannot be verified.
#
# The script never fails the install: a missing yt-dlp is a working app, just
# without YouTube search or offline downloads, and Settings > Tools can fetch
# it later.
#
# Kept ASCII-only so Windows PowerShell 5.1 reads it without an encoding hint.

#requires -version 5.1
[CmdletBinding()]
param(
    [string]$Destination = (Join-Path $PSScriptRoot '..\tools'),
    [string]$ReleaseBaseUrl = 'https://github.com/yt-dlp/yt-dlp/releases/latest/download',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$asset = 'yt-dlp.exe'
$target = Join-Path $Destination $asset

if ((Test-Path -LiteralPath $target) -and -not $Force) {
    Write-Host "yt-dlp is already present at $target."
    exit 0
}

$temp = Join-Path $env:TEMP ('yt-dlp-' + [guid]::NewGuid().ToString('N') + '.exe')
try {
    $sums = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 60 `
            -Uri "$ReleaseBaseUrl/SHA2-256SUMS").Content
    $line = ($sums -split "`n") |
        Where-Object { $_ -match '^([0-9a-fA-F]{64})\s+\*?yt-dlp\.exe\s*$' } |
        Select-Object -First 1
    if (-not $line) {
        throw 'The release publishes no SHA-256 entry for yt-dlp.exe.'
    }
    $expected = ($line -replace '^([0-9a-fA-F]{64}).*$', '$1').ToLowerInvariant()

    Invoke-WebRequest -UseBasicParsing -TimeoutSec 600 `
        -Uri "$ReleaseBaseUrl/$asset" -OutFile $temp
    $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $temp).Hash.ToLowerInvariant()
    if ($actual -ne $expected) {
        throw 'Checksum mismatch: the download was discarded.'
    }

    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Move-Item -Force -LiteralPath $temp -Destination $target
    Write-Host "yt-dlp installed: $target"
}
catch {
    Write-Warning "yt-dlp was not installed: $($_.Exception.Message)"
    Write-Warning 'Spotilark can fetch it later: Settings > Tools > YouTube engine.'
    exit 0
}
finally {
    if (Test-Path -LiteralPath $temp) {
        Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
    }
}
