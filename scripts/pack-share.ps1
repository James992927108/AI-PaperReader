# 打包給同事：解壓縮就能用，不用安裝。產生兩個 zip，解壓到同一個資料夾：
#   AI-PaperReader-program-vX.Y.Z.zip  Eatastar、Ollama、Python 與 pdf2zh、設定與啟動腳本（常更新）
#   AI-PaperReader-models-vX.Y.Z.zip   Ollama 模型（幾乎不變，更新程式時不用重下載）
#
# 不帶個人資料：data、logs、papers、downloads、src、apps\eatastar-prev 都不打包。
# 換路徑也能用：Python 用獨立的執行環境（不是 venv），所有設定用相對路徑；
# 資料寫在解壓縮後的 data\（config\portable.json 讓 start.ps1 這樣做），不靠 junction。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\pack-share.ps1 [-Out D:\share]
param([string]$Out = '')
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = "$Root\downloads\share" }
$version = (Get-Content "$Root\src\eatastar\outputs\client\package.json" -Raw | ConvertFrom-Json).version
$Stage = "$Out\stage"
$Program = "$Stage\program\AI-PaperReader"
$Models = "$Stage\models\AI-PaperReader"
$PythonHome = Get-ChildItem "$Root\toolchain\uv-python" -Directory | Where-Object { $_.Name -like 'cpython-3.12.*' -and -not $_.LinkType } | Select-Object -First 1

if (Get-Process | Where-Object { $_.Path -like "$Root\apps\*" }) { throw '請先關閉 Eatastar 與 Ollama（stop.cmd）再打包。' }
if (-not $PythonHome) { throw "找不到 Python 執行環境：$Root\toolchain\uv-python" }
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }

# Hard links: staging costs no disk space and no copy time; only new files are real copies.
function Copy-Linked([string]$from, [string]$to, [string[]]$skipDirs = @(), [string[]]$skipFiles = @()) {
    $base = (Resolve-Path $from).Path
    Get-ChildItem $base -Recurse -File -Force | ForEach-Object {
        $relative = $_.FullName.Substring($base.Length + 1)
        $parts = $relative -split '\\'
        if ($parts[0..($parts.Count - 2)] | Where-Object { $_ -in $skipDirs }) { return }
        if ($_.Name -in $skipFiles) { return }
        $target = Join-Path $to $relative
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        New-Item -ItemType HardLink -Path $target -Target $_.FullName | Out-Null
    }
}
function Write-Utf8([string]$path, [string]$text) {
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding($false)))
}

# 1. 程式包
"程式包…"
Copy-Linked "$Root\apps\eatastar" "$Program\apps\eatastar"
Copy-Linked "$Root\apps\ollama" "$Program\apps\ollama"
# __pycache__ and direct_url.json record the build machine's absolute paths.
Copy-Linked $PythonHome.FullName "$Program\apps\python" @('__pycache__')
Copy-Linked "$Root\apps\pdf2zh\Lib\site-packages" "$Program\apps\python\Lib\site-packages" @('__pycache__') @('direct_url.json')
Copy-Linked "$Root\data\babeldoc-cache" "$Program\data\pdf2zh-home\.cache\babeldoc"
New-Item -ItemType Directory -Force "$Program\scripts", "$Program\config" | Out-Null
foreach ($f in 'pdf2zh-worker.py', 'prompt-zh-TW.txt', 'env.ps1', 'start.ps1', 'stop.ps1') { New-Item -ItemType HardLink -Path "$Program\scripts\$f" -Target "$Root\scripts\$f" | Out-Null }
foreach ($f in 'start.cmd', 'stop.cmd') { New-Item -ItemType HardLink -Path "$Program\$f" -Target "$Root\$f" | Out-Null }
Copy-Item "$Root\config\ollama.json" "$Program\config\ollama.json"
$pdf2zh = Get-Content "$Root\config\pdf2zh.json" -Raw | ConvertFrom-Json
$pdf2zh.python = '../apps/python/python.exe'
$pdf2zh | Add-Member -NotePropertyName home -NotePropertyValue '../data/pdf2zh-home' -Force
Write-Utf8 "$Program\config\pdf2zh.json" ($pdf2zh | ConvertTo-Json)
Write-Utf8 "$Program\config\portable.json" '{ "dataDir": "../data" }'
New-Item -ItemType Directory -Force "$Program\logs", "$Program\data\MarginChat" | Out-Null
Write-Utf8 "$Program\使用說明.txt" @"
AI-PaperReader v$version（可攜版）

1. 把 program 和 models 兩個 zip 解壓縮到同一個資料夾（例如 D:\AI-PaperReader）。
2. 執行 start.cmd。第一次開啟模型要載入約 10–30 秒。
3. 開 PDF 就能閱讀、提問；英文 PDF 會在背景先翻譯後面幾頁，工具列「原文｜譯文」切換。

- 所有資料（對話、批註、開過的 PDF、譯文）都在 data\ 底下，不會寫到其他地方。
- 用完執行 stop.cmd 釋放顯示卡記憶體。
- 更新程式：用新的 program zip 覆蓋解壓縮即可，data\ 與模型不受影響。
- 需要 Windows 10/11 64 位元；有 NVIDIA 顯示卡會快很多，沒有也能用（較慢）。
"@

# 2. 模型包：9B 的 num_gpu 99 是為作者的 8 GB 顯示卡調的，VRAM 較小的電腦會載入失敗，
#    所以從參數拿掉，交給 Ollama 自動分配。
"模型包…"
$src = "$Root\models\ollama"
$dst = "$Models\models\ollama"
New-Item -ItemType Directory -Force "$dst\blobs" | Out-Null
$wanted = @{}
foreach ($dir in 'manifests', 'manifests-v2') {
    if (-not (Test-Path "$src\$dir")) { continue }
    Get-ChildItem "$src\$dir" -Recurse -File | ForEach-Object {
        $manifest = Get-Content $_.FullName -Raw | ConvertFrom-Json
        foreach ($layer in @($manifest.config) + @($manifest.layers)) {
            $name = $layer.digest -replace ':', '-'
            if ($layer.mediaType -eq 'application/vnd.ollama.image.params') {
                $params = Get-Content "$src\blobs\$name" -Raw | ConvertFrom-Json
                if ($params.PSObject.Properties.Name -contains 'num_gpu') {
                    $params.PSObject.Properties.Remove('num_gpu')
                    $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes(($params | ConvertTo-Json -Compress))
                    $hash = -join ([Security.Cryptography.SHA256]::Create().ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') })
                    $name = "sha256-$hash"
                    [IO.File]::WriteAllBytes("$dst\blobs\$name", $bytes)
                    $layer.digest = "sha256:$hash"; $layer.size = $bytes.Length
                    if ($layer.PSObject.Properties.Name -contains 'from') { $layer.from = $name }
                }
            }
            $wanted[$name] = $true
        }
        $target = Join-Path "$dst\$dir" $_.FullName.Substring("$src\$dir".Length + 1)
        Write-Utf8 $target ($manifest | ConvertTo-Json -Depth 10 -Compress)
    }
}
foreach ($name in $wanted.Keys) {
    if (-not (Test-Path "$dst\blobs\$name")) { New-Item -ItemType HardLink -Path "$dst\blobs\$name" -Target "$src\blobs\$name" | Out-Null }
}

# 3. 檢查：不能有個人資料或作者電腦的路徑
"檢查個人資料…"
$patterns = '[redacted]', '[redacted]', '[redacted]', 'AnthonyTeng', '[redacted]', 'Anthony-Personal', '\papers\'
$hits = node "$PSScriptRoot\scan-strings.mjs" $Stage @patterns
if ($LASTEXITCODE -ne 0) { $hits; throw '打包內容含個人資料或作者路徑，已停止。' }

# 4. 壓縮（模型本身已量化，不再壓縮）
$programZip = "$Out\AI-PaperReader-program-v$version.zip"
$modelsZip = "$Out\AI-PaperReader-models-v$version.zip"
Remove-Item $programZip, $modelsZip -ErrorAction SilentlyContinue
tar.exe -a -c -f $programZip -C "$Stage\program" AI-PaperReader
if ($LASTEXITCODE -ne 0) { throw '程式包壓縮失敗' }
tar.exe -c --format zip --options zip:compression=store -f $modelsZip -C "$Stage\models" AI-PaperReader
if ($LASTEXITCODE -ne 0) { throw '模型包壓縮失敗' }
Remove-Item $Stage -Recurse -Force
Get-Item $programZip, $modelsZip | ForEach-Object { '{0}  {1:N1} GB' -f $_.FullName, ($_.Length / 1GB) }
