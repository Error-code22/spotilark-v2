@echo off
rem Double-click helper: stops the MSI Afterburner / RTSS overlay from drawing
rem over Spotilark. Re-launches itself with a UAC prompt, then runs the
rem PowerShell script that sits next to this file.
setlocal

net session >nul 2>&1
if errorlevel 1 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0rtss-exclude.ps1" %*
echo.
pause
