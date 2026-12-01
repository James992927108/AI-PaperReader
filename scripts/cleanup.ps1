# 刪除過時的 build、打包、下載與 log（全部是 git 忽略、可重建的檔案）。
# build-eatastar.ps1 與 publish-release.ps1 結束時自動執行；只印一行結果。
#
# 保留：data\、apps\（含 eatastar-prev）、目前 manifest 用到的檔案、目前版本的完整打包、
#       最新 2 版的 build、目前與前一版的 release（pack-usb.ps1 -From 要用）。
# 測試或結論要留下的，寫進 docs\ 用 git 記錄，不靠這些檔案。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\cleanup.ps1 [-Root <專案資料夾>]
param([string]$Root = '')
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
$Keep = @{ Builds = 2; Releases = 2; VmLogs = 3; OllamaLogs = 10; LogDays = 14 }

$version = (Get-Content "$Root\src\eatastar\outputs\client\package.json" -Raw | ConvertFrom-Json).version
$doomed = New-Object System.Collections.ArrayList
function Add-Doomed($items) { foreach ($i in @($items)) { if ($i) { [void]$doomed.Add($i) } } }
function Get-Children([string]$path, [string]$filter = '*') { if (Test-Path $path) { Get-ChildItem $path -Filter $filter -Force } }
# Newest first by the version in the name; names without one sort last.
function Get-ByVersion($items, [string]$pattern) {
    @($items) | Where-Object { $_ } | Sort-Object { if ($_.Name -match $pattern) { [version]$Matches[1] } else { [version]'0.0' } } -Descending
}

# Builds: keep the newest few.
$packages = Get-ByVersion (Get-Children "$Root\src\eatastar\work" 'desktop-package-*') 'desktop-package-([\d.]+)'
Add-Doomed ($packages | Select-Object -Skip $Keep.Builds)
$zips = Get-ByVersion (Get-Children "$Root\src\eatastar\outputs\windows" '*-Windows-x64.zip') '-([\d.]+)-Windows-x64\.zip$'
foreach ($zip in $zips | Select-Object -Skip $Keep.Builds) { Add-Doomed $zip; Add-Doomed (Get-Children $zip.DirectoryName "$($zip.Name).sha256") }
# Unit tests recreate these on every run.
Add-Doomed (Get-Children "$Root\src\eatastar\work" '*-tests' | Where-Object PSIsContainer)

# Releases: the current one and the one before it.
$releases = Get-ByVersion (Get-Children "$Root\downloads\release" 'v*') '^v([\d.]+)$'
Add-Doomed ($releases | Select-Object -Skip $Keep.Releases)

# Shared packages: only the current full folder and the updates that lead to it.
Add-Doomed (Get-Children "$Root\downloads\share" | Where-Object { $_.Name -ne "AI-PaperReader-v$version" -and $_.Name -notlike "AI-PaperReader-update-*-to-v$version" })

# Download cache: only files the current manifest still uses.
$manifest = "$Root\config\manifest.json"
if (Test-Path $manifest) {
    $used = @((Get-Content $manifest -Raw -Encoding UTF8 | ConvertFrom-Json).components | ForEach-Object file)
    # publish-release.ps1 names its cached Ollama zip by version.
    $used += (Get-Content $manifest -Raw -Encoding UTF8 | ConvertFrom-Json).components | Where-Object id -eq 'ollama' | ForEach-Object { "ollama-windows-amd64-$($_.version).zip" }
    Add-Doomed (Get-Children "$Root\downloads\packages" | Where-Object { $_.Name -notin $used })
}
Add-Doomed (Get-Item "$Root\downloads\ollama" -ErrorAction SilentlyContinue)

# Logs nobody reads: the newest few VM runs, and nothing older than two weeks.
Add-Doomed (Get-Children "$Root\logs\vm" | Sort-Object LastWriteTime -Descending | Select-Object -Skip $Keep.VmLogs)
# Ollama writes one log per start; only the latest few help when something goes wrong.
$ollamaRuns = Get-Children "$Root\logs" 'ollama-*.log' | Sort-Object LastWriteTime -Descending | Select-Object -Skip $Keep.OllamaLogs
foreach ($run in $ollamaRuns) { Add-Doomed $run; Add-Doomed (Get-Item "$($run.FullName).out" -ErrorAction SilentlyContinue) }
$cutoff = (Get-Date).AddDays(-$Keep.LogDays)
if (Test-Path "$Root\logs") { Add-Doomed (Get-ChildItem "$Root\logs" -Recurse -File -Force | Where-Object { $_.LastWriteTime -lt $cutoff -and $_.FullName -notlike "$Root\logs\vm\*" }) }

$bytes = 0
foreach ($item in $doomed) {
    if (-not (Test-Path $item.FullName)) { continue }
    $bytes += if ($item.PSIsContainer) { (Get-ChildItem $item.FullName -Recurse -File -Force | Measure-Object Length -Sum).Sum } else { $item.Length }
    Remove-Item $item.FullName -Recurse -Force
}
'清理：刪除 {0} 項，釋放 {1:N1} GB' -f $doomed.Count, ($bytes / 1GB)
