@echo off
echo Fenetre Windows : tapez le compte administrateur et son mot de passe.
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -NoExit -File \"%~dp0Sync-DockMac.ps1\" -Install'"
if errorlevel 1 pause
