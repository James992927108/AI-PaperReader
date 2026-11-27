# TODO

程式碼在 `src\eatastar\outputs\client`，worker 在 `scripts\pdf2zh-worker.py`。

## 待處理

（目前沒有。新的問題請照優先順序加在這裡。）

## 待觀察

- [ ] **背景翻譯偶爾沒有啟動**：搬移後的前兩次啟動，worker 完全沒被開起來，之後無法重現。v1.6.0 起 `data\MarginChat\logs\startup.log` 會記下原因（`page-translation-waiting` 的 `busy`／`hidden`／`starting`／`stopped`，以及 worker 啟動、就緒、結束的時間）；再發生時看這幾行就知道卡在哪裡

## 已完成（v1.6.0）

- [x] **打包分享給同事**：`scripts\pack-share.ps1` 產生 program 與 models 兩個 zip（README「打包分享給同事」）
  - 不帶個人資料，打包後自動掃描作者帳號、公司與本機路徑字樣
  - Python 改用獨立執行環境，換路徑也能用；資料寫在解壓後的 `data\`，不靠 junction
  - 9B 模型拿掉 `num_gpu 99`
- [x] **測試架構**：純函式維持 node:test；新增 Playwright Electron E2E（`pnpm e2e`），7 個情境
- [x] **M1** dispose 後不再啟動 worker
- [x] **M2** 前一次失敗的頁，重開後會再試
- [x] **M3** 譯文索引檔的更新依文件排隊，不再遺失或在 Windows 上 EPERM
- [x] **M4** 譯文檔不見時重新翻譯，不會一直空白
- [x] **M5** 譯文頁的畫布套用和原文頁相同的像素上限
- [x] **M6** 譯文模式不能框選圖片（按鈕與 Ctrl+Alt+A）
- [x] **M7** 排隊中的頁顯示「排隊翻譯中」（v1.5.0）
- [x] **M8** 聊天回應無法開始時，計數不會漏減而讓背景翻譯一直暫停
- [x] **M9** worker 拒絕格式錯誤的請求時，不留下取消事件
- [x] 依 `CLAUDE.md` 精簡程式碼裡帶歷史說明的「Local patch:」註解
- [x] 背景翻譯診斷 log（見「待觀察」）
