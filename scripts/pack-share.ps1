# 打包給同事：不用安裝。產生一個可直接執行的資料夾，整個複製到任何位置，執行 start.cmd：
#   AI-PaperReader-vX.Y.Z\             程式＋模型，真正的檔案（不是 hard link），在裡面執行不會動到本機開發用的檔案
# 加 -Zip 另外產生兩個 zip（寄送或放網路磁碟用；解壓到同一個資料夾）：
#   AI-PaperReader-program-vX.Y.Z.zip  Eatastar、Ollama、Python 與 pdf2zh、設定與啟動腳本（常更新）
#   AI-PaperReader-models-vX.Y.Z.zip   Ollama 模型（幾乎不變，更新程式時不用重下載）
#
# 不帶個人資料：data、logs、papers、downloads、src、apps\eatastar-prev 都不打包。
# 換路徑也能用：Python 用獨立的執行環境（不是 venv），所有設定用相對路徑；
# 資料寫在資料夾裡的 data\（config\portable.json 讓 start.ps1 這樣做），不靠 junction。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\pack-share.ps1 [-Out D:\share] [-Zip]
param([string]$Out = '', [switch]$Zip)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\share-lib.ps1"
$Root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = "$Root\downloads\share" }
$version = (Get-Content "$Root\src\eatastar\outputs\client\package.json" -Raw | ConvertFrom-Json).version
$Stage = "$Out\stage"
$Program = "$Stage\program\AI-PaperReader"
$Models = "$Stage\models\AI-PaperReader"
$PythonHome = Get-VenvPythonHome "$Root\apps\pdf2zh"

if (Get-Process | Where-Object { $_.Path -like "$Root\apps\*" }) { throw '請先關閉 Eatastar 與 Ollama（stop.cmd）再打包。' }
if (-not (Test-Path "$($PythonHome.FullName)\python.exe")) { throw "找不到 pdf2zh 用的 Python：$($PythonHome.FullName)" }
New-Item -ItemType Directory -Force $Out | Out-Null
if ((Get-Item $Out).PSDrive.Name -ne (Get-Item $Root).PSDrive.Name) { throw "-Out 要和專案在同一個磁碟（staging 用 hard link）：$Out" }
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
# The kept-terms list: without it, terms that look like plain words (POST code, Redfish) get translated.
New-Item -ItemType HardLink -Path "$Program\config\terms.txt" -Target "$Root\config\terms.txt" | Out-Null
Write-Utf8 "$Program\config\ollama.json" (Get-PortableOllamaConfig (Get-Content "$Root\config\ollama.json" -Raw) | ConvertTo-Json -Depth 5)
$pdf2zh = Get-Content "$Root\config\pdf2zh.json" -Raw | ConvertFrom-Json
$pdf2zh.python = '../apps/python/python.exe'
$pdf2zh | Add-Member -NotePropertyName home -NotePropertyValue '../data/pdf2zh-home' -Force
Write-Utf8 "$Program\config\pdf2zh.json" ($pdf2zh | ConvertTo-Json)
Write-Utf8 "$Program\config\portable.json" '{ "dataDir": "../data" }'
New-Item -ItemType Directory -Force "$Program\logs", "$Program\data\MarginChat" | Out-Null
Write-Utf8 "$Program\使用說明.txt" @"
AI-PaperReader v$version（可攜版）

1. 把整個資料夾複製到電腦上（例如 D:\AI-PaperReader）。拿到的是兩個 zip 時，解壓縮到同一個資料夾。
2. 執行資料夾裡的 start.cmd（不要只複製 start.cmd 出來）。第一次開啟模型要載入約 10–30 秒。
3. 開 PDF 就能閱讀、提問；英文 PDF 會在背景先翻譯後面幾頁，工具列「原文｜譯文」切換。

- 對話、批註、開過的 PDF 與譯文都在 data\ 底下（直接開 apps\eatastar 裡的 exe 也一樣）。
  另外只有 Ollama 的金鑰（%USERPROFILE%\.ollama，幾 KB）與暫存檔（%TEMP%）會寫在資料夾外。
- 用完執行 stop.cmd 釋放顯示卡記憶體。
- 本機 Ollama 用 11435 埠，不會和你自己裝的 Ollama（11434）衝突。
- 更新程式：先刪除 apps\ 資料夾，再把新版的 apps\、scripts\、config\ 與 start.cmd 複製過來（或解壓新的 program zip）；data\ 與模型不受影響。
- 需要 Windows 10/11 64 位元；有 NVIDIA 顯示卡會快很多，沒有也能用（較慢）。
"@

# 2. 模型包（Copy-OllamaModels 會拿掉 num_gpu，見 share-lib.ps1）
"模型包…"
Copy-OllamaModels "$Root\models\ollama" "$Models\models\ollama"

# 3. 檢查：不能有個人資料或作者電腦的路徑
"檢查個人資料…"
# The author's own names stay in an untracked file: listing them here would publish them.
$privateList = "$Root\config\private-scan.txt"
if (-not (Test-Path $privateList)) { throw "找不到 $privateList（一行一個要擋下的字樣，例如帳號、電腦名稱、公司名稱；這個檔不進 git）" }
$patterns = @(Get-Content $privateList -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') }) + '\papers\'
$hits = node "$PSScriptRoot\scan-strings.mjs" $Stage @patterns
if ($LASTEXITCODE -ne 0) { $hits; throw '打包內容含個人資料或作者路徑，已停止。' }

# 4. 可直接執行的資料夾。Real copies, not the staging hard links: running the copy writes
#    caches next to its files, and a hard link would carry those writes back into this project.
$Folder = "$Out\AI-PaperReader-v$version"
"複製資料夾…"
if (Test-Path $Folder) { Remove-Item $Folder -Recurse -Force }
foreach ($part in "$Stage\program\AI-PaperReader", "$Stage\models\AI-PaperReader") {
    robocopy $part $Folder /E /NFL /NDL /NJH /NJS /NP /R:2 /W:1 | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "複製到 $Folder 失敗（robocopy $LASTEXITCODE）" }
}
$size = (Get-ChildItem $Folder -Recurse -File -Force | Measure-Object Length -Sum).Sum
'{0}  {1:N1} GB' -f $Folder, ($size / 1GB)

# 5. 壓縮（-Zip；模型本身已量化，不再壓縮）
if ($Zip) {
    $programZip = "$Out\AI-PaperReader-program-v$version.zip"
    $modelsZip = "$Out\AI-PaperReader-models-v$version.zip"
    Remove-Item $programZip, $modelsZip -ErrorAction SilentlyContinue
    # Windows tar.exe crashes on this tree (non-ANSI file names), so zip with .NET.
    Add-Type -AssemblyName System.IO.Compression
    New-ZipFromFolder "$Stage\program\AI-PaperReader" $programZip ([IO.Compression.CompressionLevel]::Optimal)
    New-ZipFromFolder "$Stage\models\AI-PaperReader" $modelsZip ([IO.Compression.CompressionLevel]::NoCompression)
    Get-Item $programZip, $modelsZip | ForEach-Object { '{0}  {1:N1} GB' -f $_.FullName, ($_.Length / 1GB) }
}
Remove-Item $Stage -Recurse -Force
