@echo off
powershell.exe -NoProfile -File "%~dp0lancer-surveillance.ps1" %*
set "statut=%errorlevel%"
if not "%statut%"=="0" pause
exit /b %statut%
