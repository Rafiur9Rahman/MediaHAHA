@echo off
cd /d "%~dp0"
if exist "release\MediaHAHA-win32-x64\MediaHAHA.exe" (
  start "" "release\MediaHAHA-win32-x64\MediaHAHA.exe"
) else (
  call npm.cmd start
)
