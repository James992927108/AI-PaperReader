# 預設 qwen3.5、Qwen4 背景重翻：實作計畫

**Spec:** `docs/superpowers/specs/2026-12-04-qwen4-upgrade-translation-design.md`
程式都在 `src\eatastar\outputs\client`；測試 `node --import tsx --test tests/*.test.ts`。

## 介面

- 控制器 `createPageTranslation({..., models: { base, upgrade }, chatModel: () => string | null, ...})`，取代 `getModel`。
  - 新方法：`upgrade(hash, page, { all })`、`cancelUpgrade(hash)`、`chatDone()`（聊天結束，記錄時間並 pump）。
  - status 新增 `upgraded: number[]`（Qwen4 翻的頁）、`upgrade: { queued: number[]; waiting: 'chat' | 'model' | null } | null`、`runningModel: 'base' | 'upgrade' | null`。
- Store：`open` 回傳 `models: Record<page, model>`、`upgrade: number[]`；`recordBatch(hash, pages, file, model)`（同時把頁移出 upgrade）；`setUpgrade(hash, pages)`；`clear` 一併清 models 與 upgrade。`batchPath(hash, pages, tag?)`：重翻批次檔名 `batch-a-b-u.pdf`，不覆蓋正在用的舊譯文。
- IPC／preload／`desktop.ts`：`upgrade(hash, page, all)`、`cancelUpgrade(hash)`。
- `profile-store.cjs`：`translationModel` 改為 `chatLocalModel(snapshot, host)`（本機連線才回傳去掉 `-nothink` 的模型，否則 null）；預設 `local-qwen35-fast`，qwen3.5 排前。
- `local-llama.cjs` `loadConfig` 多讀 `upgradeModel`（選填，缺時 null，沒有就不顯示 Qwen4 重翻）。`config\llama.json`：`defaultModel: qwen3.5-9b`、`upgradeModel: qwen4-35b-a3b`。

## 工作

1. Store：models／upgrade／`-u` 檔名（測試：`page-translation-store.test.ts`）。
2. 控制器排程（測試：`page-translation.test.ts`）：
   - 優先序：wanted → 視窗(base) → upgrade(一次 1 頁，從目前頁往後再繞回) → 預讀(base)。
   - 聊天選的本機模型 ≠ base 時，base 批次暫停；若等於 upgrade，wanted 頁改用 upgrade 翻。
   - upgrade 需聊天結束滿 60 秒（聊天模型就是 upgrade 時免等），不足時 `later(剩餘時間)`。
   - upgrade 批次失敗：不標 failed（舊譯文還在），本次 session 跳過該頁。
   - `retranslate` 把頁移出佇列；`cancelUpgrade` 清空佇列並取消正在跑的重翻。
3. main.cjs／bridge／preload／profile-store／local-llama／llama.json，及對應測試。
4. 介面：`PageTranslationSettings` 新增「用 Qwen4 重翻：這一頁／整份文件（兩次確認）／停止」；進度條顯示「Qwen4 重翻中：第 n 頁（剩 k 頁）」「Qwen4 重翻：等聊天結束」；頁面標示「Qwen4」。
5. build（`-Bump none`）、跑全部測試、更新 README／TODO。
