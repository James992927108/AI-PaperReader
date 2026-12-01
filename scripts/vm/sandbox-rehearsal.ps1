# 在 Windows Sandbox 裡執行（由 run-sandbox-rehearsal.ps1 啟動）：模擬同事的電腦，從 USB 安裝舊版、
# 再用 USB 更新包更新，最後確認程式能在沒有開發工具的 Windows 上啟動。結果寫到 C:\rehearsal\results。
#   C:\rehearsal\release  唯讀：downloads\release（每一版的元件與 manifest）
#   C:\rehearsal\update   唯讀：USB 更新包（packages\）
#   C:\rehearsal\results  可寫：result.json、transcript.log、程式的 startup.log
param([string]$From = '', [string]$To = '')
$ErrorActionPreference = 'Stop'
$R = 'C:\rehearsal'
$Results = "$R\results"
Start-Transcript -Path "$Results\transcript.log" | Out-Null
$steps = [ordered]@{}
function Step([string]$name, [scriptblock]$body) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try { $detail = & $body; $steps[$name] = [ordered]@{ ok = $true; seconds = [int]$sw.Elapsed.TotalSeconds; detail = "$detail" } }
    catch { $steps[$name] = [ordered]@{ ok = $false; seconds = [int]$sw.Elapsed.TotalSeconds; detail = $_.Exception.Message }; throw }
    "[$name] ok $([int]$sw.Elapsed.TotalSeconds)s $detail"
}
$App = 'C:\Users\WDAGUtilityAccount\AI-PaperReader'
try {
    Step 'clean-machine' {
        $tools = 'node', 'git', 'uv', 'python', 'pnpm' | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue }
        if ($tools) { throw "Sandbox 裡竟然有開發工具：$($tools -join ', ')" }
        "沒有 node/git/uv/python/pnpm；$((Get-CimInstance Win32_OperatingSystem).Caption)"
    }
    Step "install-v$From" {
        # Like a colleague with the framework zip and a USB stick holding every component.
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $tmp = "$env:TEMP\framework"
        [IO.Compression.ZipFile]::ExtractToDirectory("$R\release\v$From\AI-PaperReader-v$From.zip", $tmp)
        Move-Item "$tmp\AI-PaperReader" $App
        & powershell -NoProfile -ExecutionPolicy Bypass -File "$App\scripts\setup.ps1" -Source "$R\release\v$From" -Manifest "$R\release\v$From\manifest.json" | Out-Host
        if ($LASTEXITCODE) { throw "setup.ps1 結束碼 $LASTEXITCODE" }
        $v = (Get-Content "$App\installed.json" -Raw | ConvertFrom-Json).version
        if ($v -ne $From) { throw "installed.json 是 $v" }
        "installed.json=$v"
    }
    Step 'user-data' {
        Add-Content "$App\config\terms.txt" "`r`nRehearsalTerm" -Encoding UTF8
        New-Item -ItemType Directory -Force "$App\data\MarginChat" | Out-Null
        Set-Content "$App\data\MarginChat\rehearsal-marker.txt" 'keep me'
        '加入自訂術語與 data 標記'
    }
    Step "usb-update-to-v$To" {
        Copy-Item "$R\update\packages" "$App\packages" -Recurse
        & powershell -NoProfile -ExecutionPolicy Bypass -File "$App\scripts\setup.ps1" -WaitForApp | Out-Host
        if ($LASTEXITCODE) { throw "update 結束碼 $LASTEXITCODE" }
        $installed = Get-Content "$App\installed.json" -Raw | ConvertFrom-Json
        if ($installed.version -ne $To) { throw "更新後 installed.json 是 $($installed.version)" }
        if (-not ((Get-Content "$App\config\terms.txt") -contains 'RehearsalTerm')) { throw '自訂術語不見了' }
        if (-not (Test-Path "$App\data\MarginChat\rehearsal-marker.txt")) { throw 'data 被動到了' }
        Remove-Item "$App\packages" -Recurse -Force
        "installed.json=$($installed.version)；術語與 data 保留"
    }
    Step 'app-starts' {
        # No GPU here: only check that the packaged app starts and its window loads without dev tools.
        $env:MARGIN_EXIT_ON_ERROR = '1'
        $p = Start-Process "$App\apps\eatastar\AI-Embedded-Paper-PDF-Reader.exe" -PassThru -RedirectStandardError "$Results\app-stderr.log"
        $log = "$App\data\MarginChat\logs\startup.log"
        $deadline = (Get-Date).AddSeconds(120)
        while ((Get-Date) -lt $deadline -and -not ((Test-Path $log) -and (Select-String -Path $log -Pattern '"page-ready"' -Quiet))) {
            if ($p.HasExited) { throw "程式結束了（$($p.ExitCode)），見 app-stderr.log" }
            Start-Sleep -Seconds 2
        }
        if (-not (Select-String -Path $log -Pattern '"page-ready"' -Quiet)) { throw '120 秒內沒有 page-ready' }
        $version = (Select-String -Path $log -Pattern '"main-entered"' | Select-Object -Last 1).Line
        Start-Sleep -Seconds 5
        Copy-Item $log "$Results\startup.log"
        Get-Process | Where-Object { $_.Path -like "$App\*" } | Stop-Process -Force
        "page-ready；$version"
    }
    $ok = $true
} catch {
    $ok = $false
    "失敗：$($_.Exception.Message)"
} finally {
    # Written beside and renamed, so the host never reads a half-written file.
    [IO.File]::WriteAllText("$Results\result.tmp", ([ordered]@{ ok = $ok; from = $From; to = $To; steps = $steps } | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($false)))
    Move-Item "$Results\result.tmp" "$Results\result.json" -Force
    Stop-Transcript | Out-Null
    shutdown.exe /s /t 5
}
