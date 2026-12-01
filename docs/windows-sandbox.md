# Windows Sandbox 測試環境

用途：在乾淨的 Windows 裡模擬同事的電腦（沒有 Node、git、uv、Python，也沒有我們的設定），測試 `setup.cmd`／`update.cmd` 與「說明 → 檢查更新」。關掉 Sandbox 就全部還原，每次都是乾淨的。

## 需求

- Windows 10/11 Pro、Enterprise 或 Education，build 18305 以上，64 位元
- CPU 虛擬化已開啟（BIOS），記憶體 4 GB 以上
- **系統管理員權限**，開啟後要**重新開機**
- 沒有 GPU：Sandbox 裡的模型只能用 CPU 跑，聊天很慢；測安裝與更新不受影響

## 開啟步驟

1. 先檢查條件（不需管理員，不改任何設定）：
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\vm\enable-windows-sandbox.ps1 -Check
   ```
2. 開始功能表搜尋 PowerShell → 右鍵「以系統管理員身分執行」，切到專案資料夾後執行：
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\vm\enable-windows-sandbox.ps1
   ```
   會開啟 Windows 選用功能 `Containers-DisposableClientVM`（含相依功能），不會自動重開機。
3. 重新開機，再執行一次 `-Check`，確認「WindowsSandbox.exe 存在：True」。

每次執行都記錄到 `logs\vm\enable-windows-sandbox-<時間>.log`。要還原：用管理員執行同一個腳本加 `-Disable`，再重開機。

## 常見問題

- 錯誤 `0x800f0954`、`0x800f081f`，或提到原則（policy）：公司的群組原則或裝置管理擋住了，需要請 IT 開啟。
- 「CPU 虛擬化」顯示 NG：到 BIOS 開啟 Intel VT-x／AMD-V。

## 紀錄

| 日期 | 電腦 | 結果 |
|---|---|---|
| 2026-12-01 | 作者的公司筆電（Windows 11 Enterprise build 26200，32 GB） | `-Check` 條件符合；管理員執行後 `Containers-DisposableClientVM` 由 Disabled 改為 Enabled，需重開機 |
