# 共用環境設定：只影響從這些腳本啟動的程式，不寫入系統環境變數。
$Root = Split-Path -Parent $PSScriptRoot

$env:OLLAMA_MODELS         = "$Root\models\ollama"
$env:OLLAMA_CONTEXT_LENGTH = "16384"                    # Eatastar 每份文件最多送 24,000 字元摘錄
$env:OLLAMA_HOST           = "http://127.0.0.1:11434"   # 只聽本機，不開放給區網
$env:OLLAMA_NO_CLOUD       = "1"                        # 停用 Ollama 雲端模型，確保推論只在本機
$env:OLLAMA_FLASH_ATTENTION = "1"                       # 配合下一行，KV cache 省一半 VRAM
$env:OLLAMA_KV_CACHE_TYPE  = "q8_0"
$env:PATH                  = "$Root\apps\ollama;$Root\apps\pdf2zh\Scripts;$env:PATH"

$OllamaExe   = "$Root\apps\ollama\ollama.exe"
$EatastarExe = "$Root\apps\eatastar-0.1.45\AI-Embedded-Paper-PDF-Reader.exe"
$Pdf2zhExe   = "$Root\apps\pdf2zh\Scripts\pdf2zh.exe"

function Test-Ollama {
    try { Invoke-RestMethod "$env:OLLAMA_HOST/api/version" -TimeoutSec 2 | Out-Null; $true } catch { $false }
}

function Start-OllamaIfNeeded {
    if (Test-Ollama) { return }
    $log = "$Root\logs\ollama-$(Get-Date -Format yyyyMMdd-HHmmss).log"
    Start-Process -FilePath $OllamaExe -ArgumentList 'serve' -WindowStyle Hidden `
        -RedirectStandardError $log -RedirectStandardOutput "$log.out"
    for ($i = 0; $i -lt 60; $i++) {
        if (Test-Ollama) { return }
        Start-Sleep -Milliseconds 500
    }
    throw "Ollama 30 秒內沒有啟動，請看 log：$log"
}
