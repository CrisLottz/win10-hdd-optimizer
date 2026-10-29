@echo off
rem Double-click to run. To only simulate: run.bat -DryRun
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0optimize-windows.ps1" %*
pause
