# 元件化安裝的設計依據

repo 只放框架（設定、腳本、模型的小設定檔），其他元件依 `config\manifest.json` 從 USB 或官方來源取得，每個都以 sha256 驗證。2026-11-30 實測可行。

| 元件 | 來源 | 固定方式 |
|---|---|---|
| 框架、Eatastar、Python＋pdf2zh 環境、模型設定 | 本 repo 的 GitHub Release | sha256 |
| Ollama | ollama/ollama 官方 Release | GitHub API 提供的 sha256 |
| qwen3.5 權重與 projector | registry.ollama.ai，照 blob digest 下載 | digest 就是 sha256 |
| 版面模型、字型 | Hugging Face | sha256 |

## 為什麼這樣設計

- **模型照 digest 固定，不照 tag**：registry 上 `qwen3.5:9b` 的 config 和 params 會更新，但權重 blob 不變，照 digest 永遠拿得到同一份。
- **Python 環境由我們打成 zip**，同事電腦不跑 pip：USB 離線時沒有 PyPI，公司網路也少一個可能被擋的來源。內容 hash 用 pdf2zh 的 tree hash，改 commit 訊息或作者不會讓同事重新下載。
- **只有我們改過的元件放自己的 Release**，Ollama、模型、版面模型從官方下載，不轉發。一般發版只需上傳約 140 MB（framework＋eatastar）。
- **使用者的東西不在元件裡**：`data\` 與 `config\terms.txt`（框架只帶 `terms.default.txt`）更新時不會被覆蓋。

## 實測

- 只有框架的空資料夾，從 USB 安裝 11 個元件（11 GB）約 1.5 分鐘，不連網；從網路下載 11 GB 約 6 分鐘。
- USB 上的檔案 hash 不符時改從網路下載；下載失敗時原本的版本不受影響。
- Windows Sandbox 彩排（見 `windows-sandbox.md`）：乾淨的 Windows 裡安裝舊版、USB 更新、啟動程式都通過。
- 同事電腦能不能連到這些來源：`scripts\check-network.ps1`。
