# 打包給同事（USB 第一次安裝）：產生可直接執行的完整資料夾，整個複製過去執行 start.cmd。
#   downloads\share\AI-PaperReader-vX.Y.Z\
# 先執行 publish-release.ps1 準備這一版的元件；這裡用 setup.ps1 把它們裝進新資料夾，
# 所以資料夾附有 installed.json，同事之後能用「說明 → 檢查更新」或 USB 更新包。
# 裡面是真正的檔案（不是 hard link），在裡面執行不會動到本機開發用的檔案。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\pack-share.ps1 [-Out D:\share]
param([string]$Out = '')
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
if (-not $Out) { $Out = "$Root\downloads\share" }
$version = (Get-Content "$Root\src\eatastar\outputs\client\package.json" -Raw | ConvertFrom-Json).version
$Release = "$Root\downloads\release\v$version"
if (-not (Test-Path "$Release\manifest.json")) { throw "找不到 $Release\manifest.json，先執行 publish-release.ps1" }
$Folder = "$Out\AI-PaperReader-v$version"
if (Test-Path $Folder) { Remove-Item $Folder -Recurse -Force }
New-Item -ItemType Directory -Force $Folder | Out-Null

& powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\setup.ps1" -Root $Folder -Source $Release -Manifest "$Release\manifest.json"
if ($LASTEXITCODE -ne 0) { throw 'setup.ps1 失敗' }

# 不能有個人資料或作者電腦的路徑。The names to look for are in an untracked file: listing them
# here would publish them.
"檢查個人資料…"
$privateList = "$Root\config\private-scan.txt"
if (-not (Test-Path $privateList)) { throw "找不到 $privateList（一行一個要擋下的字樣，例如帳號、電腦名稱、公司名稱；這個檔不進 git）" }
$patterns = @(Get-Content $privateList -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') }) + '\papers\'
$hits = node "$PSScriptRoot\scan-strings.mjs" $Folder @patterns
if ($LASTEXITCODE -ne 0) { $hits; throw '打包內容含個人資料或作者路徑，已停止。' }
$size = (Get-ChildItem $Folder -Recurse -File -Force | Measure-Object Length -Sum).Sum
'{0}  {1:N1} GB' -f $Folder, ($size / 1GB)
