# 啟動 Ollama（背景）再開 Eatastar。
. "$PSScriptRoot\env.ps1"
Start-OllamaIfNeeded
Start-Process -FilePath $EatastarExe -WorkingDirectory (Split-Path $EatastarExe)
