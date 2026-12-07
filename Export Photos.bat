@echo off
rem Saves your Timelapse camera photos as PNG files to Pictures\Timelapse Photos.
rem (The launcher also does this automatically every time the game closes.)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0TimelapsePlus.ps1" -ExportPhotos
powershell.exe -NoProfile -Command "$p = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Timelapse Photos'; if (Test-Path $p) { Invoke-Item $p }"
pause
