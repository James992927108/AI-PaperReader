# TODO

只留待辦、待觀察與最近完成的事；更早的紀錄看 `CHANGELOG.md` 與 git log。Eatastar 的 `src\`、`desktop\` 路徑以 `src\eatastar\outputs\client` 為根。

## 待辦（依優先序）

目前執行順序：先做第 2 項翻譯進度的耗時與 t/s 顯示；第 3 項安裝／發版遷移與第 1 項效能改善暫緩。

### P0：影響每天使用

1. [ ] **Qwen4 翻譯太慢**（已改成預設 qwen3.5、Qwen4 只做背景重翻，見「最近完成」；這項留給 Qwen4 本身加速）：實測一頁約 60–85 秒，qwen3.5 約 17 秒（慢 5 倍）。短行（作者、email）每段也要 2–3 秒，qwen3.5 只要 0.5 秒，表示每段都有固定成本，不只是生成速度慢
   - 先量：每段的 prompt 處理時間、生成 token 數、t/s（llama-server log 的 `print_timing`），分清楚時間花在哪
   - 可以試的方向（量完再選）：
     - 平行翻譯：`config\llama-models.ini` 的 Qwen4 開 `parallel = 2–4`、worker 的 `thread` 跟著調。MoE 的 experts 在 CPU 上，多段一起算通常比一段一段快；代價是每個 slot 分到的 context 變小，聊天的 64k 要另外處理
     - 不需要翻譯的段落（人名、email、純數字）不送模型
     - 翻譯專用較小的 context，換到更多 VRAM 放 experts（`n-cpu-moe` 調低）
     - 日常翻譯已改用 qwen3.5；Qwen4 背景重翻沿用現有排程，避免與閱讀、聊天爭用模型
2. [ ] **翻譯進度條顯示計時與速度（原始碼已完成，待試用版重建／實測）**：本批耗時每秒更新，顯示實際生成 t/s，滑鼠提示顯示 prompt t/s；速度為本批總 token 數除以模型總耗時，沒有有效 timings 就不顯示速度，不估 ETA。
   - 已接上 translator → worker `progress` → desktop → 進度條；新批次、取消與完成會重設。已通過相關測試與前端 build；桌面程式與 `apps\pdf2zh` 的 runtime 副本尚未更新，明天先接續部署與實測。
3. [ ] **llama.cpp＋Qwen4 試用收尾，改發版與安裝流程**（設計：`docs\superpowers\specs\2026-12-04-llama-cpp-qwen4-design.md`）
   - **在完成前不要跑 `update.cmd`／`setup.ps1`**：會依 manifest 把 Ollama 裝回 `apps\ollama`；也不要執行發版流程，`publish-release.ps1` 仍讀取已刪除的 `config\ollama.json`
   - 試用改動、部分安裝相容性修正與進度量測見 git 與 `docs\handoff\2026-12-04-llama-migration.md`；尚未發版，安裝／發版遷移仍未完成
   - 改用 llama.cpp：`setup.ps1`、`config\manifest.json`、`publish-release.ps1`、`pack-usb.ps1`、`pack-share.ps1`、`share-lib.ps1`（`Copy-OllamaModels`、`Get-PortableOllamaConfig`）、`check-network.ps1`、`cleanup.ps1`（`logs\llama-*.log`）、`scripts\tests\test-scripts.ps1`、`docs\bootstrap.md`、README「元件化安裝」段
   - 同事端：維持 qwen3.5 預設；啟用 Qwen4 前要檢查 32 GB RAM＋8 GB NVIDIA 的硬體需求

3a. [ ] **開檔自動策略：qwen3.5 先翻目錄＋第一章，接著 Qwen4 在背景重翻整份**（使用者 2026-12-04 提出，先記下）
   - 同時只能載入一個模型，所以不是兩個一起跑：qwen3.5 先把「前面目錄頁＋第一章」翻完（範圍用書籤或目錄頁連結找第一章結尾，找不到就取前 N 頁），之後自動把整份排進 Qwen4 重翻佇列；閱讀與聊天仍優先，規則沿用 `docs\superpowers\specs\2026-12-04-qwen4-upgrade-translation-design.md`
   - 要決定：預設開或關、是否每份文件都做（92 頁約一個半小時 GPU）、筆電用電池時要不要停

### P1：功能缺陷

4. [ ] **群組功能修正（v1.10.1 的 agy 審查）**：每項先寫會失敗的測試再修。三個 Critical 已修好並包進目前的試用 build（`src\eatastar` 的 `App.tsx`、`main-turn.ts` 等；修復狀態仍需逐項對照驗證）
   - 永久刪除的成員沒從 `group.members` 清掉，仍占 20 份上限（`addToGroup` 用原始陣列長度）
   - 群組改名：`Popover` 在 capture 階段的 `pointerdown` 就關閉，`onBlur` 存不到；Enter 沒檢查 `isComposing`（注音選字）
   - 並排看群組聊天時按「聊天」（`showChatOnly`），或關掉最後一個群組分頁，聊天會跳回單一文件對話
   - 跨文件檢索：「【檔名】第 n 頁」標頭與說明文字沒算進 24k 預算；十幾份中文文件時後面的文件分不到段落；目前頁的上限沒傳給 `take()`；混語頁的概覽截斷長度算錯
   - 群組會走全文模式時，仍先跑一次 `/api/rewrite-query`（用不到結果）
   - Minor：
     - 「備份當前對話」與 `undoDelete` 用的是 `active.id`，不是聊天中的群組
     - 「開啟群組所有檔案」分頁超過 20 個時，會擠掉目前分頁
     - `activeProfileId` 為 null 的本機 API 模式下，改寫一律被略過
     - `cleanKeywords` 把 `self-attention` 拆開
     - `neighbourTab` 在沒有目前分頁時會漏看最後一個分頁
     - `deleteChatTurns` 可能改掉群組名稱
     - 匯入驗證的群組錯誤字串沒有翻譯
     - 用鍵盤開群組選單時位置跑到 (0,0)
5. [ ] **書籤太少時，從「目錄頁」的連結補出目錄**：例如 `Oyster Concept Architecture v0.71.pdf` 只有 1 個書籤，但第 4–6 頁的 Table of Contents 有約 150 個頁內連結。內嵌目錄少於 2 項時，掃前 ~15 頁的 Link annotation（pdf.js `getAnnotations`，有 `dest` 的），用連結框內的文字（`getTextContent`）當標題，依「1.5.1.」這類編號決定層級，同一標題與頁碼只留一筆；改在 `src\adapters\pdf-navigation.ts` 的 `readPdfOutline`

### P2：之後再做

6. [ ] **同事電腦實機測一次**：等第 3 項完成後，`scripts\check-network.ps1`，再從 USB 安裝並按「說明 → 檢查更新」
7. [ ] **Qwen4 看圖**：下載 Qwen4 的 mmproj，Qwen4 連線改成支援圖片
8. [ ] **版本標示移到標題**：上方工具列對話名稱旁的「v1.10.1 · 上游 0.1.45」（`App.tsx` 的 `.version-badge`）移到標題
9. [ ] **清理**：`models\ollama`（qwen3.5 的 `.gguf` 是指向它 blob 的 hard link，刪掉不影響；本次未刪模型）
10. [ ] **整合最上方工具列、簡化版面**：考慮將目前分散的功能入口與操作整合到最上方工具列，減少版面佔用；先盤點要整合的內容與分組方式，再設計，不刪除既有功能。

## 待觀察

- [ ] **Qwen4 群組聊天第一次回答的等待時間**：帶 24k 檢索資料時，Qwen4 讀 prompt 約 180–390 t/s
- [ ] **重翻後留下的舊批次檔**：Qwen4 重翻後，原本 qwen3.5 的 `batch-*.pdf` 沒人引用但沒刪，要等「重新翻譯」或容量上限清掉；觀察佔用多少空間
- [ ] **換模型後的譯文**：已快取的譯文頁不會自動重翻，要按「重新翻譯」；看使用上是否需要提示
- [ ] **頁面停在空白框**：2026-12-04 開 `Oyster Concept Architecture v0.71.pdf`（92 頁、連續模式）時，第 7、8 頁只有虛線框沒有內容。要分清楚是還在算圖，還是算圖失敗或卡住；再發生時記下頁碼、縮放倍率、是否在翻譯檢視，以及 `data\MarginChat\logs\startup.log` 的最後幾行
- [ ] **背景翻譯偶爾沒有啟動**：無法重現。`data\MarginChat\logs\startup.log` 會記下原因（`page-translation-open-failed`／`-open-rejected`／`-unknown-document`／`-mode`，以及 `page-translation-waiting` 的 `busy`／`hidden`／`starting`／`stopped`／`gpu`），再發生時看這幾行
- [ ] **全新資料夾第一次啟動卡住**：POC 時發生一次（2.9 分鐘後 Electron 被關閉，log 有 Network service crashed），之後的全新資料夾與 Sandbox 彩排都沒有重現

## 最近完成

- 預設回到 qwen3.5；新增「用 Qwen4 重新翻譯：這一頁／整份文件」，背景排程、閱讀與聊天優先、聊天後閒置 60 秒才換模型，譯文標示「Qwen4 譯文」（設計：`docs\superpowers\specs\2026-12-04-qwen4-upgrade-translation-design.md`；試用，未發版）

- 推論引擎改用 llama.cpp（router 模式，同時只載入一個模型），模型預設與重翻策略見上一項；執行端移除 Ollama，安裝與發版流程仍待遷移（試用，未發版）
- 元件化安裝與更新：`setup.ps1`、`setup.cmd`／`update.cmd`、`publish-release.ps1`、`pack-share.ps1`、`pack-usb.ps1`；設計依據在 `docs\bootstrap.md`
- 「說明 → 檢查更新」（`desktop/app-update.cjs`）；v1.9.1 修正程式包漏檔並加測試；v1.9.2 自動測試時主程序錯誤直接結束、不跳對話框
- v1.9.3 第一次公開發布（repo public、GitHub Release 11 個元件都可匿名下載）；更新視窗看得到進度、出錯會停住，下載中斷可恢復，manifest 欄位檢查
- Windows Sandbox 彩排（`docs\windows-sandbox.md`）：v1.9.1 → v1.9.2、v1.9.2 → v1.9.3 全部通過
- USB 安裝顯示進度：`setup.ps1` 分段算 sha256 並顯示進度條（整體與目前檔案），每個元件檢查完就印出結果（已列入 v1.9.4，見 `CHANGELOG.md`）
- `cleanup.ps1`：build 與發布結束時自動刪掉舊的 build、打包、下載與 log
