# 開啟 Windows Sandbox（拋棄式的乾淨 Windows），用來模擬同事的電腦測試安裝與更新。說明：docs\windows-sandbox.md
#
# 需要系統管理員權限，開啟後要重新開機。全程記錄到 logs\vm\enable-windows-sandbox-<時間>.log。
#
# 用法（在「以系統管理員身分執行」的 PowerShell 裡）：
#   powershell -ExecutionPolicy Bypass -File scripts\vm\enable-windows-sandbox.ps1          開啟
#   powershell -ExecutionPolicy Bypass -File scripts\vm\enable-windows-sandbox.ps1 -Check   只檢查，不改任何設定（不需管理員）
#   powershell -ExecutionPolicy Bypass -File scripts\vm\enable-windows-sandbox.ps1 -Disable 關閉（還原）
param([switch]$Check, [switch]$Disable)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$LogDir = Join-Path $Root 'logs\vm'
New-Item -ItemType Directory -Force $LogDir | Out-Null
$Log = Join-Path $LogDir ('enable-windows-sandbox-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
Start-Transcript -Path $Log | Out-Null
$Feature = 'Containers-DisposableClientVM'
$failed = $false
function Test-Item([string]$name, [bool]$ok, [string]$detail) {
    '{0,-4} {1}：{2}' -f ($(if ($ok) { 'OK' } else { 'NG' })), $name, $detail
    if (-not $ok) { $script:failed = $true }
}

try {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $freeGB = [math]::Round((Get-PSDrive C).Free / 1GB)

    '== 檢查條件'
    # Windows Sandbox: Pro, Enterprise or Education, build 18305 or later.
    # EditionID is not localised; the caption reads 企業版 on a Chinese Windows.
    $edition = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID
    Test-Item 'Windows 版本' ($edition -match 'Professional|Enterprise|Education') "$($os.Caption)（$edition）"
    Test-Item 'Windows build' ([int]$os.BuildNumber -ge 18305) $os.BuildNumber
    Test-Item '64 位元' ($os.OSArchitecture -match '64') $os.OSArchitecture
    # With a hypervisor already running (VBS, WSL2), the firmware flag reads false although virtualization is on.
    $virt = $cs.HypervisorPresent -or $cpu.VirtualizationFirmwareEnabled
    Test-Item 'CPU 虛擬化' $virt "HypervisorPresent=$($cs.HypervisorPresent) VirtualizationFirmwareEnabled=$($cpu.VirtualizationFirmwareEnabled)"
    Test-Item '記憶體' ($cs.TotalPhysicalMemory -ge 4GB) ('{0:N0} GB（最少 4 GB）' -f ($cs.TotalPhysicalMemory / 1GB))
    Test-Item 'C 槽空間' ($freeGB -ge 1) "$freeGB GB 可用"
    "     系統管理員權限：$admin"

    $state = $null
    if ($admin) {
        $state = (Get-WindowsOptionalFeature -Online -FeatureName $Feature).State
        "     $Feature 目前狀態：$state"
    } else {
        "     （沒有管理員權限，讀不到 $Feature 的狀態）"
    }
    "     WindowsSandbox.exe 存在：$(Test-Path "$env:SystemRoot\System32\WindowsSandbox.exe")"

    if ($Check) { ''; if ($failed) { '有條件不符，無法開啟 Windows Sandbox。' } else { '條件都符合。' }; return }
    if ($failed) { throw '有條件不符，無法開啟 Windows Sandbox（見上方 NG 項目）。' }
    if (-not $admin) { throw '需要系統管理員權限：在開始功能表的 PowerShell 按右鍵「以系統管理員身分執行」，再執行一次這個腳本。' }

    ''
    if ($Disable) {
        "== 關閉 $Feature"
        $result = Disable-WindowsOptionalFeature -Online -FeatureName $Feature -NoRestart
    } elseif ($state -eq 'Enabled') {
        '== 已經開啟，不需要變更。'
        $result = $null
    } else {
        "== 開啟 $Feature（含相依功能）"
        $result = Enable-WindowsOptionalFeature -Online -FeatureName $Feature -All -NoRestart
    }
    if ($result) {
        "     新狀態：$((Get-WindowsOptionalFeature -Online -FeatureName $Feature).State)；需要重開機：$($result.RestartNeeded)"
        if ($result.RestartNeeded) { '請存檔後重新開機，再執行 -Check 確認 WindowsSandbox.exe 已存在。' }
    }
} catch {
    "失敗：$($_.Exception.Message)"
    # Group Policy or device management can forbid optional features; that needs IT.
    if ($_.Exception.Message -match '0x800f0954|0x800f081f|policy|原則') { '可能被公司的群組原則或裝置管理擋住，需要請 IT 開啟。' }
    $global:LASTEXITCODE = 1
} finally {
    Stop-Transcript | Out-Null
    "記錄：$Log"
}
