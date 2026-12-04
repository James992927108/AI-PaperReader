# pack-share.ps1 與 build-eatastar.ps1 共用的函式（測試：scripts\tests\test-scripts.ps1）。

$script:Utf8NoBom = New-Object Text.UTF8Encoding($false)

function Get-Sha256Hex([byte[]]$bytes) {
    -join ([Security.Cryptography.SHA256]::Create().ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') })
}

# Copies the Ollama model store from $src to $dst: blobs as hard links (same volume), manifests
# rewritten. num_gpu is removed from model params, because the author's value fails to load on
# GPUs with less VRAM; changed blobs get new digests, and manifest lists (manifests-v2) are
# followed into each child manifest that was downloaded.
function Copy-OllamaModels([string]$src, [string]$dst) {
    New-Item -ItemType Directory -Force "$dst\blobs" | Out-Null
    $wanted = @{}
    $writeBlob = {
        param([byte[]]$bytes)
        $hash = Get-Sha256Hex $bytes
        [IO.File]::WriteAllBytes("$dst\blobs\sha256-$hash", $bytes)
        $wanted["sha256-$hash"] = $true
        $hash
    }
    $update = {
        param($manifest)
        foreach ($entry in @($manifest.manifests) | Where-Object { $_ }) {
            $name = $entry.digest -replace ':', '-'
            if (-not (Test-Path "$src\blobs\$name")) { continue }
            $child = Get-Content "$src\blobs\$name" -Raw | ConvertFrom-Json
            if (& $update $child) {
                $bytes = $script:Utf8NoBom.GetBytes(($child | ConvertTo-Json -Depth 10 -Compress))
                $entry.digest = 'sha256:' + (& $writeBlob $bytes)
                if ($entry.PSObject.Properties.Name -contains 'size') { $entry.size = $bytes.Length }
            } else { $wanted[$name] = $true }
        }
        $changed = $false
        foreach ($layer in @($manifest.config) + @($manifest.layers) | Where-Object { $_ }) {
            $name = $layer.digest -replace ':', '-'
            if ($layer.mediaType -eq 'application/vnd.ollama.image.params') {
                $params = Get-Content "$src\blobs\$name" -Raw | ConvertFrom-Json
                if ($params.PSObject.Properties.Name -contains 'num_gpu') {
                    $params.PSObject.Properties.Remove('num_gpu')
                    $bytes = $script:Utf8NoBom.GetBytes(($params | ConvertTo-Json -Compress))
                    $hash = & $writeBlob $bytes
                    $layer.digest = "sha256:$hash"; $layer.size = $bytes.Length
                    if ($layer.PSObject.Properties.Name -contains 'from') { $layer.from = "sha256-$hash" }
                    $changed = $true
                    continue
                }
            }
            $wanted[$name] = $true
        }
        $changed
    }
    foreach ($dir in 'manifests', 'manifests-v2') {
        if (-not (Test-Path "$src\$dir")) { continue }
        Get-ChildItem "$src\$dir" -Recurse -File | ForEach-Object {
            $manifest = Get-Content $_.FullName -Raw | ConvertFrom-Json
            $null = & $update $manifest
            $target = Join-Path "$dst\$dir" $_.FullName.Substring("$src\$dir".Length + 1)
            New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
            [IO.File]::WriteAllText($target, ($manifest | ConvertTo-Json -Depth 10 -Compress), $script:Utf8NoBom)
        }
    }
    foreach ($name in @($wanted.Keys)) {
        if (-not (Test-Path "$dst\blobs\$name")) { New-Item -ItemType HardLink -Path "$dst\blobs\$name" -Target "$src\blobs\$name" | Out-Null }
        if (Test-Path "$src\metadata\$name.json") {
            New-Item -ItemType Directory -Force "$dst\metadata" | Out-Null
            if (-not (Test-Path "$dst\metadata\$name.json")) { New-Item -ItemType HardLink -Path "$dst\metadata\$name.json" -Target "$src\metadata\$name.json" | Out-Null }
        }
    }
}

# The interpreter a venv was built on, resolved to its real folder (uv links it through a junction).
function Get-VenvPythonHome([string]$venv) {
    $line = (Get-Content "$venv\pyvenv.cfg") -match '^home\s*=' | Select-Object -First 1
    $pyHome = Get-Item (($line -replace '^home\s*=\s*', '').Trim())
    if ($pyHome.LinkType) { $pyHome = Get-Item ($pyHome.Target | Select-Object -First 1) }
    $pyHome
}

# A colleague's own Ollama on 11434 has other models; the portable copy runs its own on 11435.
function Get-PortableOllamaConfig([string]$json) {
    $config = $json | ConvertFrom-Json
    $config.host = 'http://127.0.0.1:11435'
    $config
}

function Get-PortableLlamaConfig([string]$json, [switch]$WithQwen4) {
    $config = $json | ConvertFrom-Json
    $config | Add-Member -NotePropertyName host -NotePropertyValue 'http://127.0.0.1:11435' -Force
    if (-not $WithQwen4) { $config.PSObject.Properties.Remove('upgradeModel') }
    $config
}

function Get-PortableLlamaPreset([string]$text, [switch]$WithQwen4) {
    if ($WithQwen4) { return $text }
    # 保留全域與 wildcard 設定；未安裝的模型不能註冊進 router。
    [regex]::Replace($text, '(?ms)^\[qwen4-35b-a3b\][^\r\n]*\r?\n.*?(?=^\[|\z)', '')
}

function Test-ComponentChanged($old, $current) {
    if (-not $old) { return $true }
    foreach ($key in 'sha256', 'target', 'kind', 'strip') {
        if ($old.$key -ne $current.$key) { return $true }
    }
    $false
}

function New-ReleaseTag([string]$repo, [string]$version) {
    # Under Stop, PowerShell 5.1 turns git's stderr warnings (e.g. LF→CRLF) into exceptions even on
    # success; the exit codes below decide instead.
    $ErrorActionPreference = 'Continue'
    git -C $repo commit -q -m "Release v$version" -- outputs/client/package.json
    if ($LASTEXITCODE -ne 0) { throw "commit 版本號失敗（$repo）" }
    git -C $repo tag -a "v$version" -m "Eatastar v$version"
    if ($LASTEXITCODE -ne 0) { throw "打 tag v$version 失敗（$repo）" }
}

# Zips $folder (including its own name) with "/" separators: .NET Framework's
# ZipFile.CreateFromDirectory writes "\" on Windows, which other unzip tools mishandle.
# Zip64 is used automatically for the multi-GB model files; names are stored as UTF-8.
# Entries are sorted and carry a fixed time, so packing the same content again gives the same
# bytes and the sha256 already committed in config\manifest.json stays valid.
function New-ZipFromFolder([string]$folder, [string]$zipPath, [IO.Compression.CompressionLevel]$level) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $base = (Resolve-Path $folder).Path
    $prefix = (Split-Path $base -Leaf) + '/'
    $stamp = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
    $items = @(Get-ChildItem $base -Recurse -Force)
    [Array]::Sort([string[]]($items | ForEach-Object FullName), $items, [StringComparer]::Ordinal)
    $zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create, [Text.Encoding]::UTF8)
    try {
        foreach ($item in $items) {
            $name = $prefix + $item.FullName.Substring($base.Length + 1).Replace('\', '/')
            if ($item.PSIsContainer) {
                if (-not (Get-ChildItem $item.FullName -Force | Select-Object -First 1)) { $zip.CreateEntry("$name/").LastWriteTime = $stamp }
            } else {
                $entry = $zip.CreateEntry($name, $level); $entry.LastWriteTime = $stamp
                $out = $entry.Open(); $in = [IO.File]::OpenRead($item.FullName)
                try { $in.CopyTo($out) } finally { $in.Dispose(); $out.Dispose() }
            }
        }
    } finally { $zip.Dispose() }
}
