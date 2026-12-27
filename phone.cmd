@echo off
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tool\dev_run.ps1" -Device R9TNB003ALJ %*
