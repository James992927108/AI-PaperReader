# llama.cpp 發佈流程與翻譯量測實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans。由主 session 改檔，subagent 僅唯讀。

**Goal:** 依使用者 goal，先完成 llama.cpp 安裝／更新／打包，再實作翻譯量測與有依據的效能改善，不實際發布。

**Architecture:** 沿用 schemaVersion 1 元件安裝，主 manifest 僅 qwen3.5；Qwen4 使用獨立 manifest，明確選裝，不讓舊 setup 自動下載。設定以 llama.json 與 preset 為來源，portable 使用 11435。既有模型與使用者資料不刪除。

**Tech Stack:** PowerShell 5.1、Node.js／TypeScript、Python、llama.cpp router、pdf2zh。

**Spec:** 既有 `../specs/2026-12-04-llama-cpp-qwen4-design.md` 的單引擎限制；本計畫補上原設計未涵蓋的發佈範圍。預設模型以使用者最新 goal 的 qwen3.5 為準。

## Global Constraints

- 三個 repo 都在 main，不 commit／push／實際發布，不覆蓋原有未 commit 變更。
- Qwen4 獨立選裝，單模型載入；保留 data、terms、雲端連線與既有模型。
- 工具列僅記 TODO，已記錄。
- 使用者確認每週剩餘 94%；本機 usage JSON 與即時畫面不一致，暫不採信。剩餘 ≤79% 時交接停止。

## Review Focus

- 舊版 setup 處理新主 manifest 時不得安裝 Qwen4。
- 同 digest 換 target 必須真正安裝到新路徑，USB 更新不能漏檔。
- Qwen4 選裝不能覆寫主 manifest／app 版本，更新框架不能移除已啟用的模型。
- 預設未裝 Qwen4 時不能留下無法載入的模型設定；保留本機已裝模型。
- 安裝／打包不得刪個人資料；CUDA runtime 不可漏檔。

## Task 1：設定與安裝相容性

**Files:** scripts/share-lib.ps1、scripts/setup.ps1、scripts/tests/test-scripts.ps1、config/llama*.json／ini。

**Interfaces:** portable 設定產生函式，依 preset 篩選預設／選裝設定；setup `-WithQwen4` 明確選裝獨立 manifest，安裝記錄含 target。

- [ ] 寫測試：portable host／預設模型、預設只含 qwen3.5、Qwen4 選裝保留主 manifest、舊安裝同 digest 改 target、使用者資料不變。
- [ ] 執行測試確認失敗。
- [ ] 實作設定生成與 setup 相容性，使用小型假檔測試，不動開發安裝。
- [ ] 執行 `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/tests/test-scripts.ps1`，確認全過。

## Task 2：發版與 USB／完整包

**Files:** publish-release.ps1、pack-usb.ps1、pack-share.ps1、check-network.ps1、cleanup.ps1、config/manifest.json、tests。

**Interfaces:** 主 manifest 與 manifest-qwen4.json 分離；USB 依 digest、target、kind、strip 判斷差異。下載來源／SHA256／CUDA runtime 經核實後寫入，不捏造雜湊。

- [ ] 寫失敗測試：GGUF 元件、CUDA runtime、USB target 改變、Qwen4 不出現在主 manifest、llama log 清理。
- [ ] 實作生成流程、明確選裝旗標及說明；驗證新裝／舊更新／USB 小型 fixtures。
- [ ] 不跑 Upload，不打 tag；未建置的 framework／app 不偽稱已產出可發布 manifest。
- [ ] 同步 README、bootstrap、TODO，標明測試與尚待實機驗證範圍。

## Task 3：翻譯量測與效能

**Files:** pdfmathtranslate translator、pdf2zh-worker.py、Eatastar page-translation bridge／store／UI、相關測試。

**Interfaces:** 模型回應 timings 經 worker progress 傳回已花時間與 t/s；沒有 timings 時仍顯示耗時，不捏造速度或 ETA。

- [ ] 先讀現有 progress payload、測試與排程，寫 timings／缺少 timings／取消／重試的失敗測試。
- [ ] 實作量測、顯示與測試。
- [ ] 使用相同段落、單模型獨佔 GPU，比較 prompt／decode 時間；量測後才選優化，維持閱讀與聊天優先。
- [ ] 完成相關測試與可行的實測，唯讀審查 diff，回報未驗證事項，不發布。
