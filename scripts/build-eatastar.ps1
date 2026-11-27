# 重新建置並部署 Eatastar，同時更新我們自己的版本號。
#
# 版本規則（與上游無關）：
#   - 版本號 MAJOR.MINOR.PATCH，從 1.0.0 起算；上游一直是 0.x，所以一眼就能分辨。
#   - 新功能或行為改變：-Bump minor；修 bug：-Bump patch；不改版號重建：-Bump none。
#   - 上游版本另存在 package.json 的 upstreamVersion，畫面右上角顯示「v1.2.0 · 上游 0.1.45」。
#   - buildId 為 YYYYMMDD.n（同一天第 n 次建置）。
#   - 改版號時自動在 src\eatastar 的 main commit「Release vX.Y.Z」並打 tag vX.Y.Z；
#     上層 repo 的 tag 在 export-patches 並 commit 後手動打（見 CLAUDE.md）。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\build-eatastar.ps1 -Bump minor -Note "左側欄可收合"
param(
    [ValidateSet('major', 'minor', 'patch', 'none')][string]$Bump = 'patch',
    [string]$Note = ''
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\build-env.ps1"
$Root   = Split-Path -Parent $PSScriptRoot
$Client = "$Root\src\eatastar\outputs\client"
$App    = "$Root\apps\eatastar"
$Prev   = "$Root\apps\eatastar-prev"

if (Get-Process | Where-Object { $_.Path -like "$Root\apps\eatastar*" }) {
    throw 'Eatastar 正在執行，請先從視窗右上角關閉（讓它正常存檔）再重新建置。'
}

# 1. 更新版本號（只改 version / buildId / buildTime 三個欄位）
Push-Location $Client
try {
    $version = node -e @"
const fs = require('fs'); const raw = fs.readFileSync('package.json', 'utf8'); const pkg = JSON.parse(raw);
const [major, minor, patch] = pkg.version.split(/[.-]/).map(Number); const bump = process.argv[1];
if (bump === 'major') pkg.version = (major + 1) + '.0.0';
else if (bump === 'minor') pkg.version = major + '.' + (minor + 1) + '.0';
else if (bump === 'patch') pkg.version = major + '.' + minor + '.' + (patch + 1);
const d = new Date(), day = '' + d.getFullYear() + String(d.getMonth() + 1).padStart(2, '0') + String(d.getDate()).padStart(2, '0');
const [lastDay, n] = String(pkg.buildId || '').split('.');
pkg.buildId = day + '.' + (lastDay === day ? Number(n) + 1 : 1); pkg.buildTime = d.toISOString();
const text = JSON.stringify(pkg, null, 2) + '\n'; fs.writeFileSync('package.json', raw.includes('\r\n') ? text.replace(/\n/g, '\r\n') : text);
console.log(pkg.version + ' ' + pkg.buildId + ' ' + (pkg.upstreamVersion || ''));
"@ $Bump
    $ver, $build, $upstream = $version.Trim() -split ' '
    "版本：v$ver（build $build，上游 $upstream）"

    # 2. 測試與建置
    cmd /c "pnpm install --frozen-lockfile --offline 2>&1" | Out-Null
    $test = cmd /c "pnpm test 2>&1" | Out-String
    if ($test -notmatch '# fail 0') { $test | Select-String '^not ok' ; throw '測試失敗，已停止部署。' }
    cmd /c "pnpm run build:desktop --zip-only 2>&1" | Select-Object -Last 1
} finally { Pop-Location }

# 3. 部署：保留上一版在 apps\eatastar-prev 以便回退
$built = "$Root\src\eatastar\work\desktop-package-$ver\release\win-unpacked"
if (-not (Test-Path "$built\AI-Embedded-Paper-PDF-Reader.exe")) { throw "找不到建置結果：$built" }
if (Test-Path $Prev) { Remove-Item $Prev -Recurse -Force }
if (Test-Path $App)  { Move-Item $App $Prev }
Copy-Item $built $App -Recurse
"已部署到 $App（上一版在 $Prev）"

# 4. 記錄到 CHANGELOG.md（最新在最上面）
if ($Note) {
    $log = "$Root\CHANGELOG.md"
    $entry = "## v$ver — $(Get-Date -Format yyyy-MM-dd)（build $build，上游 $upstream）`n`n- $Note`n"
    $body = if (Test-Path $log) { (Get-Content $log -Raw -Encoding UTF8) -replace '^# [^\n]*\n+', '' } else { '' }
    [IO.File]::WriteAllText($log, "# Eatastar 本機版本紀錄`n`n$entry`n$body", (New-Object Text.UTF8Encoding($false)))
    "已寫入 CHANGELOG.md"
}

# 5. 改版號時：commit 版本號並打 tag
if ($Bump -ne 'none') {
    $repo = Join-Path $Root 'src\eatastar'
    git -C $repo commit -q -m "Release v$ver" -- outputs/client/package.json
    if ($LASTEXITCODE -ne 0) { throw "commit 版本號失敗（$repo）" }
    git -C $repo tag -a "v$ver" -m "Eatastar v$ver"
    if ($LASTEXITCODE -ne 0) { throw "打 tag v$ver 失敗（$repo）" }
    "已 commit 並打 tag v$ver（src\eatastar）"
}
