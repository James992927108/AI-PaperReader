# TODO

程式碼在 `src\eatastar\outputs\client`，worker 在 `scripts\pdf2zh-worker.py`。

## 待處理

- [ ] **譯文排版跑掉（目錄、條列頁）**：多行的目錄或條列在譯文裡被合併成一大段，編號項目擠在一起，項目符號（•、○、▪）散落在段落旁和下方，文字只用到頁面左半邊。原文頁正常，問題在 pdf2zh／babeldoc 的版面分析把一行行的清單當成同一個段落重排，不是 Eatastar 顯示的問題。方向：先確認 babeldoc 有沒有保留行結構或跳過清單／目錄的選項；沒有的話，偵測這類頁面時改為逐行翻譯，或該頁直接顯示原文並註明。需要一份公開、有目錄或條列的 PDF 當測試樣本（不要用公司文件）

## 待處理（v1.6.0 review 的 Minor，都不影響正常使用）

- [ ] **一定失敗的頁會在切換文件時重跑**：M2 改成每次開啟都清掉 failed；在兩篇論文間來回切換時，同一個壞頁每次都重翻一批。改成「每份文件每個 app session 只重試一次」，`store.recordFailure` 存的資料也才有用處 — `desktop/page-translation.cjs` `open()`
- [ ] **翻譯程式停掉後仍會重開**：`stopped` 之後，譯文模式＋背景翻譯關閉時的 `wanted` 頁不受限制，每翻一頁就再開一次 Python；應該只有按「重試」才繞過 — `pump()`
- [ ] **讀 index 與寫 index 撞在一起**：`readPage`／`prune` 不經過佇列，Windows 上 rename 覆蓋正在讀的 `index.json` 可能 EPERM，那批會被重翻；`writeIndex` 遇到 EPERM／EBUSY 短暫重試 — `page-translation-store.cjs`
- [ ] **檔案不見且不在目前範圍的頁顯示「排隊翻譯中」**：實際上不會排程，狀態文字不符 — M4 的後續
- [ ] **E2E 暫存資料夾不會清**：`src\eatastar\work\e2e\profile-*` 每次執行都累積；而且在開發機上，fixture 的譯文會寫進本機的 pdf2zh 翻譯快取（開發機設定沒有 `home`）— `e2e/app.ts`
- [ ] **E2E 第一項寫死批次 [0,1,2]**：批次大小一改就會壞，改成「包含第 1 頁」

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
