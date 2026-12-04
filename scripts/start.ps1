# 開啟 Eatastar。llama-server 由 Eatastar 自己啟動（讀 config\llama.json），關閉 Eatastar 時一併停止。
. "$PSScriptRoot\env.ps1"
Start-Process -FilePath $EatastarExe -WorkingDirectory (Split-Path $EatastarExe)
