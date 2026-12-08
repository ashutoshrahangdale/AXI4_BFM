@echo off
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\run_questa.ps1" %*
exit /b %ERRORLEVEL%
