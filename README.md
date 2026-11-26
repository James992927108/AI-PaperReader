# AI-PaperReader（本機論文閱讀環境）

所有程式、模型、資料都在這個資料夾；文件內容不會離開這台電腦。

## 日常使用

| 要做什麼 | 怎麼做 |
|---|---|
| 讀論文、問問題 | 雙擊 `start.cmd`（或直接開 `apps\eatastar-0.1.45\AI-Embedded-Paper-PDF-Reader.exe`）。Eatastar 會自己在背景啟動 Ollama，關閉 Eatastar 時一併停止、釋放 VRAM |
| 整份 PDF 翻成中文 | 把 PDF 拖到 `translate.cmd` 上；輸出在 `papers\translated\`（`-mono` 只有譯文、`-dual` 雙語對照） |
| 只翻部分頁 / 換模型 | `powershell -ExecutionPolicy Bypass -File scripts\translate.ps1 paper.pdf -Pages 1-3 -Model qwen3.5:9b` |
| 釋放 VRAM | 關閉 Eatastar 即可；只用過翻譯、或 Ollama 殘留時，雙擊 `stop.cmd` |
| 問公式 | 在 Eatastar 截圖公式再問（qwen3.5 能看圖），不要選字 |

Eatastar 已內建兩組本機 Ollama 連線（首頁「AI / API 連線」下拉選單），不需手動設定，介面預設繁體中文：

- **本機 Ollama · 快速（qwen3.5 9B）**：預設，模型 `qwen3.5-9b-nothink`
- **本機 Ollama · 深度思考（qwen3.5 9B）**：模型 `qwen3.5:9b`

一旦你在設定裡存過任何修改，就以你存的為準（存在 `data\MarginChat\model-profiles.json`）。

### 模型怎麼選

| 模型名稱 | 用途 | 實測速度 |
|---|---|---|
| `qwen3.5-9b-nothink` | **Eatastar 日常問答（預設）**：不思考，直接回答 | 一句話約 2 秒；生成 34 token/s |
| `qwen3.5:9b` | 難題：推導公式、比較方法。會先思考再回答 | 一句話約 45–80 秒 |
| `qwen3.5:4b` | `translate.cmd` 預設（已在 pdf2zh 端關閉思考） | 生成 68 token/s；2 頁約 30 秒 |

`-nothink` 是 `ollama cp` 建立的別名，和原模型共用同一份權重，不佔額外空間。
「名稱含 nothink 就關閉思考」是本機對 Eatastar 原始碼的修改（見下方「本機修改」）。

## 元件與版本

| 元件 | 版本 | 來源 | 位置 |
|---|---|---|---|
| Eatastar（AI-Embedded-Paper-PDF-Reader） | 0.1.45 | `src\eatastar` 原始碼編譯（`pnpm run build:desktop --zip-only`） | `apps\eatastar-0.1.45` |
| PDFMathTranslate（pdf2zh） | 1.9.12 | `src\pdfmathtranslate` 原始碼安裝到 venv | `apps\pdf2zh` |
| Ollama | 0.40.18 | 官方 zip（已比對 SHA256） | `apps\ollama` |
| 模型 | qwen3.5:9b（問答）、qwen3.5:4b（翻譯）＋ 兩個 `-nothink` 別名 | Ollama registry | `models\ollama` |
| 工具鏈 | Node 22（系統）、pnpm、uv、Python 3.12、各種 cache | — | `toolchain\` |

## 資料位置（junction）

這些程式把資料寫在使用者目錄的固定位置，已用 junction 導回本資料夾：

| 程式預期的位置 | 實際位置 |
|---|---|
| `%APPDATA%\MarginChat` | `data\MarginChat`（Eatastar 資料庫、**開過的 PDF 副本**、自動備份） |
| `%USERPROFILE%\.config\PDFMathTranslate` | `data\pdf2zh-config` |
| `%USERPROFILE%\.cache\pdf2zh` | `data\pdf2zh-cache`（翻譯快取，含譯文片段） |
| `%USERPROFILE%\.cache\babeldoc` | `data\babeldoc-cache`（版面分析模型、字型） |

`%USERPROFILE%\.ollama` 只有 Ollama 金鑰（幾 KB），留在原處。
本資料夾不在 OneDrive 底下，不會同步到雲端。

**不要刪 `data\MarginChat`**；定期在 Eatastar「選單 → 備份與恢復 → 匯出備份」存到 `data\backups\`。

## 本機修改（升級時要保留）

兩個 repo 各有一個本機 branch，`git pull` 後要 `git rebase` 回去再重新建置：

| repo | branch | 修改內容 |
|---|---|---|
| `src\pdfmathtranslate` | `local/ollama-no-think` | `pdf2zh/translator.py`：Ollama 請求加 `think=False`。沒有這個修改，qwen3.5 每段都會先思考數千 token，2 頁卡 15 分鐘以上 |
| `src\eatastar` | `local/ollama-nothink-alias` | ① `desktop/model-network.cjs`：模型名稱含 `nothink` 時，請求加 `reasoning_effort: "none"`<br>② 介面預設繁體中文；回答與劃詞翻譯 prompt 加上台灣用語<br>③ `desktop/profile-store.cjs`：沒有存過設定時，預設帶入兩組本機 Ollama 連線<br>④ 繁中介面「這里／那里」改為「這裡／那裡」<br>⑤ `desktop/local-ollama.cjs`：開啟時依 `config\ollama.json` 在背景啟動 Ollama，關閉時停止<br>⑥ 左側欄可收合（頂列左側按鈕或 Ctrl+B），狀態會記住 |

## 版本控制（git）

本資料夾本身是一個 git repo，只追蹤腳本、README、prompt 和 `patches\`；`apps\`、`models\`、`data\`、`papers\`、`src\` 等都在 `.gitignore`（不是太大、可重建，就是含個人或 NDA 資料）。

`src\` 底下兩個上游 repo 有自己的 git；它們的本機修改用 `scripts\export-patches.ps1` 匯出成 `patches\<repo>\*.patch`，再由上層 repo 記錄。修改流程：

1. 在 `src\<repo>` 改程式、測試、`git commit`
2. `powershell -ExecutionPolicy Bypass -File scripts\export-patches.ps1`
3. 回到本資料夾 `git add -A && git commit`

`patches\<repo>\BASE.txt` 記錄上游網址、基準 commit 與重新套用（`git am`）的方法。

## GPU 與共用 GPU 記憶體

- 專用 VRAM 8 GB，Ollama 偵測到可用約 6.9 GB。`qwen3.5:9b` 配 16k context 時是 **85% GPU / 15% CPU**；`4b` 是 100% GPU。
- 工作管理員的「共用 GPU 記憶體」是系統 RAM 透過 PCIe 借給 GPU 用，頻寬遠低於 VRAM。Ollama 自己會把放不下的層交給 CPU 跑，這比讓 GPU 經 PCIe 讀共用記憶體快，所以不必刻意使用共用記憶體。
- 建議在 NVIDIA 控制面板 → 管理 3D 設定 → 程式設定 → 加入 `apps\ollama\ollama.exe` →「CUDA - 系統記憶體後援原則」設為「偏好無系統記憶體後援」，避免 VRAM 被其他程式佔走時，驅動程式偷偷把模型搬到共用記憶體而突然變慢。
- Ollama 設定集中在 `config\ollama.json`（執行檔、模型位置、context 長度、flash attention、`q8_0` KV cache、停用雲端模型）。Eatastar 自動啟動 Ollama 與 `scripts\env.ps1` 讀的是同一份。`q8_0` KV cache 讓 KV cache 少佔一半 VRAM。
- Eatastar 啟動時若 Ollama 已在執行（例如正在翻譯），會直接沿用，關閉 Eatastar 時也不會停掉它。

## 升級

- **Eatastar**：`cd src\eatastar && git pull`，在 `outputs\client` 跑 `pnpm install --frozen-lockfile && pnpm test && pnpm run build:desktop --zip-only`，把 `src\eatastar\work\desktop-package-<版本>\release\win-unpacked` 複製成 `apps\eatastar-<新版本>`，改 `scripts\env.ps1` 的 `$EatastarExe`。確認資料正常後才刪舊版資料夾。
- **pdf2zh**：`cd src\pdfmathtranslate && git pull`，再 `uv pip install --python apps\pdf2zh\Scripts\python.exe .\src\pdfmathtranslate`。
- **Ollama**：下載新版 `ollama-windows-amd64.zip`，比對 SHA256，覆蓋解壓到 `apps\ollama`。模型不受影響。

**建置前一定要先載入工具鏈環境**，否則 pnpm store、Electron cache、uv 會跑到 `D:\` 根目錄或 C 槽：

```powershell
. D:\AI-PaperReader\scripts\build-env.ps1
```

## 資料夾內容

| 資料夾 | 內容 |
|---|---|
| `apps\` | 執行檔：Eatastar（自編）、pdf2zh venv（自裝）、Ollama（官方 zip） |
| `src\` | 兩個 repo 的原始碼（含本機修改 branch） |
| `models\` | Ollama 模型 |
| `data\` | 程式資料（junction 目標）與 `backups\` |
| `papers\` | `inbox\` 待讀、`translated\` 譯文 |
| `toolchain\` | pnpm store、corepack、Electron / uv cache、Python 3.12 |
| `downloads\ollama\` | Ollama 官方 zip 與 SHA256（回退用） |
| `config\` | `ollama.json`：Ollama 設定（Eatastar 與腳本共用） |
| `scripts\` | 啟動、翻譯、停止、`env.ps1`、`build-env.ps1`、翻譯 prompt |
| `logs\` | Ollama log、翻譯測試 log |

## 移除

1. 關閉 Eatastar，執行 `stop.cmd`。
2. 刪除上表 4 個 junction（只刪連結，不會刪到 `data\`）。
3. 刪除整個 `D:\AI-PaperReader`。
