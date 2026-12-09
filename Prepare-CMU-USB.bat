@echo off
rem Developer launcher (runs the source script). End users run dist\Lori Mods\Lori Mods.exe
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Prepare-CMU-USB.ps1"
if errorlevel 1 pause
