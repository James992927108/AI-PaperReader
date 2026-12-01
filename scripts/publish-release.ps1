# 發布：準備這一版的所有元件與 manifest.json（downloads\release\vX.Y.Z\），加 -Upload 才上傳到 GitHub Release。
#
# 元件（每個以 sha256 辨識，見 setup.ps1）：
#   framework     設定、腳本、啟動檔（overlay；也是「網路安裝」要下載的那個 zip）
#   eatastar      我們的 build                      → 本 repo 的 Release
#   python        Python＋pdf2zh 執行環境            → 本 repo 的 Release（內容沒變就沿用舊版）
#   model-config  Ollama 模型的 manifest 與小設定檔   → 本 repo 的 Release（沒變就沿用）
#   ollama        官方 GitHub Release
#   model-*       模型權重，照 digest 從 registry.ollama.ai 下載
#   layout-model、font-tw  pdf2zh 的版面模型與字型（Hugging Face）
# 沒變的元件沿用上一版 manifest 的網址，不重複上傳。完成後 config\manifest.json 會更新（要 commit）。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\publish-release.ps1 [-Upload]
param([switch]$Upload)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\share-lib.ps1"
. "$PSScriptRoot\build-env.ps1" *> $null
$Root = Split-Path -Parent $PSScriptRoot
$version = (Get-Content "$Root\src\eatastar\outputs\client\package.json" -Raw | ConvertFrom-Json).version
$repo = (git -C $Root remote get-url origin) -replace '^.*github\.com[:/]', '' -replace '\.git$', ''
$base = "https://github.com/$repo/releases/download/v$version"
$Release = "$Root\downloads\release\v$version"
$Stage = "$Release\stage"
$Packages = "$Root\downloads\packages"
if (Test-Path $Release) { Remove-Item $Release -Recurse -Force }
New-Item -ItemType Directory -Force $Stage, $Packages | Out-Null
Add-Type -AssemblyName System.IO.Compression

$previous = @{}
if (Test-Path "$Root\config\manifest.json") { (Get-Content "$Root\config\manifest.json" -Raw | ConvertFrom-Json).components | ForEach-Object { $previous[$_.id] = $_ } }
$components = New-Object System.Collections.ArrayList
$uploads = New-Object System.Collections.ArrayList

function Get-Sha256([string]$path) { (Get-FileHash $path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Get-TextHash([string]$text) { (Get-Sha256Hex ([Text.Encoding]::UTF8.GetBytes($text))).Substring(0, 12) }
function Link-Into([string]$path) {
    $target = Join-Path $Release (Split-Path $path -Leaf)
    if (-not (Test-Path $target)) { New-Item -ItemType HardLink -Path $target -Target $path | Out-Null }
}
function Add-Component([hashtable]$c, [string]$path, [switch]$Ours) {
    Link-Into $path
    $entry = [ordered]@{ id = $c.id; version = $c.version; file = (Split-Path $path -Leaf); kind = $c.kind; target = $c.target }
    if ($c.strip) { $entry.strip = $c.strip }
    $entry.url = $c.url; $entry.size = (Get-Item $path).Length; $entry.sha256 = Get-Sha256 $path
    [void]$components.Add($entry)
    if ($Ours) { [void]$uploads.Add((Join-Path $Release $entry.file)) }
}
# A component whose content key is unchanged keeps the previous release's file and URL.
function Find-Previous([string]$id, [string]$key) {
    $old = $previous[$id]
    if (-not $old -or $old.version -ne $key) { return $null }
    $file = Get-ChildItem "$Root\downloads\release", $Packages -Recurse -Filter $old.file -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -eq $old.size } | Select-Object -First 1
    if ($file -and (Get-Sha256 $file.FullName) -eq $old.sha256) { return $file.FullName }
    $null
}
# The previous URL is kept only if colleagues can download it; a release that was never uploaded
# (the first public one, or one prepared but not published) gets its file uploaded with this one.
function Get-ReusedUrl([string]$id, [string]$name) {
    $url = $previous[$id].url
    if ((& curl.exe -s -o NUL -I -L -w '%{http_code}' $url) -eq '200') { return $url }
    "$base/$name"
}
function Get-UserGuide {
    @(
        'AI-PaperReader 使用說明'
        ''
        '開始：執行 start.cmd。第一次使用或搬過資料夾後，改執行 setup.cmd（會自動開啟）。'
        '結束：執行 stop.cmd，釋放顯示卡記憶體。'
        '更新：程式裡「說明 → 檢查更新」；拿到 USB 更新包時，照包裡的 說明.txt 做。'
        '資料：data 資料夾是你的對話、批註與譯文，不要刪；保留英文的術語在 config\terms.txt。'
        "說明與原始碼：https://github.com/$repo"
    ) -join "`r`n"
}
function New-ComponentZip([string]$folder, [string]$name) {
    $zip = "$Packages\$name"
    Remove-Item $zip -ErrorAction SilentlyContinue
    New-ZipFromFolder $folder $zip ([IO.Compression.CompressionLevel]::Optimal)
    $zip
}

# 1. framework
"framework…"
$fw = "$Stage\AI-PaperReader"
New-Item -ItemType Directory -Force "$fw\scripts", "$fw\config" | Out-Null
foreach ($f in 'pdf2zh-worker.py', 'prompt-zh-TW.txt', 'env.ps1', 'start.ps1', 'stop.ps1', 'setup.ps1') { Copy-Item "$Root\scripts\$f" "$fw\scripts\$f" }
foreach ($f in 'start.cmd', 'stop.cmd', 'setup.cmd', 'update.cmd') { Copy-Item "$Root\$f" "$fw\$f" }
Copy-Item "$Root\config\terms.default.txt" "$fw\config\terms.default.txt"
function Write-Utf8([string]$path, [string]$text) { [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding($false))) }
# The only document colleagues get in their folder; README.md is for development.
$guide = Get-UserGuide
Write-Utf8 "$fw\使用說明.txt" $guide
Write-Utf8 "$fw\config\ollama.json" (Get-PortableOllamaConfig (Get-Content "$Root\config\ollama.json" -Raw) | ConvertTo-Json -Depth 5)
$pdf2zh = Get-Content "$Root\config\pdf2zh.json" -Raw | ConvertFrom-Json
$pdf2zh.python = '../apps/python/python.exe'
$pdf2zh | Add-Member -NotePropertyName home -NotePropertyValue '../data/pdf2zh-home' -Force
Write-Utf8 "$fw\config\pdf2zh.json" ($pdf2zh | ConvertTo-Json)
Write-Utf8 "$fw\config\portable.json" '{ "dataDir": "../data" }'
Write-Utf8 "$fw\config\release.json" (([ordered]@{ version = $version; repo = $repo }) | ConvertTo-Json)
Write-Utf8 "$fw\使用說明.txt" @"
AI-PaperReader v$version

第一次安裝
- 拿到的是完整資料夾（USB）：整個複製到電腦上，執行 start.cmd。
- 拿到的是這個小資料夾（網路）：執行 setup.cmd，會下載約 11 GB 的程式與模型，完成後自動開啟。
  旁邊有 packages\ 資料夾（USB）時，會先用裡面的檔案，不連網。

更新
- 程式裡「說明 → 檢查更新」，或執行 update.cmd。只會下載有變動的部分。
- USB 更新：把拿到的 packages\ 資料夾放進這個資料夾，執行 update.cmd。
- 對話、批註、譯文（data\）與自己加的術語（config\terms.txt）更新時不會被動到。

其他
- 用完執行 stop.cmd 釋放顯示卡記憶體。本機 Ollama 用 11435 埠，不會和你自己裝的 Ollama 衝突。
- 需要 Windows 10/11 64 位元；有 NVIDIA 顯示卡會快很多。
"@
$fwZip = New-ComponentZip $fw "AI-PaperReader-v$version.zip"
Add-Component @{ id = 'framework'; version = $version; kind = 'overlay'; target = '.'; strip = 'AI-PaperReader'; url = "$base/AI-PaperReader-v$version.zip" } $fwZip -Ours

# 2. eatastar
"eatastar…"
$built = "$Root\src\eatastar\outputs\windows\AI-Embedded-Paper-PDF-Reader-$version-Windows-x64.zip"
if (-not (Test-Path $built)) { throw "找不到 $built，先執行 build-eatastar.ps1" }
$eatastar = "$Packages\eatastar-$version-win-x64.zip"
Copy-Item $built $eatastar -Force
Add-Component @{ id = 'eatastar'; version = $version; kind = 'zip'; target = 'apps/eatastar'; url = "$base/eatastar-$version-win-x64.zip" } $eatastar -Ours

# 3. python: keyed by the interpreter, the installed packages and the pdf2zh source revision
"python…"
$pythonHome = Get-VenvPythonHome "$Root\apps\pdf2zh"
$pyVersion = (& "$($pythonHome.FullName)\python.exe" -c "import platform;print(platform.python_version())").Trim()
$freeze = (uv pip freeze -q --python "$Root\apps\pdf2zh\Scripts\python.exe") -join "`n"
# The source tree, not the commit: rewording or re-authoring commits must not force colleagues
# to download the same Python environment again.
$pdf2zhRev = (git -C "$Root\src\pdfmathtranslate" rev-parse 'HEAD^{tree}').Trim()
$pyKey = "$pyVersion-" + (Get-TextHash "$freeze`n$pdf2zhRev")
$pyFile = Find-Previous 'python' $pyKey
$pyUrl = if ($pyFile) { Get-ReusedUrl 'python' (Split-Path $pyFile -Leaf) } else { "$base/python-$pyKey-win-x64.zip" }
if (-not $pyFile) {
    $py = "$Stage\python"
    robocopy $pythonHome.FullName $py /E /XD __pycache__ /NFL /NDL /NJH /NJS /NP | Out-Null
    robocopy "$Root\apps\pdf2zh\Lib\site-packages" "$py\Lib\site-packages" /E /XD __pycache__ /XF direct_url.json /NFL /NDL /NJH /NJS /NP | Out-Null
    $pyFile = New-ComponentZip $py "python-$pyKey-win-x64.zip"
}
Add-Component @{ id = 'python'; version = $pyKey; kind = 'zip'; target = 'apps/python'; strip = 'python'; url = $pyUrl } $pyFile -Ours:($pyUrl.StartsWith($base))

# 4. ollama (official release)
"ollama…"
$ollamaVersion = ((& "$Root\apps\ollama\ollama.exe" --version 2>&1) -join ' ') -replace '.*version is\s*', '' -replace '\s.*', ''
$asset = (gh api "repos/ollama/ollama/releases/tags/v$ollamaVersion" | ConvertFrom-Json).assets | Where-Object name -eq 'ollama-windows-amd64.zip'
if (-not $asset.digest) { throw "找不到 Ollama v$ollamaVersion 的 Windows 版" }
$digest = $asset.digest; $ollamaUrl = $asset.browser_download_url
$ollamaZip = "$Packages\ollama-windows-amd64-$ollamaVersion.zip"
if (-not (Test-Path $ollamaZip) -or "sha256:$(Get-Sha256 $ollamaZip)" -ne $digest) {
    & curl.exe -L --fail --retry 5 -C - -o "$ollamaZip.part" $ollamaUrl
    if ("sha256:$(Get-Sha256 "$ollamaZip.part")" -ne $digest) { throw 'Ollama 下載的 sha256 不符' }
    Move-Item "$ollamaZip.part" $ollamaZip -Force
}
Add-Component @{ id = 'ollama'; version = $ollamaVersion; kind = 'zip'; target = 'apps/ollama'; url = $ollamaUrl } $ollamaZip

# 5. models: big weights by digest from the registry; manifests and small settings as one overlay
"models…"
$models = "$Stage\model-config\models\ollama"
Copy-OllamaModels "$Root\models\ollama" $models
$big = Get-ChildItem "$models\blobs" -File | Where-Object Length -ge 1MB
$cfg = "$Stage\model-config-small\models\ollama"
robocopy "$Stage\model-config\models\ollama" $cfg /E /XF ($big | ForEach-Object Name) /NFL /NDL /NJH /NJS /NP | Out-Null
$cfgKey = Get-TextHash ((Get-ChildItem $cfg -Recurse -File | Sort-Object FullName | ForEach-Object { $_.FullName.Substring($cfg.Length) + ':' + (Get-Sha256 $_.FullName) }) -join "`n")
$cfgFile = Find-Previous 'model-config' $cfgKey
$cfgUrl = if ($cfgFile) { Get-ReusedUrl 'model-config' (Split-Path $cfgFile -Leaf) } else { "$base/model-config-$cfgKey.zip" }
if (-not $cfgFile) { $cfgFile = New-ComponentZip "$Stage\model-config-small" "model-config-$cfgKey.zip" }
Add-Component @{ id = 'model-config'; version = $cfgKey; kind = 'overlay'; target = '.'; strip = 'model-config-small'; url = $cfgUrl } $cfgFile -Ours:($cfgUrl.StartsWith($base))
# A blob can be fetched through any registry repository that holds it; try the models it belongs to.
$repos = Get-ChildItem "$Root\models\ollama\manifests-v2\ollama.com\library" -Directory | ForEach-Object Name
foreach ($blob in $big) {
    $d = $blob.Name.Substring(7)
    $url = $null
    foreach ($name in $repos) {
        $u = "https://registry.ollama.ai/v2/library/$name/blobs/sha256:$d"
        if ((& curl.exe -s -o NUL -I -L -w '%{http_code}' $u) -eq '200') { $url = $u; break }
    }
    if (-not $url) { throw "registry 找不到模型檔 $d" }
    Add-Component @{ id = "model-$($d.Substring(0, 12))"; version = $d.Substring(0, 12); kind = 'file'; target = "models/ollama/blobs/$($blob.Name)"; url = $url } "$Root\models\ollama\blobs\$($blob.Name)"
}

# 6. pdf2zh layout model and font
"layout model, font…"
$hf = 'https://huggingface.co'
Add-Component @{ id = 'layout-model'; version = 'docstructbench-1024'; kind = 'file'; target = 'data/pdf2zh-home/.cache/babeldoc/models/doclayout_yolo_docstructbench_imgsz1024.onnx'; url = "$hf/wybxc/DocLayout-YOLO-DocStructBench-onnx/resolve/main/doclayout_yolo_docstructbench_imgsz1024.onnx?download=true" } "$Root\data\babeldoc-cache\models\doclayout_yolo_docstructbench_imgsz1024.onnx"
Add-Component @{ id = 'font-tw'; version = 'SourceHanSerifTW'; kind = 'file'; target = 'data/pdf2zh-home/.cache/babeldoc/fonts/SourceHanSerifTW-Regular.ttf'; url = "$hf/datasets/awwaawwa/BabelDOC-Assets/resolve/main/fonts/SourceHanSerifTW-Regular.ttf?download=true" } "$Root\data\babeldoc-cache\fonts\SourceHanSerifTW-Regular.ttf"

# 7. manifest
$manifest = [ordered]@{ schemaVersion = 1; version = $version; repo = $repo; components = @($components) }
Write-Utf8 "$Release\manifest.json" ($manifest | ConvertTo-Json -Depth 5)
Copy-Item "$Release\manifest.json" "$Root\config\manifest.json" -Force
Remove-Item $Stage -Recurse -Force
$ourBytes = ($uploads | ForEach-Object { (Get-Item $_).Length } | Measure-Object -Sum).Sum
'v{0}：{1} 個元件；要上傳 {2} 個檔案（{3:N0} MB）＋ manifest.json → {4}' -f $version, $components.Count, $uploads.Count, ($ourBytes / 1MB), $Release

if ($Upload) {
    $notes = ((Get-Content "$Root\CHANGELOG.md" -Raw -Encoding UTF8) -split '(?m)^## ')[1] -replace '^[^\r\n]*\r?\n', ''
    $assets = @($uploads) + "$Release\manifest.json"
    # gh writes "release not found" to stderr, which Stop turns into an exception; the notes go in
    # a file because a changelog starting with "- " would be read as options.
    $exists = $false
    try { gh release view "v$version" -R $repo *> $null; $exists = $LASTEXITCODE -eq 0 } catch { $exists = $false }
    $notesFile = "$Release\release-notes.md"
    $install = "**第一次安裝**：只要下載 ``AI-PaperReader-v$version.zip``，解壓後執行 ``setup.cmd``，其他元件會自動下載（約 11 GB）。已安裝的人用程式裡「說明 → 檢查更新」。`n`n## 這一版`n"
    [IO.File]::WriteAllText($notesFile, $install + $notes, (New-Object Text.UTF8Encoding($false)))
    if ($exists) { gh release upload "v$version" @assets -R $repo --clobber }
    else { gh release create "v$version" @assets -R $repo --title "AI-PaperReader v$version" --notes-file $notesFile --verify-tag }
    Remove-Item $notesFile
    if ($LASTEXITCODE -ne 0) { throw '上傳 GitHub Release 失敗' }
    "已上傳：https://github.com/$repo/releases/tag/v$version"
}

# Old builds, packages and logs are not kept (scripts\cleanup.ps1).
& "$PSScriptRoot\cleanup.ps1"
