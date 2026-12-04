# 推論引擎改用 llama.cpp、預設 Qwen4：設計

日期：2026-12-04　狀態：已確認　範圍：試用版（只在這台跑，`build-eatastar.ps1 -Bump none`，不發版）

## 目的

翻譯比較（Attention 論文 1–3 頁，各自獨佔 GPU）顯示 Qwen4 35B-A3B 的譯文明顯比 qwen3.5 9B 好：語意更準、台灣用語正確、公式佔位符沒壞；代價是慢約 5 倍（252 秒 vs 52 秒）。使用者決定 reader 預設改用 Qwen4，並且：

1. 系統只留一套推論引擎（現在是 reader 的 Ollama ＋ 使用者自己跑 Qwen4 的 llama.cpp `llama-server` 兩套）。
2. 在 reader 裡可以切換 Qwen4 與 qwen3.5。
3. 同一時間只會載入一個模型。
4. 先做一版在這台試用。

## 目標

- reader 開啟時自動啟動一個 `llama-server`（router 模式，`--models-max 1`），登記 Qwen4 與 qwen3.5；關閉時停止，釋放 VRAM。
- 預設連線是 Qwen4；連線選單有四個：Qwen4 快速／思考、qwen3.5 快速／思考。快速與思考是同一個模型，只差請求帶不帶 `reasoning_effort: none`，切換不重新載入。
- 逐頁翻譯（pdf2zh）用目前選的本機模型；選的是雲端 API 時，翻譯用預設的 Qwen4。
- Qwen4 沿用使用者調好的參數（`start_qwen4.ps1`）：`--n-cpu-moe 38`、MTP 預測解碼、`-ub 2048`、mmap、ctx 65536。
- 已存的連線設定（`data\MarginChat\model-profiles.json` 裡的 `local-ollama-*`）自動換成新的本機連線，使用者自己加的雲端連線保留。

## 非目標（這一版不做）

- 發版與給同事的安裝流程：`setup.ps1`、`manifest.json`、`publish-release.ps1`、`pack-usb.ps1`、`pack-share.ps1`、`check-network.ps1`、`cleanup.ps1`。試用通過後另外處理，列入 `TODO.md`。
- 刪除 `models\ollama`：qwen3.5 的 `.gguf` 是指向它 blob 的 hard link，留著不影響；之後跟發版流程一起清。`apps\ollama` 則在驗證全部通過後刪除（使用者決定）。
- Qwen4 的看圖能力：使用者下載的檔案沒有 projector（mmproj），Qwen4 連線先標成不支援圖片；qwen3.5 保留圖片輸入。
- 調整聊天的 context 預算（檢索 24k、全文 40k）。

## 不能發生的事

- 兩個模型同時佔 GPU。
- 使用者自己加的雲端連線或 API key 被覆寫或刪掉。
- 改動使用者的 `D:\Anthony-Personal\qwen4-llm`（模型檔用 hard link 引用，不搬、不改）。
- reader 因為 `llama-server` 起不來而打不開（維持現在「起不來就記 log、reader 照開」的行為）。

## 限制

- 機器：RTX PRO 2000 Blackwell 8 GB VRAM、RAM 32 GB、沒有管理員權限。
- llama.cpp 用使用者已下載的官方 prebuilt（b12973，CUDA 12）。全域規則偏好自己編譯，但 CUDA 版需要 CUDA Toolkit 與 VS Build Tools，都要管理員權限，這台裝不了，屬於規則允許的例外。
- Qwen4 讀長 prompt 約 180–390 token/s（實測），群組聊天帶 24k 檢索資料時第一次回答要等一分鐘以上；之後靠 prompt cache 會快很多。試用期間觀察，不先改預算。
- `src\eatastar` 目前有尚未 commit 的群組修正（`App.tsx`、`app.mjs` 等）；這次改的是 `desktop\*.cjs`，不碰那些檔案，但試用 build 會一起包進去。

## 方案比較（已選 A）

| | A. 只用 llama.cpp（router 模式） | B. 只用 Ollama（升級到 0.40.21） | C. 兩套並存 |
|---|---|---|---|
| Qwen4 速度 | 沿用已調好的 `--n-cpu-moe`＋MTP，約 40 t/s | 沒有 `--n-cpu-moe` 與 MTP，自動配置記憶體；36 GB 權重在這台大概載不起來 | 同 A |
| 一套引擎 | 是 | 是 | 否（違反需求） |
| 改動量 | 生命週期、連線預設、pdf2zh 呼叫方式都要改 | 小 | 最小 |
| qwen3.5 | Ollama blob 本身是 GGUF，hard link 過來直接用 | 不變 | 不變 |

選 A：B 跑不動 Qwen4，C 不符合「只留一套」。

## 設計

### 檔案配置

- `apps\llama.cpp\`：llama.cpp prebuilt 的檔案（從 `qwen4-llm\llama.cpp` 複製，約 1 GB）。
- `models\gguf\`：hard link，不佔額外空間。
  - Qwen4：`qwen4-llm\models\UD-Q4_K_M\` 的兩個分割檔。
  - qwen3.5 9B：`models\ollama\blobs\` 裡對應的 model 與 projector blob，以副檔名 `.gguf` 連出來。
- `config\llama.json`：取代 `config\ollama.json`（單一來源；`ollama.json` 刪掉）。內容：執行檔、log 目錄、host（`http://127.0.0.1:11434`，維持同一個埠，避免改動 pdf2zh 與既有設定的位址以外的東西）、preset 檔路徑、預設模型名稱。
- `config\llama-models.ini`：router 的 model preset，每個模型一段（模型檔、`--mmproj`、`-ngl`、`--n-cpu-moe`、`--spec-type`、`-c`、`-ub` 等）。改參數只改這個檔。

### reader（`src\eatastar\outputs\client\desktop`）

- `local-ollama.cjs` 改成 `local-llama.cjs`：找 `config\llama.json`、啟動 `llama-server --models-preset … --models-max 1`、已有 server 在跑就沿用（用 llama-server 才有的回應判斷，殘留的 Ollama 佔著埠時記 log 而不是誤用）、關閉時結束整個 process tree。`unloadModels` 改用 router 的卸載 API。
- `profile-store.cjs`：新的本機預設連線（四個，預設 Qwen4 快速）。載入已存設定時，把 `local-ollama-*` 換成新的本機連線；作用中的連線若是舊的本機連線，改成 Qwen4 快速。
- `model-network.cjs`：沿用現有 hook——模型名稱帶 `-nothink` 後綴時，送出前去掉後綴並加上 `reasoning_effort: 'none'`，router 看到的永遠是同一個模型名稱，不會重新載入。
- `page-translation.cjs`／`main.cjs`：開始一批翻譯前，把目前的本機模型名稱交給 worker；模型變了就重開 worker。

### pdf2zh

- `scripts\pdf2zh-worker.py` 改用 OpenAI 相容的 service（`openailiked`），位址與模型由 reader 傳入。
- `src\pdfmathtranslate` 的 OpenAI translator 加一個 patch：請求帶 `reasoning_effort: none` 與 `chat_template_kwargs.enable_thinking=false`（比較測試時已用 proxy 驗證過這個組合，Qwen4 與 qwen3.5 都不會思考）。

### 腳本

- `env.ps1`、`start.ps1`、`stop.ps1`、`translate.ps1` 改讀 `config\llama.json`、停 `llama-server`。

## 驗證

- 單元測試：`local-llama`、`profile-store`（含舊設定轉換）、`model-network`、`page-translation` 的模型傳遞；改完跑全部測試。
- 實機：開 reader → `nvidia-smi` 看只有一個 `llama-server`；Qwen4 問答、看思考／快速切換不重新載入；切到 qwen3.5 時 Qwen4 被卸載；開一份 PDF 讓背景翻譯跑一批；關 reader 後 VRAM 歸零。

## 留給實作決定

- router 的卸載與查詢 API 的實際路徑（以 b12973 的 `--help` 與 server README 為準）。
- worker 換模型時用重開 process 還是傳參數，以改動最小為準。
