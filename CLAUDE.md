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
