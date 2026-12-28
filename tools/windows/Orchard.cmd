@echo off
rem Windows runs no script file by default. This allows it for this window only.
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Orchard-Desktop.ps1"
if errorlevel 1 pause
