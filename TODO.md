# TODO

程式碼在 `src\eatastar\outputs\client`，worker 在 `scripts\pdf2zh-worker.py`。

## 待觀察

- [ ] **背景翻譯偶爾沒有啟動**：搬移後的前兩次啟動，worker 完全沒被開起來，之後無法重現（11/30 的 `startup.log` 每次都正常啟動）。v1.8.0 補上原本看不到的路徑：開啟文件失敗或被拒（`page-translation-open-failed`／`-open-rejected`，例如 PDF 超過 150 MB）、文件沒開成功就換頁（`-unknown-document`）、這份文件是否開背景翻譯（`page-translation-open`、`-mode`；判斷為非英文的文件不會自動翻）。加上原有的 `page-translation-waiting`（`busy`／`hidden`／`starting`／`stopped`／`gpu`），再發生時看 `data\MarginChat\logs\startup.log` 就知道停在哪一步

## 已完成（v1.9.x）

- [x] **元件化安裝與更新**：`setup.ps1`（sha256 辨識；已安裝跳過 → USB `packages\` → 網路下載，可續傳、驗 hash、失敗保留舊版）、`setup.cmd`／`update.cmd`、`publish-release.ps1`、`pack-share.ps1`（用 setup.ps1 組完整資料夾）、`pack-usb.ps1`（只放有變動的元件）
- [x] **說明 → 檢查更新**：比對最新 Release 的 manifest，只列有變動的元件與大小，按「立即更新」交給 `update.cmd` — `desktop/app-update.cjs`
- [x] **v1.9.1**：v1.9.0 的程式包漏了 `app-update.cjs`（啟動就出錯）；加測試檢查 `main.cjs` 用到的每個模組都有打包
- [x] **v1.9.2**：自動測試時主程序錯誤直接結束並印出原因（`MARGIN_EXIT_ON_ERROR`），不再卡在對話框
- 驗證：client 單元 496/496；USB 從 v1.8.0 更新到 v1.9.0、再到 v1.9.1（只換 framework＋eatastar，terms.txt 與 data 保留）；pack-share 從零組出 v1.9.2，E2E 11/11
- [ ] **尚未上傳 Release、repo 仍是 private**：`publish-release.ps1 -Upload` 與改 public 等使用者確認；「說明 → 檢查更新」在那之前會顯示「無法檢查更新（GitHub 404）」
## 已完成（v1.8.0）

- [x] **Ctrl+F 搜尋全文**：開啟「文件導覽」的搜尋分頁並把游標放進搜尋框；有選取文字時直接帶入（電子書章節內也可以）。只搜原文，不搜譯文 — `useFindShortcut.ts`、`ReaderNavigation` 的 `findRequest`
- [x] **同一 session 失敗的頁不再重跑**：重開文件時保留這次 session 的失敗頁；前一次 session 的失敗頁仍會再試一次 — `page-translation.cjs` `open()`
- [x] **翻譯程式停掉後不再重開**：連續兩次當掉後，只有「重試」「重新翻譯」會再開 Python（一次點擊試一次）；重試成功就恢復自動翻譯 — `pump()`、`wantedPage`
- [x] **index 讀寫撞在一起**：讀 `index.json` 與 rename 遇到 EPERM／EBUSY／EACCES 時短暫重試（最多 5 次），失敗時清掉暫存檔 — `page-translation-store.cjs` `retryBusy`
- [x] **E2E 暫存資料夾**：每次執行先刪掉上次的 `profile-*`；fixture 的譯文寫到 `work\e2e\pdf2zh-cache`（`PDF2ZH_CACHE_DIR`，pdf2zh `cache.py`），不碰開發機的翻譯快取
- [x] **E2E 第一項不寫死批次**：改成「第一批包含第 1 頁」；順便修正譯文文字層的中文檢查（原本的 regex 對任何數字都成立）
- [x] **打包帶上術語表**：`pack-share.ps1` 把 `config\terms.txt` 放進程式包
- 以上各項：client 單元 490/490、pdf2zh cache＋converter 32/32、worker 12/12、腳本測試全過；重建部署後 E2E 11/11

## 已完成（v1.7.0）

- [x] **表格內容翻譯**：版面模型的 `table` 區塊逐格翻譯（換行或寬間隔分格），數字格不送翻譯；以實際表格 PDF 驗證各格對齊原位
- [x] **專業術語維持英文**：`pdf2zh\terms.py` 自動找縮寫、CamelCase、識別字、0x 數字，加上使用者術語表 `config\terms.txt`（改完下一批生效），在 prompt 明列保留；以實際 PDF 驗證 BMC、POST code、DXE 保留英文
- [x] **英文單字不被換行切斷**：pdf2zh 排版改成以單字為單位換行（原本「POST co／de」）
- [x] **對照模式捲動**：未翻好的頁先顯示原文＋「尚未翻譯」，翻好後自動補上；段落快取
- [x] **對照模式維持原排版**：原頁切成橫帶，每帶下方插入譯文；雙欄、圖旁段落、表格各欄的譯文留在原本的欄；以雙欄＋圖＋表的 PDF 實測
- [x] **「閱讀設定」與「翻譯」合併**：開著文件時最上排只留「閱讀設定」（含翻譯區）
- [x] **目錄、條列頁的譯文排版**：目錄（點線＋頁碼）、編號、`-`、項目符號（文字或畫出來的小圓點／小方塊）每一行各自成段；項目符號固定在原位；縮排的下一項不再黏在上一行後面 — `src\pdfmathtranslate\pdf2zh\converter.py`、`pdfinterp.py`
- [x] **目錄頁碼對齊右邊**：依譯文寬度重算點線數量
- [x] **「名詞 - 說明」定義清單重疊**：PDF 先畫說明、後畫粗體名詞時，依位置排回閱讀順序；落在版面區塊邊緣外的首尾字母併回同一行，不再變成單獨的一兩個字母
- [x] **手動重新翻譯**：閱讀設定的「重新翻譯：這一頁／整份文件」（整份要按兩次確認）；進行中的那批會取消且不存檔
- [x] **設定集中到最上排**：「原文｜譯文」「框選圖片」「閱讀設定」（電子書的「排版」）移到最上面那排；最上排在專注閱讀時也顯示（高度縮為 52px）
- [x] **聊天優先**：聊天回答一開始就取消正在跑的翻譯批次（pdf2zh 改成每段都檢查取消，約 4–5 秒內停下，剩下的是正在送給模型的那一段）；回答結束後接著翻，已翻好的段落在 pdf2zh 快取裡不會重翻
- [x] **GPU 閒置時自動往後翻**：目前頁起 5 頁翻完後，若 `nvidia-smi` 顯示 GPU 使用率低於 40%，繼續往後翻完整份文件；其他程式佔用 GPU 時背景批次暫停（使用者正在看的那一頁不受影響）；讀不到 GPU 使用率時維持原本只翻 5 頁
- [x] **翻譯進度條**：最上排顯示整份文件「譯文 23/92 頁」，以及正在翻的那一批「正在翻第 5–7 頁」和目前那頁的段落數；還沒翻好的譯文頁也顯示段落進度。pdf2zh worker 每翻完一段回報 `progress`
- [x] **不會排程的頁顯示「排隊翻譯中」**：改顯示「翻到這一頁時開始翻譯」；主程序回報實際會翻的頁（`queued`）
- [x] **版面切換改成三段式**：最上排 `[聊天｜並排｜閱讀]`，目前狀態反白；拿掉閱讀工具列的「顯示聊天／專注閱讀」與最上排的「閱讀模式」「展開文檔」；切換前先存閱讀位置
- [x] **譯文可以選取、複製**：譯文頁補上 pdf.js text layer（原本只有 canvas） — `TranslatedPage.tsx`
- [x] **翻譯進度改顯示百分比**：「譯文 100%」，頁數放在滑鼠提示
- [x] **聊天字體大小好調整**：輸入框下方 A−／A+，聊天區 Ctrl+滾輪；原本只在側欄「設定」裡
- [x] **譯文顯示模式「對照」「點譯」**：切換改成「原文｜譯文｜對照｜點譯」。pdf2zh 每頁回報段落（原文、譯文、位置）→ worker 另存 `batch-a-b.json` → 主程序 `readParagraphs` → 對照（每段原文下接譯文，頁框內捲動）與點譯（原文排版，點段落在下方浮出譯文，Esc 關閉）
  - 限制：舊譯文沒有段落檔，要「重新翻譯：這一頁」；頁面有 CropBox 位移時點譯位置可能偏移。A 頁面上下、B 左右對照不做
- [x] **重建前自動關 app**：`scripts\close-eatastar.ps1` 跳通知，10 秒沒回應就正常關閉（不強制結束）
- 以上各項：client 單元 478/478、pdf2zh converter 22/22、worker 12/12；重建部署後 E2E 10/10（翻譯 8、聊天字體、聊天）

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
