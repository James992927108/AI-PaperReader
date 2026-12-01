# TODO

只留待辦、待觀察與最近完成的事；更早的紀錄看 `CHANGELOG.md` 與 git log。

## 待辦

- [ ] **USB 安裝時顯示進度**：`setup.ps1` 先算完所有元件的 sha256 才印出計畫，11 GB 要好幾分鐘沒有畫面，看起來像當掉
- [ ] **同事電腦實機測一次**：`scripts\check-network.ps1`，再從 USB 安裝並按「說明 → 檢查更新」

## 待觀察

- [ ] **背景翻譯偶爾沒有啟動**：無法重現。`data\MarginChat\logs\startup.log` 會記下原因（`page-translation-open-failed`／`-open-rejected`／`-unknown-document`／`-mode`，以及 `page-translation-waiting` 的 `busy`／`hidden`／`starting`／`stopped`／`gpu`），再發生時看這幾行
- [ ] **全新資料夾第一次啟動卡住**：POC 時發生一次（2.9 分鐘後 Electron 被關閉，log 有 Network service crashed），之後的全新資料夾與 Sandbox 彩排都沒有重現

## 最近完成（v1.9.x）

- 元件化安裝與更新：`setup.ps1`、`setup.cmd`／`update.cmd`、`publish-release.ps1`、`pack-share.ps1`、`pack-usb.ps1`；設計依據在 `docs\bootstrap.md`
- 「說明 → 檢查更新」（`desktop/app-update.cjs`）；v1.9.1 修正程式包漏檔並加測試；v1.9.2 自動測試時主程序錯誤直接結束、不跳對話框
- v1.9.3 第一次公開發布（repo public、GitHub Release 11 個元件都可匿名下載）；更新視窗看得到進度、出錯會停住，下載中斷可恢復，manifest 欄位檢查
- Windows Sandbox 彩排（`docs\windows-sandbox.md`）：v1.9.1 → v1.9.2、v1.9.2 → v1.9.3 全部通過
- `cleanup.ps1`：build 與發布結束時自動刪掉舊的 build、打包、下載與 log
