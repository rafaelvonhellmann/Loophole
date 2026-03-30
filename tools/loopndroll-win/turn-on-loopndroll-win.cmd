@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0loopndroll-win.ps1" -Enable -Status
pause
