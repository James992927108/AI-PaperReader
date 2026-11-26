# 共用環境設定：只影響從這些腳本啟動的程式，不寫入系統環境變數。
# Ollama 的設定集中在 config\ollama.json（Eatastar 自動啟動 Ollama 時也讀同一份）。
$Root = Split-Path -Parent $PSScriptRoot

$OllamaConfig = Get-Content "$Root\config\ollama.json" -Raw -Encoding UTF8 | ConvertFrom-Json
function Resolve-ConfigPath([string]$relative) {
    [IO.Path]::GetFullPath((Join-Path "$Root\config" $relative))
}

$OllamaExe   = Resolve-ConfigPath $OllamaConfig.executable
$EatastarExe = "$Root\apps\eatastar\AI-Embedded-Paper-PDF-Reader.exe"   # 上一版在 apps\eatastar-prev
$Pdf2zhExe   = "$Root\apps\pdf2zh\Scripts\pdf2zh.exe"

$env:OLLAMA_HOST   = $OllamaConfig.host          # pdf2zh 也讀這個變數
$env:OLLAMA_MODELS = Resolve-ConfigPath $OllamaConfig.modelsDir
foreach ($p in $OllamaConfig.env.PSObject.Properties) { Set-Item "env:$($p.Name)" $p.Value }
$env:PATH = "$(Split-Path $OllamaExe);$Root\apps\pdf2zh\Scripts;$env:PATH"

function Test-Ollama {
    try { Invoke-RestMethod "$env:OLLAMA_HOST/api/version" -TimeoutSec 2 | Out-Null; $true } catch { $false }
}

function Start-OllamaIfNeeded {
    if (Test-Ollama) { return }
    $logDir = Resolve-ConfigPath $OllamaConfig.logDir
    $log = "$logDir\ollama-$(Get-Date -Format yyyyMMdd-HHmmss).log"
    Start-Process -FilePath $OllamaExe -ArgumentList 'serve' -WindowStyle Hidden `
        -RedirectStandardError $log -RedirectStandardOutput "$log.out"
    for ($i = 0; $i -lt 60; $i++) {
        if (Test-Ollama) { return }
        Start-Sleep -Milliseconds 500
    }
    throw "Ollama 30 秒內沒有啟動，請看 log：$log"
}
