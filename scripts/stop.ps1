# 停止從本資料夾啟動的 Ollama（釋放 VRAM）。Eatastar 請自行從視窗右上角關閉，讓它正常存檔。
. "$PSScriptRoot\env.ps1"
Get-Process ollama*, 'ollama app' -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -like "$Root\apps\ollama\*" } |
    Stop-Process -Force
"Ollama 已停止"
