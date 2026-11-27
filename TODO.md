# TODO

依優先順序排列。程式碼在 `src\eatastar\outputs\client`，worker 在 `scripts\pdf2zh-worker.py`。

## 1. 打包分享給同事

目標：同事（筆電大多有 NVIDIA GPU）解壓縮就能用，不用安裝、不用設定。整包約 12 GB（`apps` 約 3.4 GB，不含 `eatastar-prev`；`models` 9.2 GB，已量化，壓縮後幾乎不會變小）。

- [ ] **待決定**：同事要不要跟著更新？要的話拆成「程式包（常更新）」和「模型包（幾乎不變）」，否則做成一包
- [ ] **換路徑會壞**：搬到 `D:\Anthony-Personal` 時實際踩到的，打包前都要改成跟著資料夾走
  - `apps\pdf2zh\pyvenv.cfg` 的 `home` 是絕對路徑
  - `toolchain\uv-python\cpython-3.12-windows-x86_64-none` 是指向絕對路徑的 junction
  - venv 的 `python.exe`、`pdf2zh.exe` 是 uv trampoline，內含絕對路徑（搬完要 `uv venv --allow-existing` 和重裝 pdf2zh）
- [ ] **資料寫在包內**：同事那邊沒有 junction，改成啟動時讓 Eatastar／pdf2zh 把資料寫進解壓縮後的資料夾
- [ ] **VRAM 不夠會載入失敗**：分享版的 9B 模型拿掉 `num_gpu 99`，交給 Ollama 自動分配
- [ ] **不帶個人資料**：排除 `data\`、`logs\`、`papers\`、`downloads\`、`toolchain\`（只留執行要用的 Python）、`src\`、`apps\eatastar-prev`
- [ ] 做成可重跑的 script（例如 `scripts\pack-share.ps1`）

## 2. 測試架構

- [ ] 設計 Vitest（純函式）與 Playwright（Electron E2E）測試；E2E 用 `MARGIN_USER_DATA` 指定獨立資料夾
- [ ] 先補只能實際操作驗證的行為：原文｜譯文切換後停在同一頁、譯文連續捲動時頁碼跟著走、背景翻譯關掉後不再開新批次

## 3. 待觀察

- [ ] **背景翻譯偶爾沒有啟動**：搬移後的前兩次啟動，worker 完全沒被開起來（沒有 python 程序、log 沒有錯誤），之後 3 次啟動都正常，無法重現。再發生時記下：當下有沒有在聊天、視窗狀態、`data\MarginChat\logs\startup.log` 最後幾行。可能和 M8 有關

## 4. 頁面翻譯 Minor（v1.4.0 review）

都不影響目前的正常使用。

使用者看得到的：
- [ ] **M2** 某頁翻譯失敗後，重開 app 也不會再自動重翻 — `open()` 把存下的 `failed` 直接當 blocked；改成只顯示、不阻擋，或設有效期限
- [ ] **M4** 索引記錄已翻好、但檔案不見時，那一頁一直空白 — `readPage` 回 null 時把該頁從 `done` 移除再重排
- [ ] **M5** 譯文頁在高倍率縮放下沒有限制畫布大小 — `TranslatedPage.tsx` 套用 `pdfBasePixelLimit`
- [ ] **M6** 譯文模式下「框選圖片」按鈕還能按 — `ReaderToolbar` 在譯文模式隱藏或停用
- [ ] **M8** server 計數在極端錯誤下可能漏減，背景翻譯會一直停著 — `server/app.mjs` 的 `reportActivity(1)` 移進 `try`

內部的：
- [ ] **M1** app 結束清理之後，還可能再啟動一個 worker — `page-translation.cjs` 加 `disposed` 旗標
- [ ] **M3** 譯文索引檔同時寫入時可能遺失一筆更新 — `page-translation-store.cjs` 的 `update()` 每個 hash 用一條 promise chain 序列化
- [ ] **M9** worker 遇到格式錯誤的請求時有很小的記憶體洩漏 — invalid request 時也要 pop `_events`

## 5. 整理

- [ ] 依 `CLAUDE.md` 的註解規則，精簡既有程式碼裡帶歷史說明的 `Local patch:` 註解（改了要重新 build、匯出 patch）

## 已完成

- [x] **M7** 排隊中的頁顯示「翻譯中」— v1.5.0 譯文頁框依狀態顯示「排隊翻譯中／正在翻譯這一頁／翻譯失敗」
