# AI-PaperReader

本機論文閱讀環境：讀 PDF、問本機模型、邊讀邊看保留版面的中文譯文。程式、模型、資料都在這個資料夾，文件內容不會離開這台電腦。

使用：執行 `start.cmd`（用完 `stop.cmd` 釋放 VRAM）。整份 PDF 翻譯：把 PDF 拖到 `translate.cmd`。

## 給同事：安裝與更新

需要 Windows 10／11 和 NVIDIA 顯示卡，不需要系統管理員權限。資料夾放哪裡都可以（例如 `D:\AI-PaperReader`），路徑有空白或中文也沒關係。

| 情況 | 給他們什麼（在我的 `downloads\share\`） | 他們怎麼做 |
|---|---|---|
| 第一次安裝，用 USB | 整個 `AI-PaperReader-v<版本>` 資料夾（約 12.5 GB，`pack-share.ps1` 產生） | 複製到自己電腦，執行裡面的 `setup.cmd`：元件都已在資料夾裡，只確認不下載，幾秒後自動開啟；之後用 `start.cmd` |
| 第一次安裝，用網路 | [最新 Release](https://github.com/James992927108/AI-PaperReader/releases/latest) 的 `AI-PaperReader-v<版本>.zip`（14 KB） | 解壓，執行 `setup.cmd`，自動下載約 11 GB 後開啟 |
| 更新，用網路 | 不用給 | 程式裡「說明 → 檢查更新」 |
| 更新，用 USB | `AI-PaperReader-update-v<舊>-to-v<新>` 裡的 `packages` 資料夾（`pack-usb.ps1 -From <舊>` 產生，只含變動的元件） | 關閉程式 → 把 `packages` 複製到自己的 AI-PaperReader 資料夾（和 `start.cmd` 同一層）→ 執行 `update.cmd`，完成會自動開啟，之後可刪掉 `packages` |

更新只換有變動的元件；對話、批註、譯文（`data\`）和自己加的術語（`config\terms.txt`）不會被動到。更新包裡也附了同樣步驟的 `說明.txt`。

## 組成

| 元件 | 來源 | 位置 |
|---|---|---|
| Eatastar 閱讀器（本機版 v1.x，上游 0.1.45） | `src\eatastar` 編譯 | `apps\eatastar` |
| pdf2zh 翻譯（1.9.12） | `src\pdfmathtranslate` 安裝 | `apps\pdf2zh` |
| llama.cpp `llama-server`（b12973，CUDA 12，router 模式） | 官方 prebuilt | `apps\llama.cpp` |
| 模型 qwen3.5 9B（預設，聊天與背景翻譯）、Qwen4 35B-A3B（UD-Q4_K_M，可在聊天切換，或在閱讀設定「用 Qwen4 重新翻譯」）；同時只載入一個 | Hugging Face、registry.ollama.ai | `models\gguf`（hard link） |

設定在 `config\`：`llama.json`（llama-server 位址、預設模型）、`llama-models.ini`（每個模型的參數、64k context）、`pdf2zh.json`（頁面翻譯）、`terms.txt`（保留英文的術語，由 `terms.default.txt` 複製）。

## 三個 repo

| repo | 內容 | 遠端 |
|---|---|---|
| 本資料夾 | 腳本、設定、文件、`patches\` | push 到 `github.com/James992927108/AI-PaperReader` |
| `src\eatastar` | 上游 Eatastar/AI-Embedded-Paper-PDF-Reader ＋ 我們的 commit | 只 fetch，push 已封鎖 |
| `src\pdfmathtranslate` | 上游 PDFMathTranslate ＋ 我們的 commit | 只 fetch，push 已封鎖 |

兩個上游 repo 的作者與歷史保持原樣，我們的修改是疊在上面的 commit，用 `scripts\export-patches.ps1` 匯出到 `patches\<repo>\`（`BASE.txt` 記錄基準 commit 與重新套用方法）。修改內容看各 repo 的 `git log` 或 patch 檔名；版本紀錄在 `CHANGELOG.md`，待辦在 `TODO.md`，git 與發版規則在 `CLAUDE.md`。

## 開發與發布

| 做什麼 | 指令（`scripts\`） |
|---|---|
| 建置並部署 Eatastar（跑單元測試、改版號、打 tag） | `build-eatastar.ps1 -Bump minor\|patch\|none -Note "…"` |
| 端到端測試（Playwright，用本機模型，約 2 分鐘） | 在 `src\eatastar\outputs\client`：`pnpm e2e` |
| 準備 Release 與 `config\manifest.json`；`-Upload` 上傳 | `publish-release.ps1` |
| 給同事的完整資料夾（USB，約 12.5 GB） | `pack-share.ps1` |
| 給同事的 USB 更新包（只含變動的元件） | `pack-usb.ps1 -From <舊版>` |

建置前先 `. .\scripts\build-env.ps1`，讓 pnpm、Electron、uv 的 cache 留在 `toolchain\`。

**元件化安裝**：每個元件以 sha256 辨識，清單是 `config\manifest.json`。同事的 `setup.cmd`／`update.cmd`（或程式裡「說明 → 檢查更新」）依序：已安裝就跳過 → USB 的 `packages\` 有就直接用 → 否則從 GitHub Release、Ollama 官方、Hugging Face 下載並驗 hash。`data\` 與同事的 `terms.txt` 不會被動到。

## 資料與注意事項

- `data\MarginChat`：對話、批註、開過的 PDF 副本、譯文。**不要刪**；定期在 Eatastar「選單 → 備份與恢復」匯出。
- `%APPDATA%\MarginChat`、`%USERPROFILE%\.cache\pdf2zh` 等位置以 junction 導回 `data\`。
- 9B 模型設了 `num_gpu 99`（8 GB VRAM 全放 GPU）；打包給同事時會拿掉，由 Ollama 依對方顯示卡分配。
- 背景翻譯的狀態與錯誤記在 `data\MarginChat\logs\startup.log`。
- 打包會掃描個人資料，要擋的字樣在不進 git 的 `config\private-scan.txt`。
