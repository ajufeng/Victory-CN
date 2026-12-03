@echo off
chcp 65001 >nul
start "" /d "%~dp0" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0instalar-darner-zh.ps1" %*
