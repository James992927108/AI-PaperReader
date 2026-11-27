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
function New-TempDir { $d = Join-Path ([IO.Path]::GetTempPath()) ("share-test-" + [guid]::NewGuid()); New-Item -ItemType Directory $d | Out-Null; $d }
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

if ($failed) { "$failed 項失敗"; exit 1 } else { '全部通過' }
