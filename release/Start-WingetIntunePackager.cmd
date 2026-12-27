@echo off
rem Starts the tool in Windows PowerShell. Scripts from a downloaded ZIP file are often blocked, so this allows only this script
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0WingetIntunePackager.ps1"
