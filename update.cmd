@echo off
chcp 65001 >nul
rem 更新：等 AI-PaperReader 關閉後，只換有變動的元件（USB 的 packages\ 優先）
rem One line on purpose: cmd reads a batch file while running it, and the update may replace this file.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup.ps1" -WaitForApp -Start -PauseOnError %* & exit /b
