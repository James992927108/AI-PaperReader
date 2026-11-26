@echo off
chcp 65001 >nul
rem 把一或多個 PDF 拖到這個檔案上即可翻譯；結果在 papers\translated
if "%~1"=="" (
  echo 請把 PDF 檔拖到這個檔案上。
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\translate.ps1" %*
pause
