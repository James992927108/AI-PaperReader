@echo off
chcp 65001 >nul
rem 第一次安裝：依 config\manifest.json 從 USB 的 packages\ 或網路取得元件
rem One line on purpose: cmd reads a batch file while running it, and the update may replace this file.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup.ps1" -Start -PauseOnError %* & exit /b
