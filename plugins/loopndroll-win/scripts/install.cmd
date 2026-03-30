@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\..\..\tools\loopndroll-win\loopndroll-win.ps1" -Install -Status
pause
