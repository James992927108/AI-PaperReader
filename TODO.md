# TODO

## 滾動式頁面翻譯：延後處理的 Minor（v1.4.0 review，2026-11-27）

都不影響目前的正常使用。程式碼在 `src\eatastar\outputs\client`（worker 在上層 `scripts\pdf2zh-worker.py`）。

- [ ] **M1** app 結束清理之後，還可能再啟動一個 worker — `desktop/page-translation.cjs` `dispose()` 後沒有 `disposed` 旗標，`pump`／`ensureWorker` 應直接 return
- [ ] **M2** 某頁翻譯失敗後，重開 app 也不會再自動重翻 — `open()` 把存下的 `failed` 直接當 blocked；改成只顯示、不阻擋，或設有效期限
- [ ] **M3** 譯文的索引檔同時寫入時，可能會遺失一筆更新 — `desktop/page-translation-store.cjs` `update()` 是 read-modify-write，每個 hash 改用一條 promise chain 序列化
- [ ] **M4** 索引記錄已翻好、但檔案不見時，那一頁會一直顯示「翻譯中」 — `readPage` 回 null 時把該頁從 `done` 移除再重排
- [ ] **M5** 譯文頁在高倍率縮放下沒有限制畫布大小 — `src/components/TranslatedPage.tsx` 套用 `pdfBasePixelLimit`
- [ ] **M6** 譯文模式下「框選圖片」按鈕還能按 — `ReaderToolbar` 在譯文模式隱藏或停用
- [ ] **M7** 排隊中的頁，畫面顯示「翻譯中」而不是「排隊中」 — `DocumentReader.tsx` 譯文 view 依 `pageStatus` 顯示
- [ ] **M8** server 計數在極端錯誤下可能漏減，背景翻譯會一直停著 — `server/app.mjs` 的 `reportActivity(1)` 移進 `try`
- [ ] **M9** worker 遇到格式錯誤的請求時有很小的記憶體洩漏 — `scripts/pdf2zh-worker.py` invalid request 時也要 pop `_events`

## 測試架構

- [ ] 設計 Vitest（純函式）與 Playwright（Electron E2E）測試；E2E 用 `MARGIN_USER_DATA` 指定獨立資料夾，先補「原文｜譯文切換後停在同一頁」等只能實際操作驗證的行為
