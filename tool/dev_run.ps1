# Developer launcher for `flutter run` on Windows.
#
# Why: Flutter 3.38+ crashes on debug hot restart while media_kit/libmpv is
# playing ("Callback invoked after it has been deleted") because the old
# isolate's FFI wakeup trampoline is deleted while native mpv handles survive.
# Until a fixed media_kit is picked up, `R` here does a full process relaunch
# instead of Flutter's hot restart.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tool\dev_run.ps1 -Device windows [flutter run args...]
#
# Keys:
#   r        forward a lowercase hot reload to `flutter run`
#   R        kill the whole `flutter run` process tree and start it again
#   q/Ctrl+C kill the tree and exit
param(
  [string]$Device = 'windows'
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $repoRoot

$flutterBat = 'C:\flutter\bin\flutter.bat'
if (-not (Test-Path -LiteralPath $flutterBat)) {
  $cmd = Get-Command flutter.bat -ErrorAction SilentlyContinue
  if ($null -ne $cmd) { $flutterBat = $cmd.Source } else { $flutterBat = 'flutter.bat' }
}

function Quote-Arg([string]$value) {
  if ($null -eq $value -or $value.Length -eq 0) { return '""' }
  if ($value -match '[\s"]') {
    return '"' + ($value -replace '"', '\"') + '"'
  }
  return $value
}

# `flutter.cmd` forwards `run ...`; callers may also pass only extra args.
$extra = @()
$seenRun = $false
foreach ($arg in @($args)) {
  if (-not $seenRun -and $arg -ieq 'run') { $seenRun = $true; continue }
  if ($arg -ieq '--no-pub') { continue }
  $extra += [string]$arg
}

$flutterArgs = @('run', '-d', $Device, '--no-pub') + $extra

function Start-Flutter {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $comspec = $env:ComSpec
  if ([string]::IsNullOrEmpty($comspec)) { $comspec = 'cmd.exe' }
  $psi.FileName = $comspec
  $inner = '"' + $flutterBat + '" ' + (($flutterArgs | ForEach-Object { Quote-Arg $_ }) -join ' ')
  # /s strips the outer pair of quotes so the quoted .bat path survives.
  $psi.Arguments = '/d /s /c "' + $inner + '"'
  $psi.WorkingDirectory = $repoRoot
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $process = New-Object System.Diagnostics.Process
  $process.StartInfo = $psi
  [void]$process.Start()
  return $process
}

function Stop-Tree([System.Diagnostics.Process]$process) {
  if ($null -eq $process) { return }
  try {
    if (-not $process.HasExited) {
      & taskkill.exe /PID $process.Id /T /F *> $null
      if (-not $process.WaitForExit(8000)) {
        try { $process.Kill() } catch {}
      }
    }
  } catch {
    # Best effort; the finally block still disposes the process object.
  }
}

$child = $null
$oldTreatCtrlC = $null
$hasConsole = $true
try {
  try {
    $oldTreatCtrlC = [Console]::TreatControlCAsInput
    [Console]::TreatControlCAsInput = $true
  } catch {
    $hasConsole = $false
  }

  Write-Host "[dev_run] $flutterBat $($flutterArgs -join ' ')" -ForegroundColor DarkGray
  Write-Host '[dev_run] Keys: r = hot reload, R = full relaunch (kill + restart), q / Ctrl+C = quit' -ForegroundColor Cyan

  $child = Start-Flutter

  while ($true) {
    if ($child.HasExited) {
      $code = $child.ExitCode
      try { $child.Dispose() } catch {}
      $child = $null
      exit $code
    }

    if (-not $hasConsole) {
      $child.WaitForExit()
      $code = $child.ExitCode
      try { $child.Dispose() } catch {}
      $child = $null
      exit $code
    }

    $key = $null
    try {
      if ([Console]::KeyAvailable) {
        $key = [Console]::ReadKey($true)
      }
    } catch {
      $hasConsole = $false
      continue
    }

    if ($null -eq $key) {
      Start-Sleep -Milliseconds 50
      continue
    }

    $ch = $key.KeyChar
    $ctrl = (($key.Modifiers -band [ConsoleModifiers]::Control) -ne 0)
    if ($ctrl -and ($ch -eq [char]3 -or $key.Key -eq [ConsoleKey]::C)) {
      Write-Host ''
      Write-Host '[dev_run] Ctrl+C: stopping...' -ForegroundColor Yellow
      Stop-Tree $child
      try { $child.Dispose() } catch {}
      $child = $null
      exit 130
    }

    if ($ch -ceq 'R') {
      Write-Host ''
      Write-Host '[dev_run] R: full relaunch (stopping app tree)...' -ForegroundColor Yellow
      Stop-Tree $child
      try { $child.Dispose() } catch {}
      $child = $null
      Start-Sleep -Milliseconds 600
      Write-Host '[dev_run] Starting flutter run again...' -ForegroundColor Cyan
      $child = Start-Flutter
      continue
    }

    if ($ch -ceq 'r') {
      try {
        $child.StandardInput.Write('r')
        $child.StandardInput.Flush()
      } catch {
        Write-Host '[dev_run] Could not forward r to flutter run.' -ForegroundColor Yellow
      }
      continue
    }

    if ($ch -ceq 'q' -or $ch -ceq 'Q') {
      Write-Host ''
      Write-Host '[dev_run] q: stopping app tree...' -ForegroundColor Yellow
      Stop-Tree $child
      try { $child.Dispose() } catch {}
      $child = $null
      exit 0
    }
  }
} finally {
  if ($null -ne $child) {
    if (-not $child.HasExited) { Stop-Tree $child }
    try { $child.Dispose() } catch {}
  }
  if ($null -ne $oldTreatCtrlC) {
    try { [Console]::TreatControlCAsInput = $oldTreatCtrlC } catch {}
  }
}
