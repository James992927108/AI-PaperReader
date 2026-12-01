# 在 Windows Sandbox（乾淨的 Windows，沒有開發工具）彩排同事的安裝與 USB 更新，說明：docs\windows-sandbox.md
#   1. 從 USB 安裝 -From 版（框架 zip ＋ downloads\release\v<From> 的元件）
#   2. 加入自訂術語與 data 標記
#   3. 用 pack-usb.ps1 的更新包更新到目前版本，確認術語與 data 保留
#   4. 啟動程式，確認視窗載入（Sandbox 沒有 GPU，不測模型）
# 先準備：publish-release.ps1（兩個版本都要有 downloads\release\v<版本>）、pack-usb.ps1 -From <From>。
# 結果在 logs\vm\rehearsal-<時間>\（result.json、transcript.log、startup.log）。約 10 分鐘。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\vm\run-sandbox-rehearsal.ps1 -From 1.9.1
param([Parameter(Mandatory)][string]$From, [int]$TimeoutMinutes = 30)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$From = $From.TrimStart('v')
$To = (Get-Content "$Root\src\eatastar\outputs\client\package.json" -Raw | ConvertFrom-Json).version
$update = "$Root\downloads\share\AI-PaperReader-update-v$From-to-v$To"
foreach ($need in "$Root\downloads\release\v$From\manifest.json", "$Root\downloads\release\v$To\manifest.json", "$update\packages\manifest.json") {
    if (-not (Test-Path $need)) { throw "找不到 $need（先執行 publish-release.ps1 與 pack-usb.ps1 -From $From）" }
}
$exe = "$env:SystemRoot\System32\WindowsSandbox.exe"
if (-not (Test-Path $exe)) { throw 'Windows Sandbox 沒有開啟，見 docs\windows-sandbox.md' }
if (Get-Process WindowsSandbox*, WindowsSandboxRemoteSession -ErrorAction SilentlyContinue) { throw '已經有一個 Windows Sandbox 開著，一次只能開一個。' }

$results = "$Root\logs\vm\rehearsal-{0:yyyyMMdd-HHmmss}" -f (Get-Date)
New-Item -ItemType Directory -Force $results | Out-Null
$wsb = "$results\rehearsal.wsb"
$xml = @"
<Configuration>
  <vGPU>Disable</vGPU>
  <Networking>Disable</Networking>
  <MemoryInMB>8192</MemoryInMB>
  <MappedFolders>
    <MappedFolder><HostFolder>$Root\downloads\release</HostFolder><SandboxFolder>C:\rehearsal\release</SandboxFolder><ReadOnly>true</ReadOnly></MappedFolder>
    <MappedFolder><HostFolder>$update</HostFolder><SandboxFolder>C:\rehearsal\update</SandboxFolder><ReadOnly>true</ReadOnly></MappedFolder>
    <MappedFolder><HostFolder>$PSScriptRoot</HostFolder><SandboxFolder>C:\rehearsal\scripts</SandboxFolder><ReadOnly>true</ReadOnly></MappedFolder>
    <MappedFolder><HostFolder>$results</HostFolder><SandboxFolder>C:\rehearsal\results</SandboxFolder><ReadOnly>false</ReadOnly></MappedFolder>
  </MappedFolders>
  <LogonCommand><Command>powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\rehearsal\scripts\sandbox-rehearsal.ps1 -From $From -To $To</Command></LogonCommand>
</Configuration>
"@
[IO.File]::WriteAllText($wsb, $xml, (New-Object Text.UTF8Encoding($false)))
"Sandbox 彩排：v$From → v$To，結果在 $results"
Start-Process $exe -ArgumentList "`"$wsb`""
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
while ((Get-Date) -lt $deadline -and -not (Test-Path "$results\result.json")) { Start-Sleep -Seconds 10 }
if (-not (Test-Path "$results\result.json")) { throw "$TimeoutMinutes 分鐘內沒有結果，Sandbox 可能還開著；看 $results\transcript.log" }
$result = $null
for ($i = 0; $i -lt 10 -and -not $result; $i++) {
    try { $result = Get-Content "$results\result.json" -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Start-Sleep -Seconds 1 }
}
if (-not $result) { throw "讀不到 $results\result.json" }
foreach ($s in $result.steps.PSObject.Properties) { '{0,-4} {1,-22} {2,4}s  {3}' -f ($(if ($s.Value.ok) { 'OK' } else { 'NG' })), $s.Name, $s.Value.seconds, $s.Value.detail }
if (-not $result.ok) { throw "彩排失敗，見 $results" }
'彩排通過。'
