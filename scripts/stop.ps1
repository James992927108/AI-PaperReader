# 停止從本資料夾啟動的 Ollama（釋放 VRAM）。
# Eatastar 自己啟動的 Ollama 會在關閉 Eatastar 時自動停止；這個腳本用在翻譯後，或 Ollama 殘留時。
# Eatastar 請自行從視窗右上角關閉，讓它正常存檔。
. "$PSScriptRoot\env.ps1"
Get-Process ollama* -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -like "$(Split-Path $OllamaExe)\*" } |
    Stop-Process -Force
"Ollama 已停止"
