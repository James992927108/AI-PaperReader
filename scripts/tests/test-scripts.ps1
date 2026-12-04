# 腳本的測試：powershell -ExecutionPolicy Bypass -File scripts\tests\test-scripts.ps1
# 用暫存資料夾與暫存 git repo，不碰專案資料。任何一項失敗就以 exit 1 結束。
param([string]$Lib = "$PSScriptRoot\..\share-lib.ps1")
$ErrorActionPreference = 'Stop'
. $Lib

$failed = 0
function Test-Case([string]$name, [scriptblock]$body) {
    try { & $body; "ok   $name" } catch { "FAIL $name — $($_.Exception.Message)"; $script:failed++ }
}
function Assert-Equal($expected, $actual, [string]$what) {
    if ("$expected" -ne "$actual") { throw "$what：預期 '$expected'，實際 '$actual'" }
}
function New-TempDir {
    $base = if ($env:CLAUDE_CODE_TMPDIR) { Join-Path $env:CLAUDE_CODE_TMPDIR 'llama-distribution-tests' } else { Join-Path (Split-Path -Parent $PSScriptRoot) '..\downloads\script-tests' }
    New-Item -ItemType Directory -Force $base | Out-Null
    $d = Join-Path $base ("share-test-" + [guid]::NewGuid()); New-Item -ItemType Directory $d | Out-Null; $d
}
function Write-Json([string]$path, $value) { New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null; [IO.File]::WriteAllText($path, ($value | ConvertTo-Json -Depth 10 -Compress)) }
function Get-Sha([string]$text) { -join ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($text)) | ForEach-Object { $_.ToString('x2') }) }

Test-Case 'num_gpu is removed from model params, including models behind a manifest list' {
    $src = New-TempDir; $dst = New-TempDir
    try {
        New-Item -ItemType Directory "$src\blobs" | Out-Null
        $params = '{"num_gpu":99,"temperature":0.7}'; $p = Get-Sha $params
        [IO.File]::WriteAllText("$src\blobs\sha256-$p", $params)
        [IO.File]::WriteAllText("$src\blobs\sha256-aaaa", 'WEIGHTS')
        $child = @{ schemaVersion = 2; layers = @(@{ mediaType = 'application/vnd.ollama.image.model'; digest = 'sha256:aaaa'; size = 7 }, @{ mediaType = 'application/vnd.ollama.image.params'; digest = "sha256:$p"; size = $params.Length }) }
        $childText = $child | ConvertTo-Json -Depth 10 -Compress; $c = Get-Sha $childText
        [IO.File]::WriteAllText("$src\blobs\sha256-$c", $childText)
        Write-Json "$src\manifests-v2\lib\m\latest" @{ schemaVersion = 2; manifests = @(@{ digest = "sha256:$c" }, @{ digest = 'sha256:not-downloaded' }) }
        Write-Json "$src\manifests\lib\m\latest" $child

        Copy-OllamaModels $src $dst

        foreach ($dir in 'manifests', 'manifests-v2') {
            $m = Get-Content "$dst\$dir\lib\m\latest" -Raw | ConvertFrom-Json
            if ($m.manifests) { $m = Get-Content ("$dst\blobs\" + ($m.manifests[0].digest -replace ':', '-')) -Raw | ConvertFrom-Json }
            $layer = $m.layers | Where-Object mediaType -eq 'application/vnd.ollama.image.params'
            $blob = Get-Content ("$dst\blobs\" + ($layer.digest -replace ':', '-')) -Raw | ConvertFrom-Json
            if ($blob.PSObject.Properties.Name -contains 'num_gpu') { throw "$dir 仍有 num_gpu" }
            Assert-Equal 0.7 $blob.temperature "$dir 其他參數保留"
            Assert-Equal (Get-Item ("$dst\blobs\" + ($layer.digest -replace ':', '-'))).Length $layer.size "$dir params 大小"
        }
        Assert-Equal 'WEIGHTS' ([IO.File]::ReadAllText("$dst\blobs\sha256-aaaa")) '模型權重有帶上'
    } finally { Remove-Item $src, $dst -Recurse -Force }
}

Test-Case 'the packaged Python is the real folder behind the venv home' {
    $dir = New-TempDir
    try {
        # Two installed versions; the venv was built on the newer one.
        New-Item -ItemType Directory "$dir\cpython-3.12.11", "$dir\cpython-3.12.16", "$dir\venv" | Out-Null
        cmd /c mklink /J "$dir\cpython-3.12" "$dir\cpython-3.12.16" | Out-Null
        [IO.File]::WriteAllText("$dir\venv\pyvenv.cfg", "home = $dir\cpython-3.12`r`nversion_info = 3.12`r`n")
        Assert-Equal "$dir\cpython-3.12.16" (Get-VenvPythonHome "$dir\venv").FullName 'Python 位置'
    } finally { cmd /c rmdir "$dir\cpython-3.12" | Out-Null; Remove-Item $dir -Recurse -Force }
}

Test-Case 'the portable Ollama config uses its own port and keeps the rest' {
    $cfg = Get-PortableOllamaConfig '{"executable":"../apps/ollama/ollama.exe","host":"http://127.0.0.1:11434","env":{"OLLAMA_NO_CLOUD":"1"}}'
    Assert-Equal 'http://127.0.0.1:11435' $cfg.host 'host'
    Assert-Equal '../apps/ollama/ollama.exe' $cfg.executable 'executable'
    Assert-Equal '1' $cfg.env.OLLAMA_NO_CLOUD 'env'
}

Test-Case 'a release commits the version and tags it in the app repo' {
    $repo = New-TempDir
    try {
        git -C $repo init -q -b main; git -C $repo config user.email t@example.invalid; git -C $repo config user.name t
        New-Item -ItemType Directory "$repo\outputs\client" | Out-Null
        # LF content under eol=crlf makes git warn on stderr, which must not fail the release.
        [IO.File]::WriteAllText("$repo\.gitattributes", "* text eol=crlf`n")
        [IO.File]::WriteAllText("$repo\outputs\client\package.json", '{"version":"1.0.0"}'); git -C $repo add -A; git -C $repo commit -q -m init
        [IO.File]::WriteAllText("$repo\outputs\client\package.json", '{"version":"1.1.0"}')
        New-ReleaseTag $repo '1.1.0'
        Assert-Equal 'Release v1.1.0' (git -C $repo log -1 --format=%s) 'commit'
        Assert-Equal 'v1.1.0' (git -C $repo tag --points-at HEAD) 'tag'
        $threw = $false; try { New-ReleaseTag $repo '1.1.0' } catch { $threw = $true }
        if (-not $threw) { throw '重複的版本應該失敗' }
    } finally { Remove-Item $repo -Recurse -Force }
}

Test-Case 'zip entries use forward slashes and keep non-ASCII names' {
    $dir = New-TempDir
    try {
        New-Item -ItemType Directory "$dir\AI-PaperReader\data\MarginChat" | Out-Null
        [IO.File]::WriteAllText("$dir\AI-PaperReader\使用說明.txt", 'x')
        New-ZipFromFolder "$dir\AI-PaperReader" "$dir\out.zip" ([IO.Compression.CompressionLevel]::Optimal)
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead("$dir\out.zip")
        try { $names = @($zip.Entries | ForEach-Object FullName) } finally { $zip.Dispose() }
        if ($names | Where-Object { $_.Contains('\') }) { throw "有反斜線：$($names -join ', ')" }
        if ('AI-PaperReader/使用說明.txt' -notin $names) { throw "缺少檔案：$($names -join ', ')" }
        if ('AI-PaperReader/data/MarginChat/' -notin $names) { throw "缺少空資料夾：$($names -join ', ')" }
    } finally { Remove-Item $dir -Recurse -Force }
}

Test-Case 'packing the same content again gives the same zip' {
    $dir = New-TempDir
    try {
        New-Item -ItemType Directory "$dir\AI-PaperReader\config" | Out-Null
        foreach ($f in 'b.txt', 'a.txt', 'config\c.json') { [IO.File]::WriteAllText("$dir\AI-PaperReader\$f", $f) }
        New-ZipFromFolder "$dir\AI-PaperReader" "$dir\one.zip" ([IO.Compression.CompressionLevel]::Optimal)
        (Get-Item "$dir\AI-PaperReader\a.txt").LastWriteTime = (Get-Date).AddDays(-3)
        New-ZipFromFolder "$dir\AI-PaperReader" "$dir\two.zip" ([IO.Compression.CompressionLevel]::Optimal)
        Assert-Equal (Get-FileHash "$dir\one.zip").Hash (Get-FileHash "$dir\two.zip").Hash 'zip hash'
    } finally { Remove-Item $dir -Recurse -Force }
}

Test-Case 'cleanup keeps the current release, the newest builds and what the manifest uses' {
    $r = New-TempDir
    try {
        Write-Json "$r\src\eatastar\outputs\client\package.json" @{ version = '1.9.2' }
        Write-Json "$r\config\manifest.json" @{ components = @(@{ id = 'eatastar'; file = 'eatastar-1.9.2-win-x64.zip' }, @{ id = 'ollama'; version = '0.40.18'; file = 'ollama-windows-amd64.zip' }) }
        New-Item -ItemType Directory -Force "$r\src\eatastar\outputs\windows", "$r\src\eatastar\work\e2e", "$r\src\eatastar\work\store-tests", "$r\downloads\packages", "$r\data\MarginChat", "$r\logs\vm" | Out-Null
        foreach ($v in '1.8.0', '1.9.1', '1.9.2', '1.10.0') {
            New-Item -ItemType Directory -Force "$r\src\eatastar\work\desktop-package-$v", "$r\downloads\release\v$v" | Out-Null
            Set-Content "$r\src\eatastar\outputs\windows\AI-Embedded-Paper-PDF-Reader-$v-Windows-x64.zip" x
        }
        foreach ($d in 'AI-PaperReader-v1.9.2', 'AI-PaperReader-v1.9.1', 'AI-PaperReader-update-v1.9.1-to-v1.9.2', 'AI-PaperReader-update-v1.9.0-to-v1.9.1') { New-Item -ItemType Directory -Force "$r\downloads\share\$d" | Out-Null }
        foreach ($f in 'eatastar-1.9.2-win-x64.zip', 'eatastar-1.9.1-win-x64.zip', 'ollama-windows-amd64-0.40.18.zip', 'x.part') { Set-Content "$r\downloads\packages\$f" x }
        Set-Content "$r\downloads\share\old.zip" x; Set-Content "$r\data\MarginChat\keep.txt" x
        Set-Content "$r\logs\old.log" x; (Get-Item "$r\logs\old.log").LastWriteTime = (Get-Date).AddDays(-30); Set-Content "$r\logs\new.log" x
        1..5 | ForEach-Object { New-Item -ItemType Directory "$r\logs\vm\run-$_" | Out-Null; (Get-Item "$r\logs\vm\run-$_").LastWriteTime = (Get-Date).AddMinutes($_) }
        1..12 | ForEach-Object { $n = 'ollama-{0:D2}.log' -f $_; Set-Content "$r\logs\$n" x; Set-Content "$r\logs\$n.out" x; (Get-Item "$r\logs\$n").LastWriteTime = (Get-Date).AddMinutes($_) }
        $null = & "$PSScriptRoot\..\cleanup.ps1" -Root $r
        Assert-Equal 'desktop-package-1.10.0,desktop-package-1.9.2,e2e' ((Get-ChildItem "$r\src\eatastar\work" | Sort-Object Name).Name -join ',') 'work'
        Assert-Equal 'AI-Embedded-Paper-PDF-Reader-1.10.0-Windows-x64.zip,AI-Embedded-Paper-PDF-Reader-1.9.2-Windows-x64.zip' ((Get-ChildItem "$r\src\eatastar\outputs\windows" | Sort-Object Name).Name -join ',') 'builds'
        Assert-Equal 'v1.10.0,v1.9.2' ((Get-ChildItem "$r\downloads\release" | Sort-Object Name).Name -join ',') 'releases'
        Assert-Equal 'AI-PaperReader-update-v1.9.1-to-v1.9.2,AI-PaperReader-v1.9.2' ((Get-ChildItem "$r\downloads\share" | Sort-Object Name).Name -join ',') 'share'
        Assert-Equal 'eatastar-1.9.2-win-x64.zip,ollama-windows-amd64-0.40.18.zip' ((Get-ChildItem "$r\downloads\packages" | Sort-Object Name).Name -join ',') 'packages'
        Assert-Equal 'new.log,vm' ((Get-ChildItem "$r\logs" -Exclude 'ollama-*' | Sort-Object Name).Name -join ',') 'logs'
        Assert-Equal 'ollama-03.log,ollama-03.log.out,ollama-12.log,ollama-12.log.out' (((Get-ChildItem "$r\logs" -Filter 'ollama-*' | Sort-Object Name).Name | Select-Object -Index 0, 1, 18, 19) -join ',') 'ollama logs: newest 10 with their .out'
        Assert-Equal 20 (Get-ChildItem "$r\logs" -Filter 'ollama-*').Count 'ollama log count'
        Assert-Equal 'run-3,run-4,run-5' ((Get-ChildItem "$r\logs\vm" | Sort-Object Name).Name -join ',') 'vm logs'
        if (-not (Test-Path "$r\data\MarginChat\keep.txt")) { throw 'data 被刪了' }
    } finally { Remove-Item $r -Recurse -Force }
}
Test-Case 'portable llama config defaults to qwen3.5 on a separate port' {
    $cfg = Get-PortableLlamaConfig '{"executable":"../apps/llama.cpp/llama-server.exe","modelsPreset":"llama-models.ini","defaultModel":"qwen3.5-9b","upgradeModel":"qwen4-35b-a3b"}'
    Assert-Equal 'http://127.0.0.1:11435' $cfg.host 'host'
    Assert-Equal 'qwen3.5-9b' $cfg.defaultModel 'default'
    if ($cfg.upgradeModel) { throw '預設包不應啟用未安裝的 Qwen4' }
    $full = Get-PortableLlamaConfig '{"defaultModel":"qwen3.5-9b","upgradeModel":"qwen4-35b-a3b"}' -WithQwen4
    Assert-Equal 'qwen4-35b-a3b' $full.upgradeModel '選裝模型'
}

Test-Case 'portable preset keeps shared settings but excludes uninstalled Qwen4' {
    $ini = "version = 1`n[*]`nparallel = 1`n[qwen4-35b-a3b]`nmodel = ../models/gguf/qwen4.gguf`n[qwen3.5-9b]`nmodel = ../models/gguf/qwen3.5-9b.gguf`n"
    $small = Get-PortableLlamaPreset $ini
    if ($small -match 'qwen4') { throw '預設 preset 含 Qwen4' }
    if ($small -notmatch '\[\*\]' -or $small -notmatch 'qwen3.5-9b') { throw '遺失共用或預設模型設定' }
    Assert-Equal $ini (Get-PortableLlamaPreset $ini -WithQwen4) '完整設定'
}

Test-Case 'USB includes unchanged bytes when the install target changes' {
    $old = [pscustomobject]@{ id = 'model'; sha256 = 'same'; target = 'models/ollama/blob'; kind = 'file' }
    $new = [pscustomobject]@{ id = 'model'; sha256 = 'same'; target = 'models/gguf/model.gguf'; kind = 'file' }
    if (-not (Test-ComponentChanged $old $new)) { throw '換路徑必須放進 USB 更新包' }
    if (Test-ComponentChanged $new $new) { throw '相同元件不應重打包' }
}

Test-Case 'setup migrates a legacy model record without touching user data' {
    $r = New-TempDir
    try {
        New-Item -ItemType Directory -Force "$r\source", "$r\models\ollama", "$r\data\MarginChat", "$r\config" | Out-Null
        [IO.File]::WriteAllText("$r\source\model.bin", 'GGUF')
        [IO.File]::WriteAllText("$r\models\ollama\old.bin", 'OLD')
        [IO.File]::WriteAllText("$r\data\MarginChat\keep.txt", 'CHAT')
        [IO.File]::WriteAllText("$r\config\terms.txt", 'TERMS')
        $sha = (Get-FileHash "$r\source\model.bin").Hash.ToLowerInvariant()
        Write-Json "$r\installed.json" @{ version = '1.0.0'; components = @{ model = @{ sha256 = $sha } } }
        $component = @{ id = 'model'; version = '1'; file = 'model.bin'; kind = 'file'; target = 'models/gguf/model.gguf'; size = 4; sha256 = $sha }
        Write-Json "$r\source\manifest.json" @{ schemaVersion = 1; version = '1.1.0'; components = @($component) }
        # A pre-existing target is not proof that the old install record refers to it.
        New-Item -ItemType Directory -Force "$r\models\gguf" | Out-Null
        [IO.File]::WriteAllText("$r\models\gguf\model.gguf", 'BAD')
        $output = & powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\..\setup.ps1" -Root $r -Source "$r\source" -Manifest "$r\source\manifest.json" 2>&1
        if ($LASTEXITCODE -ne 0) { throw ($output -join "`n") }
        Assert-Equal 'GGUF' ([IO.File]::ReadAllText("$r\models\gguf\model.gguf")) '新 target'
        Assert-Equal 'OLD' ([IO.File]::ReadAllText("$r\models\ollama\old.bin")) '舊模型'
        Assert-Equal 'CHAT' ([IO.File]::ReadAllText("$r\data\MarginChat\keep.txt")) '對話'
        Assert-Equal 'TERMS' ([IO.File]::ReadAllText("$r\config\terms.txt")) '術語'
    } finally { Remove-Item $r -Recurse -Force }
}

if ($failed) { "$failed 項失敗"; exit 1 } else { '全部通過' }
