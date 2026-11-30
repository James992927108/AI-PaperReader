# AI-PaperReader（本機論文閱讀環境）

所有程式、模型、資料都在這個資料夾；文件內容不會離開這台電腦。

## 日常使用

| 要做什麼 | 怎麼做 |
|---|---|
| 讀論文、問問題 | 雙擊 `start.cmd`（或直接開 `apps\eatastar\AI-Embedded-Paper-PDF-Reader.exe`）。Eatastar 會自己在背景啟動 Ollama，關閉 Eatastar 時一併停止、釋放 VRAM |
| 整份 PDF 翻成中文 | 把 PDF 拖到 `translate.cmd` 上；輸出在 `papers\translated\`（`-mono` 只有譯文、`-dual` 雙語對照） |
| 只翻部分頁 / 換模型 | `powershell -ExecutionPolicy Bypass -File scripts\translate.ps1 paper.pdf -Pages 1-3 -Model qwen3.5:9b` |
| 釋放 VRAM | 關閉 Eatastar 即可；只用過翻譯、或 Ollama 殘留時，雙擊 `stop.cmd` |
| 問公式 | 在 Eatastar 截圖公式再問（qwen3.5 能看圖），不要選字 |
| 邊讀邊看譯文 | 開 PDF 照常閱讀，背景會先把「目前頁＋後 4 頁」翻好（pdf2zh，保留版面）；PDF 工具列按「譯文」就看到同一頁的中文版。風扇太吵時取消工具列的「背景預先翻譯」，之後只有切到譯文才翻目前這頁 |
| 調整聊天／PDF 大小 | 拖曳兩者之間的分隔線（按兩下還原）；頂列「版面」選預設比例或左右／上下排列；側邊欄右緣也能拖曳，Ctrl+B 收合 |
| 搜尋全文 | Ctrl+F（或文件工具列的「文件導覽」→「搜尋」）；先選取文字再按 Ctrl+F 會直接帶入。Enter／Shift+Enter 跳下一個／上一個，Esc 關閉。只搜原文 |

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

### 9B 模型全部放上 GPU（`num_gpu 99`）

Ollama 估算 VRAM 偏保守，預設只把 33 層中的 31 層放上 GPU，剩下 2 層用 CPU 跑。兩個 9B 模型已在 Modelfile 加上 `PARAMETER num_gpu 99`，強制全部 33 層放上 GPU。
實測（RTX PRO 2000 Laptop，8 GB）：生成 38.7 → 42.8 tok/s，讀取 prompt 104 → 174 tok/s，模型佔 5.4 GiB，約剩 1.4 GB VRAM（16k context 時；改成 64k 後剩約 360 MB，見下方「GPU 與共用 GPU 記憶體」）。

- 代價：VRAM 不夠時不會退回 CPU，而是直接載入失敗。同時跑其他吃 GPU 的程式時要注意
- 重新下載模型或重建別名後要再加一次：
  `ollama show --modelfile <模型> > m.txt`，在檔尾加上 `PARAMETER num_gpu 99`，再執行 `ollama create <模型> -f m.txt`

## 元件與版本

| 元件 | 版本 | 來源 | 位置 |
|---|---|---|---|
| Eatastar（AI-Embedded-Paper-PDF-Reader） | 本機版 v1.x（上游 0.1.45），見 `CHANGELOG.md` | `src\eatastar` 原始碼編譯（`scripts\build-eatastar.ps1`） | `apps\eatastar`（上一版 `apps\eatastar-prev`） |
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

兩個 repo 的本機修改都直接 commit 在 `main`，更新上游用 `git pull --rebase`，再重新建置：

| repo | branch | 修改內容 |
|---|---|---|
| `src\pdfmathtranslate` | `main` | ① `pdf2zh/translator.py`：Ollama 請求加 `think=False`。沒有這個修改，qwen3.5 每段都會先思考數千 token，2 頁卡 15 分鐘以上<br>② `pdf2zh/converter.py`：同一個版面區塊裡，目錄（點線＋頁碼）與條列（編號、`-`、項目符號，包括畫成小圓點或小方塊的符號；`pdf2zh/pdfinterp.py` 把這類小圖形的位置交給 converter）每一行各自成段，項目符號固定在原位、不送去翻譯。沒有這個修改，整份目錄或清單會被當成一段翻譯再重排，擠成一大段<br>③ `pdf2zh/converter.py`：目錄譯文依寬度重算點線，頁碼對齊右邊<br>④ `pdf2zh/converter.py`：同一行被 PDF 拆開、順序顛倒時（例如先畫說明、後畫粗體名詞）依位置排回閱讀順序；落在版面區塊外或鄰近區塊的行首行尾字母併回該行。沒有這個修改，定義清單的名詞會疊在說明上，頁緣留下單獨的字母<br>⑤ `pdf2zh/converter.py`、`high_level.py`：每段翻譯前檢查取消（原本只在每頁開始時檢查），Eatastar 讓位給聊天時幾秒內就停<br>⑥ `pdf2zh/converter.py`、`high_level.py`：`translate_stream(paragraph_progress=...)` 每頁開始回報 (0, 段數)，每翻完一段回報 (已翻, 段數)，給進度條用<br>⑦ `pdf2zh/converter.py`、`high_level.py`：`translate_stream(paragraph_texts=...)` 每頁翻完回報 (頁碼, 段落, 頁寬, 頁高)，段落是 {原文, 譯文, 位置}（`page_paragraphs`），給 Eatastar 的「對照」「點譯」用<br>⑧ `pdf2zh/high_level.py`、`converter.py`：表格不再整塊保留原文；版面模型的 `table` 區塊逐格翻譯（換行或超過約一個字寬的間隔就分格，`table_classes`），沒有字母的格（數字）不送翻譯<br>⑨ `pdf2zh/terms.py`、`translator.py`：每段找出術語（全大寫縮寫、CamelCase、含數字或底線的識別字、0x 數字，加上 `config\terms.txt`），以 prompt 的 `$terms` 明列「保留不翻」；使用者術語表列入快取鍵<br>⑩ `pdf2zh/converter.py`：譯文換行不把英文單字從中間切斷（`is_word_char`）<br>⑪ `pdf2zh/cache.py`：環境變數 `PDF2ZH_CACHE_DIR` 指定翻譯快取資料夾（E2E 用，不碰本機快取） |
| `src\eatastar` | `main` | ① `desktop/model-network.cjs`：模型名稱含 `nothink` 時，請求加 `reasoning_effort: "none"`<br>② 介面預設繁體中文；回答與劃詞翻譯 prompt 加上台灣用語<br>③ `desktop/profile-store.cjs`：沒有存過設定時，預設帶入兩組本機 Ollama 連線<br>④ 繁中介面「這里／那里」改為「這裡／那裡」<br>⑤ `desktop/local-ollama.cjs`：開啟時依 `config\ollama.json` 在背景啟動 Ollama，關閉時停止；Eatastar 開著時模型常駐（`OLLAMA_KEEP_ALIVE=-1`），關閉時釋放 VRAM；沿用已在執行的 Ollama 時，關閉會要求它卸載所有模型<br>⑥ 左側欄可收合（頂列左側按鈕或 Ctrl+B），狀態會記住<br>⑦ `src/domain/document-context.ts`：PDF 內容以估算 token 控制在 64k context 內（全文上限 40k token，超過改送相關段落 24k token）；問題與文件沒有共同字詞時改送各頁開頭概覽<br>⑧ 自訂版本號 v1.x（`package.json` 的 `upstreamVersion` 記上游版本）<br>⑨ `src/domain/split-layout.ts`、`src/components/SplitLayout.tsx`：聊天／文件分隔線與側邊欄可拖曳，「版面」選單有 3:7／4:6／5:5／6:4 與自動／左右／上下；各窗格有最小尺寸<br>⑩ `desktop/main.cjs`、`desktop/desktop-bridge.cjs`：結束對話框與選單跟隨介面語言（語言存在 `data\MarginChat\interface-locale.txt`，預設 zh-TW）；關閉時儲存未確認的原因寫入 `data\MarginChat\logs\startup.log`<br>⑪ 資安（v1.1.3）：`src/components/MathMarkdown.tsx` 模型回答不載入任何圖片，`desktop/main.cjs` CSP 拿掉 `img-src https:`，以防 prompt injection 透過圖片網址外洩內容；Electron 44.9.1、KaTeX 0.18.2（`pnpm-workspace.yaml` 加了 override）<br>⑫ 劃詞翻譯提示詞範本（`src/domain/translation.ts`）<br>⑬ 滾動式頁面翻譯（v1.4.0）：`desktop/page-translation*.cjs` 驅動上層 `scripts\pdf2zh-worker.py`（常駐，版面模型只載入一次），讀第 N 頁時背景翻第 N～N+4 頁（一次最多 3 頁，聊天回答中、視窗縮小時暫停）；工具列「原文｜譯文」切換（`src/components/PageTranslationSwitch.tsx`、`TranslatedPage.tsx`）。設定在 `config\pdf2zh.json`（刪掉這個檔就整個關閉）；譯文存在 `data\MarginChat\PageTranslations\`（不進備份，超過 2 GB 自動清最久沒開的）<br>⑭ 重新翻譯（v1.7.0）：閱讀設定「重新翻譯：這一頁／整份文件」刪掉已存的譯文再翻（`retranslate`、store `clear`）；還不會排程的頁顯示「翻到這一頁時開始翻譯」，不再一律寫「排隊翻譯中」<br>⑮ 聊天優先與 GPU 閒置翻譯（v1.7.0）：聊天回答開始時取消正在跑的翻譯批次（`yieldToChat`）；目前頁起 5 頁翻完且 `nvidia-smi` 的 GPU 使用率低於 40% 時繼續往後翻整份文件（`desktop/gpu-load.cjs`），其他程式佔用 GPU 時暫停背景批次<br>⑯ 最上排工具：文件的「原文｜譯文」「框選圖片」「閱讀設定」透過 portal 顯示在 App 最上排（`ReaderToolbar` 的 `toolsSlot`），最上排在專注閱讀時也顯示<br>⑰ 翻譯進度條：最上排顯示整份文件已翻頁數與目前那一批的段落進度，譯文頁顯示該頁段落進度（`TranslationProgressBars`、`translationProgress`；worker 的 `progress` 訊息）<br>⑱ 版面切換（v1.7.0）：最上排 `[聊天｜並排｜閱讀]` 三段式，取代閱讀工具列的「顯示聊天／專注閱讀」與「閱讀模式」「展開文檔」<br>⑲ 譯文顯示模式（v1.7.0）：「原文｜譯文｜對照｜點譯」。worker 每批另存 `batch-a-b.json` 段落檔（`readParagraphs`、IPC `learn:pt-paragraphs`）；`BilingualPage.tsx` 的 `BilingualSlotPage`（每段原文下接譯文）與 `TapTranslation`（點段落浮出譯文）；譯文頁加 text layer 可選取複製<br>⑳ 聊天字體：輸入框下方 A−／A+ 與聊天區 Ctrl+滾輪<br>㉑ 對照模式維持原排版（`BandedBilingualPage`、`domain/bilingual-layout.ts`）：原頁依空白列切成橫帶、分欄處拆欄（不切過圖片），每條橫帶下方插入該帶段落的譯文，依段落原本的水平位置排；還沒翻好的頁先顯示原頁並標「尚未翻譯」，翻好後由狀態通知補上；頁面變高時記住高度並校正捲動位置<br>㉒ 開著文件時，最上排的「翻譯」併入「閱讀設定」（設定面板的翻譯區已有劃詞翻譯）；沒開文件時才單獨顯示<br>㉓ Ctrl+F（v1.8.0）：`useFindShortcut.ts` 開啟文件導覽的搜尋分頁並聚焦搜尋框（`ReaderNavigation` 的 `findRequest`），選取文字帶入；電子書章節 iframe 內按也有效<br>㉔ 翻譯 review 修正（v1.8.0）：同一 session 失敗的頁重開文件時不重跑；連續當掉後只有「重試」「重新翻譯」會再開 Python；`index.json` 讀寫遇到 EPERM／EBUSY 短暫重試（`retryBusy`）；`startup.log` 多記開啟文件失敗／被拒與背景翻譯開關 |

## 版本號（本機自訂，與上游無關）

| 欄位 | 規則 |
|---|---|
| 版本 `version` | `MAJOR.MINOR.PATCH`，從 **1.0.0** 起算（上游一直是 0.x，一眼可分辨）。新功能或行為改變升 MINOR，修 bug 升 PATCH |
| 上游 `upstreamVersion` | 目前基於的上游版本（0.1.45），跟上游同步時才改 |
| 建置 `buildId` | `YYYYMMDD.n`，同一天第 n 次建置 |

畫面左上角標題旁顯示「v1.1.2 · 上游 0.1.45」這類版本標籤。每次修改 Eatastar 後，先關閉 Eatastar，再執行：

```powershell
# -Bump minor（新功能）/ patch（修 bug）/ none（只重建）
powershell -ExecutionPolicy Bypass -File scripts\build-eatastar.ps1 -Bump minor -Note "這次改了什麼"
```

腳本依序：更新版本號 → 跑測試（失敗就停止）→ 建置 → 部署到 `apps\eatastar`（舊版移到 `apps\eatastar-prev`）→ 寫入 `CHANGELOG.md` → 改版號時在 `src\eatastar` commit「Release vX.Y.Z」並打 tag。之後照下方「版本控制」的步驟 commit，並在本資料夾打同版號 tag（流程見 `CLAUDE.md`）。

## 測試

| 範圍 | 指令（在 `src\eatastar\outputs\client`，先 `. ..\..\..\..\scripts\build-env.ps1`） | 說明 |
|---|---|---|
| 單元測試 | `pnpm test` | node:test，約 460 項；build 腳本也會跑 |
| 型別檢查 | `node_modules\.bin\tsc -b` | |
| 端到端（E2E） | `pnpm e2e` | Playwright 操作已部署的 `apps\eatastar`，用全新的暫存資料夾（`MARGIN_USER_DATA`），不碰你的閱讀資料；要先 build，會實際用本機模型翻譯與聊天，約 2 分鐘 |
| pdf2zh worker | `apps\pdf2zh\Scripts\python.exe -m unittest discover -s scripts\tests`（在本資料夾） | |
| 打包與發版腳本 | `powershell -ExecutionPolicy Bypass -File scripts\tests\test-scripts.ps1`（在本資料夾） | `scripts\share-lib.ps1` 的模型參數改寫、Python 位置、可攜版埠、zip、發版 tag；用暫存資料夾與暫存 git repo |

E2E 涵蓋：開 PDF 後背景翻譯開始、原文｜譯文切換停在同一頁、譯文連續捲動頁碼跟著走、譯文模式不能框選圖片、關掉背景翻譯後不再開新批次、對話字體重開後仍記得、本機模型回答聊天。要測其他位置的副本（例如可攜版）：`$env:PAPERREADER_ROOT='D:\某處\AI-PaperReader'; pnpm e2e`。

背景翻譯的狀態會寫進 `data\MarginChat\logs\startup.log`：`page-translation-waiting`（為什麼沒有開始翻：`busy` 聊天回答中、`hidden` 視窗縮小、`starting` 翻譯程式啟動中、`stopped` 連續失敗已暫停）、`page-translation-worker-start`／`-ready`（啟動花了幾毫秒）、`-exit`、`-failed`。

## 打包分享給同事

```powershell
stop.cmd   # 先關閉 Eatastar 與 Ollama
powershell -ExecutionPolicy Bypass -File scripts\pack-share.ps1        # 輸出到 downloads\share\
powershell -ExecutionPolicy Bypass -File scripts\pack-share.ps1 -Zip   # 另外產生兩個 zip
```

產生 `downloads\share\AI-PaperReader-vX.Y.Z\`（約 12.6 GB，程式＋模型）。把整個資料夾複製到同事電腦的任何位置，執行裡面的 `start.cmd` 就能用。裡面是真正的檔案，不是 hard link，在這份資料夾裡執行不會動到本機開發用的檔案。只複製 `start.cmd` 出來執行時，它會提示要複製整個資料夾。

寄送或放網路磁碟時用 `-Zip`（很多小檔案的資料夾在網路上複製很慢），同事解壓到同一個資料夾：

| 檔案 | 內容 | 大小 |
|---|---|---|
| `AI-PaperReader-program-vX.Y.Z.zip` | Eatastar、Ollama、Python（含 pdf2zh）、設定與腳本 | 約 2.1 GB |
| `AI-PaperReader-models-vX.Y.Z.zip` | Ollama 模型（更新程式時不用重新下載） | 約 9 GB |

- 不含個人資料：`data`、`logs`、`papers`、`downloads`、`src`、`apps\eatastar-prev` 都不打包；打包完會掃描內容，出現作者帳號、公司或本機路徑字樣就停止。
- 換路徑也能用：Python 是獨立的執行環境（不是 venv），設定都用相對路徑。
- 術語表 `config\terms.txt` 一起打包，同事可以自己加詞（存檔後下一批翻譯就套用）。
- 資料寫在解壓後的 `data\`：有 `config\portable.json` 時，Eatastar 自己把資料放到 `data\MarginChat`（用 `start.cmd` 或直接開 exe 都一樣）；`config\pdf2zh.json` 的 `home` 讓翻譯快取放到 `data\pdf2zh-home`。不需要 junction。資料夾外只會有 Ollama 金鑰（`%USERPROFILE%\.ollama`）與 `%TEMP%` 暫存檔。
- 可攜版的 Ollama 用 **11435** 埠，不會沿用同事自己裝的 Ollama（11434，沒有這些模型）；預設的模型連線跟著 `config\ollama.json` 的 `host`。
- 9B 模型不設 `num_gpu 99`，由 Ollama 依對方顯示卡自動分配。模型清單（manifest list）裡的每個子 manifest 都會一起處理。
- 更新程式：同事先刪除 `apps\`，再解壓新的 program zip（避免舊版 Python 套件殘留）。

## 版本控制（git）

本資料夾本身是一個 git repo，只追蹤腳本、README、prompt 和 `patches\`；`apps\`、`models\`、`data\`、`papers\`、`src\` 等都在 `.gitignore`（不是太大、可重建，就是含個人或 NDA 資料）。

`src\` 底下兩個上游 repo 有自己的 git；它們的本機修改用 `scripts\export-patches.ps1` 匯出成 `patches\<repo>\*.patch`，再由上層 repo 記錄。修改流程：

1. 在 `src\<repo>` 改程式、測試、`git commit`
2. `powershell -ExecutionPolicy Bypass -File scripts\export-patches.ps1`
3. 回到本資料夾 `git add -A && git commit`

`patches\<repo>\BASE.txt` 記錄上游網址、基準 commit 與重新套用（`git am`）的方法。

**遠端：** 本資料夾推到自己的 private repo `github.com/James992927108/AI-PaperReader`（只推 `main` 與版本 tag）。`src\eatastar`、`src\pdfmathtranslate` 的 `origin` 只保留 fetch（用來更新上游），push 網址設成 `DISABLED-no-push`，`git push` 一定失敗。重新 clone 後要再執行一次 `git -C <repo> remote set-url --push origin DISABLED-no-push`（`BASE.txt` 的步驟裡有）。要確認：`git -C src\eatastar remote -v`。

## GPU 與共用 GPU 記憶體

- 專用 VRAM 8 GB，Ollama 偵測到可用約 6.9 GB。9B 模型加了 `num_gpu 99`，配 64k context 時 **100% GPU**：模型 6.4 GiB，VRAM 只剩約 360 MB。`4b` 是 100% GPU。
- 64k context 實測：47k token 的 prompt 讀取 28.5 秒（1647 tok/s），生成 34.8 tok/s。同一份文件追問時 Ollama 會沿用前面算好的 KV cache，不會每次重讀。
- 工作管理員的「共用 GPU 記憶體」是系統 RAM 透過 PCIe 借給 GPU 用，頻寬遠低於 VRAM。Ollama 自己會把放不下的層交給 CPU 跑，這比讓 GPU 經 PCIe 讀共用記憶體快，所以不必刻意使用共用記憶體。
- 建議在 NVIDIA 控制面板 → 管理 3D 設定 → 程式設定 → 加入 `apps\ollama\lib\ollama\llama-server.exe`（實際在 GPU 上跑模型的是它，不是 `ollama.exe`）→「CUDA - 系統記憶體後援原則」設為「偏好無系統記憶體後援」，避免 VRAM 被其他程式佔走時，驅動程式偷偷把模型搬到共用記憶體而突然變慢。設成無後援後，VRAM 不夠時會直接載入失敗並顯示錯誤，而不是默默變慢。這台電腦目前沒有安裝 NVIDIA 控制面板，可從 Microsoft Store 安裝「NVIDIA Control Panel」。
- Ollama 設定集中在 `config\ollama.json`（執行檔、模型位置、context 長度、flash attention、`q8_0` KV cache、停用雲端模型）。Eatastar 自動啟動 Ollama 與 `scripts\env.ps1` 讀的是同一份。`q8_0` KV cache 讓 KV cache 少佔一半 VRAM。
- Eatastar 啟動時若 Ollama 已在執行（例如正在翻譯），會直接沿用，關閉 Eatastar 時不會停掉它，但會要求它卸載所有模型（正在跑的 pdf2zh 下一段會自動重新載入，約 5 秒）。
- 模型常駐：Eatastar 自己啟動的 Ollama 設定 `OLLAMA_KEEP_ALIVE=-1`，開著 Eatastar 期間模型不會因閒置被卸載；代價是獨顯一直維持供電（閒置約 3–6 W）。`translate.cmd` 單獨啟動的 Ollama 仍是閒置 5 分鐘卸載。

## 升級

- **Eatastar**：`cd src\eatastar && git pull --rebase`，再執行 `scripts\build-eatastar.ps1`（見「版本號」）。確認資料正常後才刪 `apps\eatastar-prev`。
- **pdf2zh**：`cd src\pdfmathtranslate && git pull --rebase`，再 `uv pip install --python apps\pdf2zh\Scripts\python.exe .\src\pdfmathtranslate`。
- **Ollama**：下載新版 `ollama-windows-amd64.zip`，比對 SHA256，覆蓋解壓到 `apps\ollama`。模型不受影響。

**建置前一定要先載入工具鏈環境**，否則 pnpm store、Electron cache、uv 會跑到 `D:\` 根目錄或 C 槽：

```powershell
. .\scripts\build-env.ps1   # 在專案根目錄執行
```

## 資料夾內容

| 資料夾 | 內容 |
|---|---|
| `apps\` | 執行檔：Eatastar（自編）、pdf2zh venv（自裝）、Ollama（官方 zip） |
| `src\` | 兩個 repo 的原始碼（本機修改在各自的 `main`） |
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
3. 刪除整個專案資料夾（這個 README 所在的資料夾）。
