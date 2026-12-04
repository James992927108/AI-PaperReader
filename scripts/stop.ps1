# 停止從本資料夾啟動的 llama-server（釋放 VRAM）。
# Eatastar 自己啟動的 llama-server 會在關閉 Eatastar 時自動停止；這個腳本用在翻譯後，或 llama-server 殘留時。
# Eatastar 請自行從視窗右上角關閉，讓它正常存檔。
. "$PSScriptRoot\env.ps1"
Get-Process llama-server -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -like "$(Split-Path $LlamaExe)\*" } |
    Stop-Process -Force
"llama-server 已停止"
