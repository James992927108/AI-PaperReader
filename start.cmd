@echo off
chcp 65001 >nul
if not exist "%~dp0scripts\start.ps1" (
  echo 找不到 scripts\start.ps1。
  echo 請複製或解壓縮整個 AI-PaperReader 資料夾，再執行資料夾裡的 start.cmd，不要只複製 start.cmd。
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start.ps1"
