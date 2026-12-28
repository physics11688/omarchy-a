@echo off
powershell.exe -NoProfile -STA -File "%~dp0Orchard-Desktop.ps1"
if errorlevel 1 pause
