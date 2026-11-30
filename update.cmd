@echo off
chcp 65001 >nul
rem 更新：等 AI-PaperReader 關閉後，只換有變動的元件（USB 的 packages\ 優先）
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup.ps1" -WaitForApp -Start %*
if errorlevel 1 pause
