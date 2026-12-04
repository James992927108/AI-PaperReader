# 共用環境設定：只影響從這些腳本啟動的程式，不寫入系統環境變數。
# 本機模型的設定集中在 config\llama.json 與 config\llama-models.ini（Eatastar 自動啟動 llama-server 時也讀同一份）。
$Root = Split-Path -Parent $PSScriptRoot

$LlamaConfig = Get-Content "$Root\config\llama.json" -Raw -Encoding UTF8 | ConvertFrom-Json
function Resolve-ConfigPath([string]$relative) {
    [IO.Path]::GetFullPath((Join-Path "$Root\config" $relative))
}

$LlamaExe    = Resolve-ConfigPath $LlamaConfig.executable
$LlamaPreset = Resolve-ConfigPath $LlamaConfig.modelsPreset
$EatastarExe = "$Root\apps\eatastar\AI-Embedded-Paper-PDF-Reader.exe"   # 上一版在 apps\eatastar-prev
$Pdf2zhExe   = "$Root\apps\pdf2zh\Scripts\pdf2zh.exe"

# pdf2zh 的 openailiked service 讀這兩個變數
$env:OPENAILIKED_BASE_URL = "$($LlamaConfig.host)/v1"
$env:OPENAILIKED_API_KEY  = 'local'
$env:PATH = "$Root\apps\pdf2zh\Scripts;$env:PATH"

function Test-Llama {
    try { Invoke-RestMethod "$($LlamaConfig.host)/health" -TimeoutSec 2 | Out-Null; $true } catch { $false }
}

function Start-LlamaIfNeeded {
    if (Test-Llama) { return }
    $logDir = Resolve-ConfigPath $LlamaConfig.logDir
    $log = "$logDir\llama-$(Get-Date -Format yyyyMMdd-HHmmss).log"
    $uri = [Uri]$LlamaConfig.host
    # 同時只載入一個模型；preset 裡的模型路徑相對於 config\，所以工作目錄設在那裡。
    Start-Process -FilePath $LlamaExe -WorkingDirectory (Split-Path $LlamaPreset) -WindowStyle Hidden `
        -ArgumentList '--models-preset', "`"$LlamaPreset`"", '--models-max', '1', '--host', $uri.Host, '--port', $uri.Port `
        -RedirectStandardError $log -RedirectStandardOutput "$log.out"
    for ($i = 0; $i -lt 60; $i++) {
        if (Test-Llama) { return }
        Start-Sleep -Milliseconds 500
    }
    throw "llama-server 30 秒內沒有啟動，請看 log：$log"
}
