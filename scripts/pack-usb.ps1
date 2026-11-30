# USB 更新包：只放 -From 版本之後有變動的元件，同事把 packages\ 放進他的 AI-PaperReader 資料夾，執行 update.cmd。
#   downloads\share\AI-PaperReader-update-v<From>-to-v<版本>\packages\
# 先執行 publish-release.ps1 準備這一版的元件。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\pack-usb.ps1 -From 1.8.0 [-Out E:\]
param([Parameter(Mandatory)][string]$From, [string]$Out = '')
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = "$Root\downloads\share" }
$version = (Get-Content "$Root\src\eatastar\outputs\client\package.json" -Raw | ConvertFrom-Json).version
$Release = "$Root\downloads\release\v$version"
$oldManifest = "$Root\downloads\release\v$($From.TrimStart('v'))\manifest.json"
if (-not (Test-Path "$Release\manifest.json")) { throw "找不到 $Release\manifest.json，先執行 publish-release.ps1" }
if (-not (Test-Path $oldManifest)) { throw "找不到 $oldManifest（舊版的 manifest）" }

$old = @{}
(Get-Content $oldManifest -Raw | ConvertFrom-Json).components | ForEach-Object { $old[$_.id] = $_.sha256 }
$new = (Get-Content "$Release\manifest.json" -Raw | ConvertFrom-Json).components
$changed = @($new | Where-Object { $old[$_.id] -ne $_.sha256 })

$Folder = "$Out\AI-PaperReader-update-v$($From.TrimStart('v'))-to-v$version"
if (Test-Path $Folder) { Remove-Item $Folder -Recurse -Force }
New-Item -ItemType Directory -Force "$Folder\packages" | Out-Null
foreach ($c in $changed) { Copy-Item "$Release\$($c.file)" "$Folder\packages\$($c.file)" }
Copy-Item "$Release\manifest.json" "$Folder\packages\manifest.json"
[IO.File]::WriteAllText("$Folder\說明.txt", @"
AI-PaperReader 更新 v$($From.TrimStart('v')) → v$version

1. 關閉 AI-PaperReader。
2. 把這裡的 packages 資料夾複製到你的 AI-PaperReader 資料夾裡（和 start.cmd 同一層）。
3. 執行 update.cmd。完成後會自動開啟，packages 資料夾之後可以刪掉。
對話、批註、譯文與自己加的術語不會被動到。
"@, (New-Object Text.UTF8Encoding($true)))
$size = ($changed | ForEach-Object { [double]$_.size } | Measure-Object -Sum).Sum
'{0}：{1} 個元件有變動（{2}），{3:N0} MB' -f $Folder, $changed.Count, (($changed | ForEach-Object id) -join '、'), ($size / 1MB)
