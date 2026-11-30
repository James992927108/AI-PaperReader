@echo off
chcp 65001 >nul
rem 第一次安裝：依 config\manifest.json 從 USB 的 packages\ 或網路取得元件
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup.ps1" -Start %*
if errorlevel 1 pause
