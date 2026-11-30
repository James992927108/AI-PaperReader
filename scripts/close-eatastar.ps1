# 重建前關閉正在執行的 Eatastar。
#
# 先跳出通知；按「否」就取消（exit 1）。按「是」或 10 秒內沒有回應，就像按視窗的關閉鈕一樣
# 關閉（WM_CLOSE，經過 app 的存檔流程），不強制結束。30 秒後還沒關掉就 exit 2，交給使用者處理。
#
# 用法：powershell -ExecutionPolicy Bypass -File scripts\close-eatastar.ps1 [-TimeoutSeconds 10]
param([int]$TimeoutSeconds = 10, [int]$CloseWaitSeconds = 30)
$Root = Split-Path -Parent $PSScriptRoot
$running = { @(Get-Process | Where-Object { $_.Path -like "$Root\apps\eatastar*" }) }

if (-not (& $running)) { Write-Output 'Eatastar 沒有在執行。'; exit 0 }

# Yes/No + 警告圖示 + 最上層；回傳 6=是、7=否、-1=逾時。
$answer = (New-Object -ComObject WScript.Shell).Popup(
    "Eatastar 需要關閉才能重建。`n`n按「是」或 $TimeoutSeconds 秒內不回應：自動關閉（會正常存檔）。`n按「否」：取消這次重建。",
    $TimeoutSeconds, 'Eatastar 重建', 0x4 + 0x30 + 0x40000)
if ($answer -eq 7) { Write-Output '使用者取消，Eatastar 保持開啟。'; exit 1 }

foreach ($process in & $running) { if ($process.MainWindowHandle -ne 0) { [void]$process.CloseMainWindow() } }
$deadline = (Get-Date).AddSeconds($CloseWaitSeconds)
while ((& $running) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
if (& $running) { Write-Output "Eatastar 在 $CloseWaitSeconds 秒內沒有關閉（可能正在等存檔確認），請手動關閉。"; exit 2 }
Write-Output $(if ($answer -eq -1) { '沒有回應，已自動關閉 Eatastar。' } else { '已關閉 Eatastar。' })
exit 0
