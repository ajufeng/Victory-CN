@echo off
rem start hidden: no black console flash
pushd "%~dp0"
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0instalar-darner-zh.ps1" %*
popd
