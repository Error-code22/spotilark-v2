#requires -version 5.1
<#
.SYNOPSIS
    Builds the Windows release and, when Inno Setup is installed, the setup.

.DESCRIPTION
    One command for the whole release path:
      1. flutter analyze
      2. flutter test            (-SkipTests to skip)
      3. flutter build windows --release
      4. iscc installer\spotilark.iss   (-SkipInstaller to skip)

    Prints the size and SHA-256 of the exe and the setup. The hash is what you
    publish next to the download, so users can check what they got.

    The setup stays unsigned: SmartScreen will warn until the project has a
    code-signing certificate. That is expected, not a bug in this script.

.PARAMETER SkipTests
    Skip the test suite. Only for a second build of the same commit.

.PARAMETER SkipInstaller
    Build the exe but not the setup (Inno Setup missing, or testing the app).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tool\build-release.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tool\build-release.ps1 -SkipTests
#>
[CmdletBinding()]
param(
    [switch]$SkipTests,
    [switch]$SkipInstaller
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
Push-Location $repo

function Show-Artifact([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $item = Get-Item -LiteralPath $Path
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
    $size = '{0:N1} MB' -f ($item.Length / 1MB)
    Write-Host ''
    Write-Host "  $($item.Name)"
    Write-Host "    size   $size"
    Write-Host "    sha256 $hash"
}

try {
    Write-Host '== flutter analyze =='
    flutter analyze
    if ($LASTEXITCODE -ne 0) { throw 'flutter analyze failed.' }

    if (-not $SkipTests) {
        Write-Host '== flutter test =='
        flutter test
        if ($LASTEXITCODE -ne 0) { throw 'flutter test failed.' }
    }

    Write-Host '== flutter build windows --release =='
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'flutter build failed.' }

    $exe = Join-Path $repo 'build\windows\x64\runner\Release\spotilark.exe'
    if (-not (Test-Path -LiteralPath $exe)) {
        throw "The release build produced no spotilark.exe at $exe."
    }

    if ($SkipInstaller) {
        Write-Host 'Installer skipped (-SkipInstaller).'
        Show-Artifact $exe
        return
    }

    # iscc on PATH first, then the default Inno Setup 6 install location.
    $iscc = $null
    $command = Get-Command iscc -ErrorAction SilentlyContinue
    if ($command) {
        $iscc = $command.Source
    } else {
        $candidate = 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe'
        if (Test-Path -LiteralPath $candidate) { $iscc = $candidate }
    }

    if (-not $iscc) {
        Write-Warning 'Inno Setup 6 (iscc) was not found; the exe is built but there is no setup.'
        Write-Warning 'Install it from https://jrsoftware.org/isdl.php and run this script again.'
        Show-Artifact $exe
        return
    }

    Write-Host "== iscc ($iscc) =="
    & $iscc 'installer\spotilark.iss'
    if ($LASTEXITCODE -ne 0) { throw 'iscc failed.' }

    $setup = Get-ChildItem -Path 'build\installer' -Filter 'Spotilark-*-setup.exe' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime |
        Select-Object -Last 1
    if (-not $setup) { throw 'iscc reported success but no setup exe was found.' }

    Show-Artifact $exe
    Show-Artifact $setup.FullName
}
finally {
    Pop-Location
}
