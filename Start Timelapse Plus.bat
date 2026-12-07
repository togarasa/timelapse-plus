@echo off
rem Starts Timelapse Plus. Extra options can be added after the script name, for example:
rem   -Size Sharp      exact 640x480 window (use with Magpie / Lossless Scaling)
rem   -Size Fullscreen classic full-screen 640x480
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0TimelapsePlus.ps1" %*
if errorlevel 1 pause
