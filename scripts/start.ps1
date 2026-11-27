# 開啟 Eatastar。Ollama 由 Eatastar 自己啟動（讀 config\ollama.json），關閉 Eatastar 時一併停止。
. "$PSScriptRoot\env.ps1"
# 可攜版（pack-share.ps1 產生）：資料都寫在解壓縮後的 data\，不靠 junction。
if (Test-Path "$Root\config\portable.json") {
    $env:MARGIN_USER_DATA = "$Root\data\MarginChat"
    New-Item -ItemType Directory -Force $env:MARGIN_USER_DATA | Out-Null
}
Start-Process -FilePath $EatastarExe -WorkingDirectory (Split-Path $EatastarExe)
