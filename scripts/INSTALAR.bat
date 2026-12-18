@echo off
rem Instala o GerentAll no Windows 10/11 (64 bits). Dê dois cliques.
rem O instalar.ps1 pede permissão de administrador sozinho.
chcp 65001 >nul
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0instalar.ps1" %*
if errorlevel 1 pause
