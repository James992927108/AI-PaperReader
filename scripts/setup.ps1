# 安裝或更新 AI-PaperReader 的元件（Eatastar、Python、Ollama、模型…），依 config\manifest.json。
#
# 每個元件以 sha256 辨識，依序：
#   1. 已安裝且 sha256 相同（installed.json）→ 跳過
#   2. 本機來源有同名檔且 sha256 相同 → 直接用，不連網（USB：資料夾旁的 packages\，或 -Source 指定）
#   3. 否則依 manifest 的 url 下載（curl.exe，可續傳），驗 sha256 後安裝
# data\ 與 config\ 裡使用者的檔案（terms.txt 等）不會被動到。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 [-Source E:\packages] [-Check] [-KeepDownloads]
#   -Check          只列出每個元件會怎麼處理，不下載也不安裝
#   -KeepDownloads  下載的檔案留在 downloads\packages\（之後可複製到 USB 給別人用）
#   -WaitForApp     先等 AI-PaperReader 關閉（最多 60 秒；「說明 → 檢查更新」用）
#   -Start          完成後開啟 AI-PaperReader
#   -Root           安裝到別的資料夾（打包用）
param(
    [string[]]$Source = @(),
    [string]$Manifest = '',
    [string]$Root = '',
    [switch]$Check,
    [switch]$KeepDownloads,
    [switch]$WaitForApp,
    [switch]$Start,
    [switch]$PauseOnError
)
$ErrorActionPreference = 'Stop'
# Run in a window of its own (update.cmd, or Help > Check for updates): on failure the window
# stays open until Enter, so the message can be read.
trap { "失敗：$($_.Exception.Message)"; if ($PauseOnError) { Read-Host '按 Enter 關閉' | Out-Null }; exit 1 }
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
$Root = [IO.Path]::GetFullPath($Root).TrimEnd('\')
$InstalledPath = Join-Path $Root 'installed.json'
$Cache = Join-Path $Root 'downloads\packages'
$ConfigManifest = Join-Path $Root 'config\manifest.json'

function Read-Json([string]$path) { Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json }
function Write-JsonAtomic([string]$path, $value) {
    $temporary = "$path.tmp"
    [IO.File]::WriteAllText($temporary, ($value | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
    Move-Item $temporary $path -Force
}
# Hashed in chunks so a progress bar can move: the models are several GB and Get-FileHash
# shows nothing for minutes, which looks like a hang.
function Get-Sha256([string]$path) {
    # .NET resolves relative paths against the process directory, not PowerShell's current location.
    $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($path)
    try {
        $total = [math]::Max([int64]1, $stream.Length)
        $buffer = New-Object byte[] (4MB)
        $name = Split-Path $path -Leaf
        $done = 0L; $shown = -1
        while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            [void]$sha.TransformBlock($buffer, 0, $read, $null, 0)
            $done += $read
            $percent = [int](100 * $done / $total)
            # Write-Progress is slow on PowerShell 5.1: only when the percentage changes.
            if ($percent -ne $shown -and $total -gt 64MB) {
                Write-Progress -Id 2 -ParentId 1 -Activity "驗證 $name" -Status ('{0} / {1}' -f (Format-Size $done), (Format-Size $total)) -PercentComplete $percent
                $shown = $percent
            }
        }
        [void]$sha.TransformFinalBlock($buffer, 0, 0)
        Write-Progress -Id 2 -Activity "驗證 $name" -Completed
        ([BitConverter]::ToString($sha.Hash) -replace '-', '').ToLowerInvariant()
    } finally { $stream.Dispose(); $sha.Dispose() }
}
function Format-Size([double]$bytes) { if ($bytes -le 0) { '0' } elseif ($bytes -ge 1GB) { '{0:N1} GB' -f ($bytes / 1GB) } elseif ($bytes -ge 1MB) { '{0:N0} MB' -f ($bytes / 1MB) } else { '{0:N0} KB' -f [math]::Max(1, $bytes / 1KB) } }

# Targets come from a downloaded manifest: never let one point outside the app folder.
function Resolve-Target([string]$relative) {
    if (-not $relative -or [IO.Path]::IsPathRooted($relative) -or $relative -match '(^|[\\/])\.\.([\\/]|$)') { throw "manifest 的 target 不合法：$relative" }
    $full = [IO.Path]::GetFullPath((Join-Path $Root $relative))
    $parts = $relative -split '[\\/]'
    # pdf2zh's layout model and fonts live under data\pdf2zh-home; the rest of data\ is the user's.
    $userData = $parts[0] -in 'config', 'logs' -or ($parts[0] -eq 'data' -and $parts[1] -ne 'pdf2zh-home')
    if ($userData) { throw "manifest 不能寫到使用者資料夾：$relative" }
    if (-not $full.StartsWith($Root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw "manifest 的 target 在資料夾外：$relative" }
    $full
}

function Find-Local($component, [string[]]$folders) {
    foreach ($folder in $folders) {
        $candidate = Join-Path $folder $component.file
        if ((Test-Path $candidate -PathType Leaf) -and (Get-Item $candidate).Length -eq [int64]$component.size -and (Get-Sha256 $candidate) -eq $component.sha256) { return $candidate }
    }
    $null
}

function Get-Remote($component) {
    if (-not $component.url) { throw "$($component.id) 沒有下載網址，也沒有在本機來源找到 $($component.file)" }
    New-Item -ItemType Directory -Force $Cache | Out-Null
    $final = Join-Path $Cache $component.file
    $partial = "$final.part"
    # A complete .part left by an interrupted check is verified as is: resuming it would ask the
    # server for bytes past the end, which fails every time.
    if (-not ((Test-Path $partial) -and (Get-Item $partial).Length -eq [int64]$component.size)) {
        # -C - resumes an interrupted download; --fail keeps an HTML error page from being saved as the file.
        & curl.exe -L --fail --retry 5 --retry-delay 3 -C - --progress-bar -o $partial $component.url
        if ($LASTEXITCODE -ne 0) {
            # The server may refuse to resume (or the .part is bad): start over once.
            Remove-Item $partial -Force -ErrorAction SilentlyContinue
            & curl.exe -L --fail --retry 5 --retry-delay 3 --progress-bar -o $partial $component.url
        }
        if ($LASTEXITCODE -ne 0) { Remove-Item $partial -Force -ErrorAction SilentlyContinue; throw "下載 $($component.id) 失敗（curl $LASTEXITCODE）：$($component.url)" }
    }
    if ((Get-Sha256 $partial) -ne $component.sha256) {
        Remove-Item $partial -Force
        throw "$($component.file) 的 sha256 不符，已刪除，請重新執行"
    }
    Move-Item $partial $final -Force
    $final
}

function Install-Component($component, [string]$file) {
    if ($component.kind -eq 'overlay') {
        # Framework and model settings: copied over the app folder file by file, never into
        # the user's data, logs or term list, and without deleting what is already there.
        $staging = Join-Path $Root "downloads\overlay-$($component.id)"
        if (Test-Path $staging) { Remove-Item $staging -Recurse -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($file, $staging)
        $base = if ($component.strip) { Join-Path $staging $component.strip } else { $staging }
        foreach ($item in Get-ChildItem $base -Recurse -File) {
            $relative = $item.FullName.Substring($base.Length + 1)
            $first = ($relative -split '\\')[0]
            if ($first -in 'data', 'logs' -or $relative -eq 'config\terms.txt') { continue }
            $destination = Join-Path $Root $relative
            New-Item -ItemType Directory -Force (Split-Path $destination) | Out-Null
            Copy-Item $item.FullName $destination -Force
        }
        Remove-Item $staging -Recurse -Force
        return
    }
    $target = Resolve-Target $component.target
    New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
    if ($component.kind -eq 'file') {
        Copy-Item $file "$target.new" -Force
        Move-Item "$target.new" $target -Force
        return
    }
    # Unpack beside the target and swap, so a failed unpack leaves the old version in place.
    $staging = "$target.new"
    if (Test-Path $staging) { Remove-Item $staging -Recurse -Force }
    New-Item -ItemType Directory -Force $staging | Out-Null
    switch ($component.kind) {
        'zip' { Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::ExtractToDirectory($file, $staging) }
        'tar.gz' { & tar.exe -xzf $file -C $staging; if ($LASTEXITCODE -ne 0) { throw "解壓 $($component.file) 失敗" } }
        default { throw "不支援的 kind：$($component.kind)" }
    }
    $content = if ($component.strip) { Join-Path $staging $component.strip } else { $staging }
    if (-not (Test-Path $content)) { throw "$($component.file) 裡找不到 $($component.strip)" }
    $old = "$target.old"
    if (Test-Path $old) { Remove-Item $old -Recurse -Force }
    if (Test-Path $target) { Rename-Item $target (Split-Path $old -Leaf) }
    try { Move-Item $content $target }
    catch { if (Test-Path $old) { Rename-Item $old (Split-Path $target -Leaf) }; throw }
    if (Test-Path $staging) { Remove-Item $staging -Recurse -Force }
    if (Test-Path $old) { Remove-Item $old -Recurse -Force }
}

function Find-Manifest([string[]]$folders) {
    if ($Manifest) {
        New-Item -ItemType Directory -Force (Split-Path $ConfigManifest) | Out-Null
        if ([IO.Path]::GetFullPath($Manifest) -ne $ConfigManifest) { Copy-Item $Manifest $ConfigManifest -Force }
        return $ConfigManifest
    }
    # A USB update carries the new manifest in packages\; use it when it is newer than ours.
    $current = if (Test-Path $ConfigManifest) { [version](Read-Json $ConfigManifest).version } else { [version]'0.0' }
    foreach ($folder in $folders) {
        $candidate = Join-Path $folder 'manifest.json'
        if ((Test-Path $candidate) -and [version](Read-Json $candidate).version -gt $current) {
            New-Item -ItemType Directory -Force (Split-Path $ConfigManifest) | Out-Null
            Copy-Item $candidate $ConfigManifest -Force
            return $ConfigManifest
        }
    }
    if (Test-Path $ConfigManifest) { return $ConfigManifest }
    # A fresh framework download has no manifest yet: fetch the one of its own release.
    $release = Read-Json (Join-Path $Root 'config\release.json')
    New-Item -ItemType Directory -Force (Split-Path $ConfigManifest) | Out-Null
    # Downloaded beside and renamed, so an interrupted download never leaves half a manifest.
    & curl.exe -L --fail --retry 5 -s -o "$ConfigManifest.tmp" "https://github.com/$($release.repo)/releases/download/v$($release.version)/manifest.json"
    if ($LASTEXITCODE -ne 0) { Remove-Item "$ConfigManifest.tmp" -ErrorAction SilentlyContinue; throw "無法下載 v$($release.version) 的 manifest（curl $LASTEXITCODE）" }
    Move-Item "$ConfigManifest.tmp" $ConfigManifest -Force
    $ConfigManifest
}
function Test-AppRunning { [bool](Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith((Join-Path $Root 'apps') + '\', [StringComparison]::OrdinalIgnoreCase) }) }

# --- main ---
if ($WaitForApp) {
    for ($i = 0; $i -lt 60 -and (Test-AppRunning); $i++) { if ($i -eq 0) { '等待 AI-PaperReader 關閉…' }; Start-Sleep -Seconds 1 }
}
$folders = @($Source) + @((Join-Path $Root 'packages'), $Cache) | Where-Object { $_ -and (Test-Path $_) }
$Manifest = Find-Manifest $folders
$plan = Read-Json $Manifest
if ($plan.schemaVersion -ne 1) { throw "不認得的 manifest 版本：$($plan.schemaVersion)" }
# A manifest can come from a USB stick: every field that becomes a path or a download must be plain.
foreach ($c in $plan.components) {
    $bad = @()
    if ($c.id -notmatch '^[a-z0-9][a-z0-9.-]*$') { $bad += 'id' }
    if ($c.file -notmatch '^[\w.+-]+$' -or $c.file -match '^\.+$') { $bad += 'file' }
    if ($c.strip -and $c.strip -notmatch '^[\w.-]+$') { $bad += 'strip' }
    if ($c.url -and $c.url -notmatch '^https://') { $bad += 'url' }
    if ($c.sha256 -notmatch '^[a-f0-9]{64}$') { $bad += 'sha256' }
    if ($c.kind -notin 'zip', 'tar.gz', 'file', 'overlay') { $bad += 'kind' }
    if ($bad) { throw "manifest 的元件 $($c.id) 欄位不合法：$($bad -join ', ')" }
}
$installed = @{}
$installedVersion = $null
# A damaged installed.json only means components are checked again, never a failed update.
try { if (Test-Path $InstalledPath) { $saved = Read-Json $InstalledPath; $installedVersion = $saved.version; $saved.components.PSObject.Properties | ForEach-Object { $installed[$_.Name] = $_.Value } } }
catch { "installed.json 讀不到，重新檢查每個元件。"; $installed = @{} }

"AI-PaperReader v$($plan.version)：檢查 $($plan.components.Count) 個元件"
$index = 0
$work = foreach ($component in $plan.components) {
    $index++
    Write-Progress -Id 1 -Activity "檢查元件 $index / $($plan.components.Count)" -Status "$($component.id)（$(Format-Size $component.size)）" -PercentComplete ([int](100 * ($index - 1) / $plan.components.Count))
    $target = if ($component.kind -eq 'overlay') { $Root } else { Resolve-Target $component.target }
    $have = $installed[$component.id]
    $item = if ($have -and $have.sha256 -eq $component.sha256 -and $have.target -eq $component.target -and $have.kind -eq $component.kind -and $have.strip -eq $component.strip -and (Test-Path $target)) { [pscustomobject]@{ Component = $component; Action = 'skip'; File = $null } }
    else {
        $local = Find-Local $component $folders
        if ($local) { [pscustomobject]@{ Component = $component; Action = 'local'; File = $local } }
        else { [pscustomobject]@{ Component = $component; Action = 'download'; File = $null } }
    }
    # Printed as soon as each component is checked, not after all of them.
    $label = @{ skip = '已安裝'; local = '本機檔案'; download = '下載' }[$item.Action]
    Write-Host ('  {0,-8} {1} {2}（{3}）' -f $label, $component.id, $component.version, (Format-Size $component.size))
    $item
}
Write-Progress -Id 1 -Activity '檢查元件' -Completed
$todo = @($work | Where-Object Action -ne 'skip')
$downloadBytes = ($todo | Where-Object Action -eq 'download' | ForEach-Object { [double]$_.Component.size } | Measure-Object -Sum).Sum
function Complete-Setup {
    # The term list is the user's: shipped as a default and copied only when missing.
    $terms = Join-Path $Root 'config\terms.txt'
    $default = Join-Path $Root 'config\terms.default.txt'
    if (-not (Test-Path $terms) -and (Test-Path $default)) { Copy-Item $default $terms }
    foreach ($dir in 'logs', 'data\MarginChat') { New-Item -ItemType Directory -Force (Join-Path $Root $dir) | Out-Null }
    $downloads = Join-Path $Root 'downloads'
    if ((Test-Path $downloads) -and -not (Get-ChildItem $downloads -Recurse -File)) { Remove-Item $downloads -Recurse -Force }
    if ($Start) { Start-Process -FilePath (Join-Path $Root 'start.cmd') -WorkingDirectory $Root -WindowStyle Minimized }
}
if (-not $todo.Count) { '全部是最新的。'; if (-not $Check) { Complete-Setup }; return }
'要安裝 {0} 個元件，其中下載 {1}' -f $todo.Count, (Format-Size ([double]$downloadBytes))
if ($Check) { return }

if (Test-AppRunning) { throw '請先關閉 AI-PaperReader（執行 stop.cmd）再安裝或更新。' }
foreach ($item in $todo) {
    $component = $item.Component
    "→ $($component.id) $($component.version)"
    $file = if ($item.Action -eq 'local') { $item.File } else { Get-Remote $component }
    Install-Component $component $file
    $installed[$component.id] = [pscustomobject]@{ version = $component.version; sha256 = $component.sha256; target = $component.target; kind = $component.kind; strip = $component.strip }
    # Written after every component, so an interrupted run resumes where it stopped.
    # The version changes only once every component is in: an interrupted update still reports the old one.
    Write-JsonAtomic $InstalledPath ([pscustomobject]@{ schemaVersion = 1; version = $installedVersion; components = [pscustomobject]$installed })
    if ($item.Action -eq 'download' -and -not $KeepDownloads) { Remove-Item $file -Force }
}
Write-JsonAtomic $InstalledPath ([pscustomobject]@{ schemaVersion = 1; version = $plan.version; components = [pscustomobject]$installed })
Complete-Setup
"完成：AI-PaperReader v$($plan.version)"
