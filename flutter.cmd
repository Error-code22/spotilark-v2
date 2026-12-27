@echo off
setlocal EnableDelayedExpansion
if /I not "%~1"=="run" goto passthrough
set "HAS_DEVICE=0"
for %%A in (%*) do (
  if /I "%%~A"=="-d" set "HAS_DEVICE=1"
  if /I "%%~A"=="--device-id" set "HAS_DEVICE=1"
)
if "!HAS_DEVICE!"=="1" goto passthrough
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tool\dev_run.ps1" -Device R9TNB003ALJ %*
exit /b %ERRORLEVEL%
:passthrough
C:\flutter\bin\flutter.bat %*
exit /b %ERRORLEVEL%
