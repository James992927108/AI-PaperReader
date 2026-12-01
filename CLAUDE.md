# 專案規則

## 程式碼註解
- 只留必要的註解：說明「為什麼」、不明顯的限制或陷阱。
- 不寫修改歷史、日期、「原本是…」「改成…」、review 編號；歷史看 git log。

## Git
- 三個 repo（本資料夾、`src\eatastar`、`src\pdfmathtranslate`）都只用 `main`，不開其他 branch。
- 本資料夾 push 到自己的 GitHub（`origin`）。`src\` 底下兩個上游 repo 的 push 已封鎖（`DISABLED-no-push`），只 fetch。
- 更新上游：`git -C src\<repo> pull --rebase`。

## 改版與 tag
- 版號 `vMAJOR.MINOR.PATCH`；新功能 minor、修 bug patch。
- 發版流程：
  1. `scripts\build-eatastar.ps1 -Bump minor|patch -Note "…"`（會在 `src\eatastar` commit「Release vX.Y.Z」並打 tag）
  2. `scripts\export-patches.ps1`
  3. 本資料夾 `git add -A && git commit`，打同版號 tag：`git tag -a vX.Y.Z -m "Eatastar vX.Y.Z"`
  4. `git push origin main --tags`
- `-Bump none` 只重建、不改版號、不打 tag。

## agy（Gemini）分工
全域規則：`~/.claude/CLAUDE.md`「跨模型分流」與 `~/.claude/skills/agy/SKILL.md`。這個專案交給 agy（唯讀，改檔與 git 仍由 Claude 做）：
- 讀 log 找問題：`logs\ollama-*.log`、`data\MarginChat\logs\startup.log`、E2E 或 build 的長輸出。結論要抽查（grep 對數字）再採用。
- 發版前的反方審查：`publish-release.ps1 -Upload` 前，讓 agy 讀 `git diff <上一版 tag>..HEAD` 找跨平台、邊界與對使用者資料（`data\`、`config\terms.txt`）的風險。
- 讀論文 PDF、長規格書。
- 不帶 `--model`（用預設模型）；agy 失敗或逾時就由 Claude 自己處理，不重試。
