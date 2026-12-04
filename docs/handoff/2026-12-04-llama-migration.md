# 交接：翻譯進度量測與 llama.cpp 遷移

更新：2026-12-04。使用者下班前要求保存並推到 git，明天接續；goal 已清除。

## 目標與最新決定

- **先做翻譯進度的耗時與 t/s**；安裝／發版遷移與 Qwen4 效能優化暫緩。
- 原始目標仍保留：安裝／更新／USB／發版流程遷移 llama.cpp，預設 qwen3.5、Qwen4 獨立選裝，保留使用者資料與既有模型，不實際發布。
- 最上方工具列整合只記 TODO，本次不實作。
- 三個 repo 只用 main。上游 repo 不 push，匯出 patch 由主 repo 保存。此次使用者明確要求 commit／push 目前進度，屬 checkpoint，不代表全項完成或發版。
- 額度門檻與來源判斷統一看 my-agent-configs 的全域 `claude/CLAUDE.md`，不要再照舊 JSON 誤停。

## 已完成與驗證

### 翻譯進度（原始碼完成，尚未部署桌面版）

- `OpenAIlikedTranslator` 回報 llama-server timings；streaming 只取最後一份 timings，callback 失敗不影響譯文。
- `high_level.py` 將 `translation_metrics` 接到 translator。
- `scripts/pdf2zh-worker.py` 依本批總 token 數／模型總耗時，計算生成與 prompt t/s；缺少或無效 timings 不顯示速度，新批次重設。
- desktop 傳送本批開始時間及有效速度；renderer 每秒更新耗時，顯示生成 t/s，滑鼠提示顯示 prompt t/s。不估 ETA，不把排版與等待混入模型 t/s。
- UI 沿用既有進度列，下方加一行量測，不做工具列重設計。
- 修正既有 Ollama 測試漏掉 `think=False`，以及 kernel 測試寫死 POSIX 路徑的 Windows 失敗；沒有變更這兩項既有執行行為。

本次實際驗證：

- worker unittest：16 通過。
- Eatastar 全套 `npm test`：564 通過。
- Eatastar `npm run build`：TypeScript 與 Vite build 通過。
- pdf2zh 全套 pytest：122 通過、6 skipped、5 warnings，另 32 subtests 通過。
- **未做桌面 app 實測、未重建／部署 Electron、未更新 apps/pdf2zh runtime、未跑實際模型翻譯量測。**

### 額度資料來源（my-agent-configs）

- 根因不是 statusline 畫面不同步：本 session 使用 Codex 的快取，但舊 `usage-limits.json` 是原生 Claude payload，混用了 provider。
- 修正兩支 renderer 共用來源並匯出帶 source／model／state／資料時間的摘要；`statusline-quota.js --snapshot` 依當前 route 讀取，Codex 不信任其他 session 寫的全域摘要。
- 舊資料、無效資料、reset 到期或來源不符回 unknown；快取年齡不因 render 被重設。全域規則與 handoff skill 已同步來源引用。
- 相關測試：131 通過，含 home guard。
- 曾跑設定 repo 完整套件：837 tests，830 通過、7 skipped、0 測試失敗；但真實 home guard 偵測到活動中的 statusline 快取在測試期間改變，因此整體 exit 1。後來針對相關測試的 home guard 通過；**不能宣稱完整套件最終 exit 0**。
- `agy/settings.template.json` 是此任務之前已有的修改，不帶進本次 commit。

## 進行中

- 根 repo 的 `setup.ps1`、`share-lib.ps1`、`test-scripts.ps1` 有**未完成的安裝相容性實作**：portable llama 設定、preset 篩選、元件 target／kind／strip 變更偵測、安裝記錄。
- 安裝測試先跑過 RED（四項預期失敗），實作後尚未重跑 PowerShell suite，不能標為完成。
- `config/manifest.json` 仍是已發布的 Ollama 元件索引；`publish-release.ps1` 仍讀已刪的 `config/ollama.json`。**不要跑 setup／update／publish。**
- 規格、計畫：`docs/superpowers/plans/2026-12-04-llama-distribution.md`，既有 llama.cpp 與背景重翻設計仍保留。不要把舊試用設計中的「預設 Qwen4」當成最新需求。
- 本 session 開始前已有大量群組／llama／重翻變更；此次一併 checkpoint，詳細看 git diff／log 與匯出的 patches，不代表逐項功能已實機驗證。

## 明天第一步

1. 確認三個 repo 與 my-agent-configs 的 git 狀態、遠端同步與額度來源；先讀 TODO 第 2 項，不重做已實作部分。
2. **更新本機 pdf2zh runtime，再重建桌面試用版與實測進度顯示。** `apps/pdf2zh/Lib/site-packages/pdf2zh` 目前是已安裝的副本，不會隨 src 原始碼更新；直接用該 Python 跑測試會誤測舊程式。測原始碼需明確加入 repo 路徑，部署時也須同步 runtime。
3. 重建前遵守既有關閉 app 通知流程（`scripts/close-eatastar.ps1`），不要直接 taskkill 導致資料未存；僅 `build-eatastar.ps1 -Bump none`，不改版、不打 tag、不發布。此次尚未執行這兩支腳本。
4. 實測 qwen3.5／Qwen4：長段落等待期間耗時仍每秒更新、第一個回應前不虛構 t/s、切文件／取消／換批次不沿用舊速度、窄視窗布局正常。確認後再將 TODO 第 2 項勾完成。
5. 再回到安裝遷移，最後才做效能量測與優化，不先盲改 parallel／context。

## 測試環境與安全注意

- 測試產物：`CLAUDE_CODE_TMPDIR` 下 `translation-progress/`；這台為 `D:/claude-tmp/translation-progress/`。pytest 及其依賴只裝於該任務的 `test-deps/`，沒裝進產品 runtime；cache、home、TEMP 也隔離於任務目錄。
- pytest 執行使用 venv Python `-I`，明確將 repo 與任務 test-deps 加到 sys.path。對應 logs：worker-green.log、eatastar-suite.log、build.log、pdf2zh-final.log、config-final.log。
- Symantec 曾對兩個 powershell.exe 顯示 SONAR／Access Denied。尚未取得完整偵測名稱與命令，**不能認定誤判**。使用者說先不用處理、已關視窗；沒有停用防毒、加入排除或規避偵測。此後沒有重跑被攔截的 PowerShell 安裝測試。明天若再被攔截，停止並確認原因，不換殼重試。
- agy 盤點報告仍在任務暫存：`todo-audit/result.out`、`todo-migration/result.out`，只供輔助，須核實後採用。
