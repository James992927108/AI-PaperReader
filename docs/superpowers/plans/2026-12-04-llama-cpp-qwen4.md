# llama.cpp 單一推論引擎、預設 Qwen4 實作計畫

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** reader 改由一個 router 模式的 `llama-server` 提供 Qwen4 35B-A3B（預設）與 qwen3.5 9B，問答與逐頁翻譯都走它，拿掉 Ollama。

**Architecture:** Eatastar 啟動 `llama-server --models-preset config\llama-models.ini --models-max 1`（取代 `ollama serve`）。連線選單的模型名稱帶 `-nothink` 時由 `model-network.cjs` 去掉後綴並關閉思考，所以快速／思考共用同一個已載入的模型。逐頁翻譯每一批都帶上目前的本機模型名稱，pdf2zh 用 OpenAI 相容 service 呼叫同一個 server。

**Tech Stack:** Electron（`desktop\*.cjs`，`node --test` + tsx）、Python pdf2zh（`src\pdfmathtranslate`，安裝在 `apps\pdf2zh`）、llama.cpp b12973 prebuilt（CUDA 12）、PowerShell 5.1 腳本。

**Spec:** `docs\superpowers\specs\2026-12-04-llama-cpp-qwen4-design.md`

## Global Constraints

- host 維持 `http://127.0.0.1:11434`；`--models-max 1`。
- 模型名稱（router preset 段名）：`qwen4-35b-a3b`、`qwen3.5-9b`。快速版連線的模型名稱是 `<名稱>-nothink`。
- Qwen4 參數照 `D:\Anthony-Personal\qwen4-llm\start_qwen4.ps1`：mmap＋lazy、`per_layer_token_embd=CPU`、`-ngl 999`、`--n-cpu-moe 38`、`-fa on`、`--spec-type draft-mtp --spec-draft-n-max 2`、`-c 65536 -np 1 -b 2048 -ub 2048`、KV f16、`-cram 0`、`--no-repack`、temp 1.0／top-p 0.95／top-k 20／min-p 0。
- qwen3.5 參數沿用 Ollama 設定：`-ngl 999`、`-c 65536`、`-fa on`、KV `q8_0`、`-np 1`、`--mmproj`、temp 1／top-k 20／top-p 0.95／presence-penalty 1.5。
- 不改動 `D:\Anthony-Personal\qwen4-llm`；模型檔用 hard link。
- 不 commit、不打 tag、不發版（使用者要求時才 commit）；`build-eatastar.ps1 -Bump none`。
- 程式碼註解只寫「為什麼」，不寫歷史（專案 CLAUDE.md）。
- 任何快取／下載放在 `toolchain\`（先 `. .\scripts\build-env.ps1`）。

## Review Focus

1. 11434 上殘留舊的 Ollama（或其他非 llama-server 程式）：不能被當成 llama-server 沿用；要記 `local-llama-port-busy` 並讓 reader 照常開啟。→ Task 2 測試。
2. 已存設定裡有使用者自訂的本機連線（id 不是 `local-ollama-*`，但 baseURL 指向 11434、模型是 `qwen3.5:9b`）：不刪、不改。→ Task 3 測試。
3. 作用中的連線是雲端 API 時，翻譯仍要有模型可用（回退到預設 `qwen4-35b-a3b`），不能把雲端模型名稱送給 llama-server。→ Task 3 測試。
4. 換模型後已快取的譯文頁不會自動重翻（沿用快取）；這是預期行為，不改，寫在回報裡。
5. 一批翻譯進行中使用者切換模型：這批照原模型跑完，下一批才用新模型；router 換載期間不會兩個同時在 GPU（`--models-max 1` 保證）。→ Task 7 實機確認。

---

### Task 1: 引擎與模型檔就位

**Files:**
- Create（不進 git，`/apps/`、`/models/` 已忽略）：`apps\llama.cpp\*`、`models\gguf\*`
- Create：`config\llama.json`、`config\llama-models.ini`
- Delete：`config\ollama.json`

**Interfaces:**
- Produces：`config\llama.json` = `{"executable":"../apps/llama.cpp/llama-server.exe","modelsPreset":"llama-models.ini","logDir":"../logs","host":"http://127.0.0.1:11434","defaultModel":"qwen4-35b-a3b"}`（路徑相對於檔案本身）
- Produces：`config\llama-models.ini`，`version = 1`，`[*]` 放共用的 `fa = on`、`jinja = true`、`parallel = 1`；`[qwen4-35b-a3b]`、`[qwen3.5-9b]` 兩段，模型路徑寫相對於 ini 的 `../models/gguf/...`（若 router 不接受相對路徑，改由 Task 2 啟動時把 cwd 設成 `config\`；仍不行就寫絕對路徑並在回報說明）。

- [ ] **Step 1:** `robocopy D:\Anthony-Personal\qwen4-llm\llama.cpp apps\llama.cpp /E`
- [ ] **Step 2:** 建 `models\gguf\`，用 `New-Item -ItemType HardLink` 建立：
  - `Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf`、`-00002-of-00002.gguf` → `qwen4-llm\models\UD-Q4_K_M\` 同名檔
  - `qwen3.5-9b.gguf` → `models\ollama\blobs\sha256-02d45dc1cf451ba2475ac33b301c2dd8f985abe4c182ce04a1f2f5bf0260278d`
  - `qwen3.5-9b-mmproj.gguf` → `models\ollama\blobs\sha256-f836f08f921193f4d6b6a6952dba0a6fb116759d26a757bcb395d570d73976ca`
- [ ] **Step 3:** 寫 `config\llama.json`、`config\llama-models.ini`（參數照 Global Constraints），刪 `config\ollama.json`。
- [ ] **Step 4: 驗證** `apps\llama.cpp\llama-server.exe --models-preset config\llama-models.ini --models-max 1 --host 127.0.0.1 --port 8099`，`GET /models` 列出兩個 id；各送一句 `reasoning_effort:"none"` 的翻譯都回中文；換模型後 `/models` 只有一個 `loaded`；`nvidia-smi` 在卸載後回到約 0 MiB。結束 server。

### Task 2: `local-llama.cjs` 取代 `local-ollama.cjs`

**Files:**
- Rename：`src\eatastar\outputs\client\desktop\local-ollama.cjs` → `local-llama.cjs`；`tests\local-ollama.test.ts` → `tests\local-llama.test.ts`
- Modify：`desktop\main.cjs`、`desktop\page-translation.cjs:13`、`desktop\app-update.cjs:12`（改 require）、`scripts\build-desktop.mjs:49,136`（檔名）、`tests\desktop-package.test.ts`／`tests\desktop-startup.test.ts`（若有引用舊檔名）

**Interfaces:**
- Produces：`findConfig(startDir, levels = 3, name = 'llama.json')`、`findPortableDataDir`（不變）、`loadConfig(path) -> { executable, modelsPreset, logDir, host, defaultModel }`、`startLocalLlama({ startDir, log, spawnProcess, probe, request }) -> Promise<{ started, stop() }>`、`unloadModels(host, { request, timeoutMs }) -> Promise<number>`、`isLlamaServer(host) -> Promise<'llama' | 'other' | 'none'>`

- [ ] **Step 1: 改寫測試**（沿用 `local-ollama.test.ts` 的 fake spawn／probe 寫法）：
  - `loadConfig` 解析出 `modelsPreset` 絕對路徑與 `defaultModel`；非 loopback host、缺 executable、缺 `modelsPreset` 都 throw。
  - 沒有 server 時 spawn 的參數是 `['--models-preset', <preset>, '--models-max', '1', '--host', '127.0.0.1', '--port', '11434']`，log 檔名 `llama-<timestamp>.log`。
  - probe 回 `'llama'` → 不 spawn，記 `local-llama-reused`；`stop()` 呼叫 `unloadModels`。
  - probe 回 `'other'` → 不 spawn、不沿用，記 `local-llama-port-busy`，回傳 `{ started: false }`。
  - `unloadModels`：`GET /models` 回兩個模型、其中一個 `status.value === 'loaded'` → 只對它 `POST /models/unload` body `{"model": id}`，回傳 1。
  - `stop()` 在 win32 用 `taskkill /PID <pid> /T /F`。
- [ ] **Step 2:** `pnpm test -- tests/local-llama.test.ts`（或 `node --import tsx --test tests/local-llama.test.ts`），確認失敗。
- [ ] **Step 3:** 實作。`isLlamaServer`：`GET /health` 回 200 且 `GET /models` 有 `data` 陣列 → `'llama'`；有回應但不符 → `'other'`；連不上 → `'none'`。不再設定任何 `OLLAMA_*` 環境變數。
- [ ] **Step 4:** 跑該測試與全部測試（`node --import tsx --test tests/*.test.ts`）通過。

### Task 3: 連線預設、舊設定轉換、翻譯用模型、`-nothink` 後綴

**Files:**
- Modify：`desktop\profile-store.cjs`、`desktop\model-network.cjs`、`desktop\main.cjs:180-186`
- Test：`tests\profile-store.test.ts`、`tests\model-network.test.ts`

**Interfaces:**
- Consumes：Task 2 的 `loadConfig().host`、`.defaultModel`
- Produces：`localProfiles(host) -> snapshot`（取代 `localOllamaProfiles`）、`DEFAULT_LOCAL_PROFILES`、`migrateLocalProfiles(snapshot, host) -> snapshot`、`translationModel(snapshot, host, fallback) -> string`

- [ ] **Step 1: 測試**
  - `DEFAULT_LOCAL_PROFILES.activeProfileId === 'local-qwen4-fast'`；四個連線依序：`local-qwen4-fast`（`本機 · Qwen4 35B · 快速`，`qwen4-35b-a3b-nothink`，`imageInput: 'unsupported'`）、`local-qwen4-think`（`本機 · Qwen4 35B · 深度思考`，`qwen4-35b-a3b`，unsupported）、`local-qwen35-fast`（`本機 · qwen3.5 9B · 快速`，`qwen3.5-9b-nothink`，supported）、`local-qwen35-think`（`本機 · qwen3.5 9B · 深度思考`，`qwen3.5-9b`，supported）；`systemPrompt` 沿用現有的台灣用語 prompt；baseURL = host + `/v1`。
  - `migrateLocalProfiles`：輸入 `data\MarginChat\model-profiles.json` 現在的內容（兩個 `local-ollama-*`、active `local-ollama-fast`）加一個雲端連線 `{id:'deepseek', baseURL:'https://api.deepseek.com', ...}` 和一個自訂 `{id:'mine', baseURL:'http://127.0.0.1:11434/v1', model:'qwen3.5:9b'}` → 結果是四個新本機連線 + `deepseek` + `mine`（順序：新本機在前），active 變 `local-qwen4-fast`；active 原本是 `deepseek` 時保持 `deepseek`。沒有 `local-ollama-*` 時原樣回傳。
  - `translationModel`：active 是 `local-qwen35-fast` → `'qwen3.5-9b'`；active 是 `deepseek` → fallback；active 是 `mine`（本機 baseURL、模型 `qwen3.5:9b`）→ `'qwen3.5:9b'`；snapshot 為 null → fallback。
  - `model-network`：`{model:'qwen4-35b-a3b-nothink'}` 送到 `/v1/chat/completions` → body 的 model 變 `qwen4-35b-a3b` 且有 `reasoning_effort:'none'`；`{model:'qwen4-35b-a3b'}` 不變；非 JSON body 不變。
- [ ] **Step 2:** 跑這兩個測試檔，確認失敗。
- [ ] **Step 3:** 實作。`createProfileStore.load()` 讀到檔案後對結果套 `migrateLocalProfiles(result, host)`（host 由新參數 `localHost` 傳入；未傳時不轉換），只轉換在記憶體裡，使用者下次存檔才寫回。`model-network` 只去掉結尾的 `-nothink`。`main.cjs` 的 `localProfileDefaults` 改傳 `{ defaults: localProfiles(host), localHost: host }`。
- [ ] **Step 4:** 跑全部測試通過。

### Task 4: 逐頁翻譯帶模型名稱、pdf2zh 改 OpenAI 相容

**Files:**
- Modify：`desktop\page-translation.cjs`（`FIELDS` 拿掉 `model`；`createPageTranslation` 加 `getModel` 參數；送出時帶 `model`）、`desktop\main.cjs:188-211`（`createLocalPageTranslation`）、`config\pdf2zh.json`（刪 `model`）、`scripts\pdf2zh-worker.py`
- Test：`tests\page-translation.test.ts`、`scripts\tests\test_pdf2zh_worker.py`

**Interfaces:**
- Consumes：Task 3 的 `translationModel`，Task 2 的 `loadConfig`
- Produces：worker 訊息 `{ id, source, pages, output, model }`；`createPageTranslation({ ..., getModel = () => null })`

- [ ] **Step 1: 測試**
  - `page-translation.test.ts`：給 `getModel: () => 'qwen3.5-9b'`，第一批送出的訊息 `model === 'qwen3.5-9b'`；改成回傳 `'qwen4-35b-a3b'` 後下一批帶新名稱。`loadPdf2zhConfig` 在沒有 `model` 欄位時不 throw。
  - `test_pdf2zh_worker.py`：request 帶 `model` 時，傳給 translate 的 service 是 `openailiked:<model>`；`_valid` 拒絕缺 `model` 或非字串的 request。
- [ ] **Step 2:** `node --import tsx --test tests/page-translation.test.ts`、`apps\pdf2zh\Scripts\python.exe -m pytest scripts\tests\test_pdf2zh_worker.py`，確認失敗。
- [ ] **Step 3:** 實作。worker 的 `translate(...)` 多一個 `service` 參數，由 `Worker.handle` 從 request 組出來。`main.cjs`：worker 環境變數設 `OPENAILIKED_BASE_URL = host + '/v1'`、`OPENAILIKED_API_KEY = 'local'`，不再設 `OLLAMA_*`；`getModel = () => translationModel(profileStore.load(), host, defaultModel)`（把 `profileStore` 提到變數，`createAppServer` 共用同一個）。
- [ ] **Step 4:** 兩邊測試與全部測試通過。

### Task 5: pdf2zh 的 OpenAI translator 關閉思考

**Files:**
- Modify：`src\pdfmathtranslate\pdf2zh\translator.py`（`OpenAIlikedTranslator.do_translate`）
- Test：`src\pdfmathtranslate\test\test_translator.py`（若無則新增，只測這個行為）

- [ ] **Step 1: 測試** 用假的 `client.chat.completions.create` 抓參數：`extra_body == {"reasoning_effort": "none", "chat_template_kwargs": {"enable_thinking": False}}`。
- [ ] **Step 2:** `apps\pdf2zh\Scripts\python.exe -m pytest src\pdfmathtranslate\test\test_translator.py`，確認失敗。
- [ ] **Step 3:** 實作，只留在 working tree（不 commit；發版時再 commit 並 `export-patches.ps1`）。
- [ ] **Step 4:** `. .\scripts\build-env.ps1; uv pip install --python apps\pdf2zh\Scripts\python.exe --no-deps --reinstall .\src\pdfmathtranslate`；測試通過。

### Task 6: 腳本與文件

**Files:**
- Modify：`scripts\env.ps1`、`scripts\start.ps1`、`scripts\stop.ps1`、`scripts\translate.ps1`、`README.md`（元件表與 `config\` 說明）、`CLAUDE.md:23`（log 檔名改 `logs\llama-*.log`）、`TODO.md`

- [ ] **Step 1:** `env.ps1` 改讀 `config\llama.json`，提供 `Start-LlamaIfNeeded`（同樣用 `--models-preset … --models-max 1`）；`stop.ps1` 停 `llama-server`；`translate.ps1` 預設 `-Model qwen4-35b-a3b`，用 `openailiked:` service 並設 `OPENAILIKED_*`。
- [ ] **Step 2:** `TODO.md` 加：發版與安裝流程改用 llama.cpp（`setup.ps1`、`manifest.json`、`publish-release.ps1`、`pack-usb.ps1`、`pack-share.ps1`、`share-lib.ps1`、`check-network.ps1`、`cleanup.ps1`、`scripts\tests\test-scripts.ps1`、`docs\bootstrap.md`）；Qwen4 的 mmproj；`models\ollama` 清理。註明：在那之前不要跑 `update.cmd`／`setup.ps1`（會依 manifest 裝回 Ollama）。
- [ ] **Step 3:** `powershell -File scripts\tests\test-scripts.ps1` 結果與改動前相同（這些測試還在測 Ollama 的發版流程，不在本次範圍）。

### Task 7: 建置與實機驗證，通過後移除 `apps\ollama`

- [ ] **Step 1:** 若 Eatastar 開著先跑 `scripts\close-eatastar.ps1`；`. .\scripts\build-env.ps1; .\scripts\build-eatastar.ps1 -Bump none`。
- [ ] **Step 2: 實機**（每項記下結果）：
  1. 開 reader → `logs\llama-*.log` 有 router 啟動；`/models` 兩個模型。
  2. 預設連線是「Qwen4 35B · 快速」，問一題有中文回答、`nvidia-smi` 只有一個 llama-server 子程序。
  3. 切「深度思考」再問：router 沒重新載入（log 無新的 load）。
  4. 切 qwen3.5：Qwen4 卸載、qwen3.5 載入；看圖問答可用。
  5. 開 PDF 讓背景翻譯跑一批，譯文正常、`{v*}` 公式沒壞。
  6. 關 reader → VRAM 約 0 MiB、沒有殘留 `llama-server`。
- [ ] **Step 3:** 全部通過才刪 `apps\ollama`（`Remove-Item -Recurse -Force apps\ollama`）；有任何一項失敗就不刪，回報。
