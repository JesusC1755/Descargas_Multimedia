@echo off
setlocal
echo ====================================================
echo   Sonavi - Launcher de Empaquetado
echo ====================================================
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-windows-bundle.ps1" %*
pause
