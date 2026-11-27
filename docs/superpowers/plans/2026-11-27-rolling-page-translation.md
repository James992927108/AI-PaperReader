# Rolling Page Translation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While a PDF is read in Eatastar, translate the current page and the next 4 pages in the background with pdf2zh, and let the reader toggle 原文｜譯文 to see the same page translated with its layout.

**Architecture:** A resident Python worker (root repo) wraps `pdf2zh.high_level.translate_stream` and loads the layout model once. Eatastar's Electron main process owns a scheduler + on-disk store and drives the worker over line-delimited JSON; the renderer only reports `(document hash, page index)` over IPC and receives translated page PDFs as bytes, which it renders with the existing PDF.js loader.

**Tech Stack:** Python 3.12 (pdf2zh venv, stdlib `unittest`), Node 22 CommonJS (`desktop/*.cjs`, `node:test`), React 19 + TypeScript, PDF.js 6.

**Spec:** `docs/superpowers/specs/2026-11-27-rolling-page-translation-design.md`

## Global Constraints

- Two repos: root `D:\AI-PaperReader` (worker, config, docs) and `src\eatastar` (branch `local/ollama-nothink-alias`, app code under `outputs/client`). Commit in the repo that owns the file.
- Feature is enabled only when `config\pdf2zh.json` is found (same upward search as `config\ollama.json`); without it no toggle is shown and behaviour equals v1.3.0.
- Model `qwen3.5-9b-nothink` (exactly this name, so Ollama shares the resident copy); `lang_in` `en`, `lang_out` `zh-TW`; prompt file `scripts\prompt-zh-TW.txt`; `thread = 1`; mono output only.
- Window: current page N through N+4 (0-based indexes internally, 1-based in UI), nearest untranslated first, batch = at most 3 consecutive untranslated pages.
- Do not start a batch while a chat/annotation/quick-translation answer is streaming, while the window is minimized or hidden, or when the background switch is off (then only the page the user explicitly requests).
- No auto-translation when CJK characters are more than half of the document's extracted letters.
- Store: `<profile>\PageTranslations\<sha256>\` with `source.pdf`, `batch-<first>-<last>.pdf` (1-based numbers), `index.json`; excluded from backups; prune least-recently-opened documents above 2 GB.
- Renderer may send only a 64-hex SHA-256 and integer page indexes; main validates ranges. Worker executable/script paths come only from the config file.
- UI copy is written as zh-CN catalog keys with English (`src/i18n/messages.ts`) and zh-TW (`src/i18n/traditional.ts`) entries, as earlier local patches did.
- Each Eatastar commit message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. Jumping far (reading p.3, typing 80): a running batch outside the new window is cancelled and work restarts at p.80 — test in Task 4.
2. Short documents and the last pages: the window never asks for pages ≥ pageCount; a 2-page PDF translates pages 1–2 only — test in Task 2.
3. Worker crashes mid-batch: those pages go back to "not done", the worker restarts on the next need, and after 2 consecutive crashes auto-translation stops for that session instead of looping — test in Task 4.
4. Reopening a document after restart: pages already in `index.json` are shown immediately and never re-requested — test in Task 3 and Task 4.
5. Switching documents while a batch runs: the old document's batch is cancelled; the new document's window starts — test in Task 4.

---

### Task 1: pdf2zh worker and config (root repo)

**Files:**
- Create: `scripts\pdf2zh-worker.py`
- Create: `scripts\tests\test_pdf2zh_worker.py`
- Create: `config\pdf2zh.json`

**Interfaces:**
- Produces (stdin/stdout, one JSON object per line, UTF-8):
  - worker → `{"ready": true}` once the layout model is loaded
  - main → `{"id": str, "source": str, "pages": [int, ...], "output": str}` (0-based pages; absolute paths)
  - worker → `{"id": str, "ok": true}` after writing the mono PDF to `output`, or `{"id": str, "ok": false, "error": str, "cancelled": bool}`
  - main → `{"cancel": str}` cancels the request with that id if it is running or queued
- Produces `config\pdf2zh.json`: `{"python": "../apps/pdf2zh/Scripts/python.exe", "worker": "../scripts/pdf2zh-worker.py", "prompt": "../scripts/prompt-zh-TW.txt", "model": "qwen3.5-9b-nothink", "langIn": "en", "langOut": "zh-TW", "cacheLimitMB": 2048}` (paths relative to the file)

- [ ] **Step 1: Write failing tests** in `scripts\tests\test_pdf2zh_worker.py` (stdlib `unittest`, imports `Worker` from the script via `importlib`), driving `Worker(translate=fake, out=list.append)` with fake translate functions:
  - `test_request_writes_mono_and_reports_ok`: fake returns `(b"MONO", b"DUAL")`; after `worker.handle({"id":"a","source":src,"pages":[2],"output":out})` the file at `out` contains `b"MONO"` and the last message is `{"id":"a","ok":True}`; fake received `pages == [2]` and `thread == 1`.
  - `test_failure_is_reported_not_raised`: fake raises `RuntimeError("boom")` → message `{"id":"a","ok":False,"error":"boom","cancelled":False}`, no output file.
  - `test_cancel_sets_event_of_running_request`: fake blocks until `cancellation_event.is_set()` then raises `CancelledError`; `worker.cancel("a")` from another thread → message has `"cancelled": True`.
  - `test_cancel_unknown_id_is_ignored`.
  - `test_bad_request_rejected`: missing `output`, or `pages` not a list of non-negative ints → `ok False` with an error, translate never called.
- [ ] **Step 2: Run** `apps\pdf2zh\Scripts\python.exe -m unittest discover -s scripts\tests -v` — expect FAIL (module not found).
- [ ] **Step 3: Implement `scripts\pdf2zh-worker.py`**: class `Worker(translate, out)` with `handle(request: dict) -> None` and `cancel(request_id: str) -> None`; `main()` loads `OnnxModel.load_available()` once, reads `config\pdf2zh.json` next to the script's parent (`--config` arg overrides), builds `Template(prompt_text)`, prints `{"ready": true}`, then a stdin reader thread feeds a queue processed on the main thread; `cancel` messages are handled directly by the reader thread. Heavy `pdf2zh` imports live inside `main()` so tests import without them. `translate` is called as `translate_stream(stream=bytes, pages=pages, lang_in, lang_out, service="ollama:"+model, thread=1, model=onnx, prompt=template, cancellation_event=event)` and the first element of the returned tuple is written atomically (`output + ".tmp"` then `os.replace`). Flush stdout after every message; log to stderr only.
- [ ] **Step 4: Run the unit tests** — expect `OK` (5 tests).
- [ ] **Step 5: Manual smoke test** with Ollama running: pipe `{"id":"s","source":"D:\\AI-PaperReader\\papers\\inbox\\attention-is-all-you-need-1706.03762.pdf","pages":[2],"output":"<scratchpad>\\s.pdf"}` into the worker; expect `{"ready": true}` then `{"id": "s", "ok": true}` within ~30 s and a 15-page PDF whose page 3 is Chinese.
- [ ] **Step 6: Commit** (root repo): `scripts/pdf2zh-worker.py scripts/tests/test_pdf2zh_worker.py config/pdf2zh.json` — "pdf2zh worker: resident page translator for Eatastar".

### Task 2: Window scheduling (pure)

**Files:**
- Create: `outputs/client/desktop/page-translation-schedule.cjs`
- Test: `outputs/client/tests/page-translation-schedule.test.ts`

**Interfaces:**
- Produces: `nextBatch({ current: number, pageCount: number, done: Set<number>, blocked: Set<number>, ahead?: number = 4, size?: number = 3 }): number[]` — 0-based pages; `blocked` = running or failed pages; returns `[]` when nothing to do. `inWindow(page: number, current: number, ahead = 4): boolean`.

- [ ] **Step 1: Write failing tests**:
  - `nextBatch({current:0,pageCount:92,done:∅,blocked:∅})` → `[0,1,2]`; with `done={0,1,2}` → `[3,4]`; with `done={0..4}` → `[]`.
  - nearest first and consecutive only: `current:2, done={3}` → `[2]`; `current:2, done={2}` → `[3,4,5]`.
  - clamp: `current:90, pageCount:92` → `[90,91]`; `pageCount:2, current:0` → `[0,1]`.
  - blocked skipped: `current:0, blocked={0}` → `[1,2,3]`.
  - `inWindow(6,2)` true, `inWindow(7,2)` false, `inWindow(1,2)` false.
- [ ] **Step 2: Run** `node --import tsx --test tests/page-translation-schedule.test.ts` — FAIL.
- [ ] **Step 3: Implement** both functions (start at the first page in `[current, current+ahead]` not in `done ∪ blocked`, extend while the next page is also free, up to `size`).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** — "Page translation: window scheduling".

### Task 3: On-disk store

**Files:**
- Create: `outputs/client/desktop/page-translation-store.cjs`
- Test: `outputs/client/tests/page-translation-store.test.ts` (temp dirs under `work/page-translation-tests/`, like `local-ollama.test.ts`)

**Interfaces:**
- Produces: `createPageTranslationStore({ directory: string, limitBytes: number, now?: () => number })` returning
  - `open(hash: string, bytes?: Uint8Array): Promise<{ hasSource: boolean, done: number[], failed: number[] }>` — validates `/^[a-f0-9]{64}$/`; when `bytes` given and no `source.pdf`, verifies SHA-256 equals `hash` before writing; touches `lastOpened` in `index.json`.
  - `sourcePath(hash): string`, `batchPath(hash, pages: number[]): string` (`batch-<first+1>-<last+1>.pdf`)
  - `recordBatch(hash, pages: number[], file: string): Promise<void>`, `recordFailure(hash, pages: number[]): Promise<void>`, `clearFailure(hash, page: number): Promise<void>`
  - `readPage(hash, page: number): Promise<Uint8Array | null>` — bytes of the batch file containing `page`
  - `prune(keepHash?: string): Promise<number>` — deletes least-recently-opened document folders until total ≤ `limitBytes`, never `keepHash`; returns folders removed.

- [ ] **Step 1: Write failing tests**: hash mismatch rejected and nothing written; `open` → `recordBatch([2,3,4])` → new store instance `open` returns `done [2,3,4]` and `readPage(3)` returns the batch bytes (Review Focus 4); `readPage(5)` → `null`; invalid hash (`"../x"`) throws; `recordFailure([5])` shows in `failed`, `clearFailure` removes it; `prune` with a 1-byte limit removes the older document but keeps `keepHash`.
- [ ] **Step 2: Run** — FAIL.
- [ ] **Step 3: Implement** with `fs/promises`; `index.json` = `{ schemaVersion: 1, lastOpened: number, pages: { [page]: "batch-…pdf" }, failed: number[] }`, written atomically (tmp + rename) like `profile-store.cjs`.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** — "Page translation: on-disk store".

### Task 4: Controller and worker process

**Files:**
- Create: `outputs/client/desktop/page-translation.cjs`
- Modify: `outputs/client/desktop/local-ollama.cjs` — `findConfig(startDir, levels = 3, name = 'ollama.json')` looks for `config\<name>`; existing callers unchanged
- Test: `outputs/client/tests/page-translation.test.ts`

**Interfaces:**
- Consumes: `nextBatch`, `inWindow` (Task 2); store (Task 3); `findConfig` (local-ollama.cjs).
- Produces:
  - `loadPdf2zhConfig(startDir: string): { python, worker, prompt, model, langIn, langOut, configPath, cacheLimitBytes } | null` — resolves paths relative to the config file; returns `null` when absent; throws on missing fields.
  - `createPageTranslation({ store, startWorker, isBusy: () => boolean, isVisible: () => boolean, onStatus: (status) => void, log?: (event, data) => void })` returning:
    - `open(hash, bytes, pageCount): Promise<void>`
    - `setPage(hash, page, { auto: boolean }): void` — `auto:false` means only `page` itself is requested
    - `retry(hash, page): void`
    - `read(hash, page): Promise<Uint8Array | null>`
    - `kick(): void` — re-evaluate after busy/visibility changes
    - `dispose(): Promise<void>` — cancels and ends the worker
  - status object sent through `onStatus`: `{ hash, done: number[], running: number[], failed: number[], stopped: boolean }`
  - `startWorker(): { send(message: object): void, onMessage(handler): void, onExit(handler): void, kill(): void }` — real implementation spawns `config.python [config.worker, '--config', configPath]` with `windowsHide: true`, env = `process.env` + `config\ollama.json` env + `OLLAMA_HOST`, reads stdout lines as JSON.

- [ ] **Step 1: Write failing tests** with a fake worker (records sent messages; test calls its `reply`/`exit`):
  - first `setPage(h, 0, {auto:true})` after `open` sends one request with `pages [0,1,2]`; after `{ok:true}` the next request is `[3,4]`; `onStatus` reports `done` accordingly.
  - one batch at a time: no second request before the first replies.
  - `isBusy()` true → nothing sent; becomes false + `kick()` → request sent.
  - `isVisible()` false → nothing sent.
  - `auto:false` → only `[page]` requested, nothing after it.
  - Review Focus 1: running `[2,3,4]`, `setPage(h, 79)` → `{"cancel": id}` sent; after the cancelled reply, next request is `[79,80,81]`; cancelled pages are not marked failed.
  - Review Focus 5: running batch for hash A, `open(B)` + `setPage(B,0)` → cancel A, then request for B.
  - Review Focus 3: worker exits mid-batch → pages not failed, next `kick()` starts a new worker; after a second consecutive exit `stopped: true` and no more auto requests (a manual `retry` still works).
  - Review Focus 4: store already has `[0,1,2]` done → first request is `[3,4]`.
  - `{ok:false, cancelled:false}` → pages recorded as failed and skipped; `retry(h, p)` clears and requests `[p]`.
  - `loadPdf2zhConfig` returns `null` without a file and resolves relative paths with one.
- [ ] **Step 2: Run** — FAIL.
- [ ] **Step 3: Implement** the controller (single in-flight batch; request ids `randomUUID()`; worker started lazily on first request and after a crash; wait for `{"ready":true}` before sending; consecutive-crash counter resets on any `ok:true`; on `open` call `store.prune(hash)`).
- [ ] **Step 4: Run** — PASS; also run `local-ollama.test.ts` — PASS.
- [ ] **Step 5: Commit** — "Page translation: controller and pdf2zh worker process".

### Task 5: Main-process wiring, IPC and packaging

**Files:**
- Modify: `outputs/client/server/app.mjs:186-277` (count model requests in flight)
- Modify: `outputs/client/desktop/main.cjs` (create controller when config exists; visibility; shutdown)
- Modify: `outputs/client/desktop/desktop-bridge.cjs` (IPC handlers + status push)
- Modify: `outputs/client/desktop/preload.cjs` (expose `pageTranslation`)
- Modify: `outputs/client/scripts/build-desktop.mjs:50,136` (copy and list the three new `.cjs` files)
- Test: `outputs/client/tests/page-translation-bridge.test.ts`; extend the existing server test file that covers `/api/chat` for the counter

**Interfaces:**
- Consumes: Task 4 `createPageTranslation`, `loadPdf2zhConfig`; Task 3 store.
- Produces:
  - `createAppServer({ …, onModelActivity?: (active: number) => void })` — called with the new count when a `/api/chat` or `/api/translate` request starts and when it ends (also on error/abort).
  - IPC (all via `ipcMain.handle`, trusted-sender check as for backups): `learn:pt-open` `({hash, bytes, pageCount})`, `learn:pt-page` `({hash, page, auto})`, `learn:pt-retry` `({hash, page})`, `learn:pt-read` `({hash, page}) → Uint8Array | null`; push `learn:pt-status` with the status object. Validation: hash 64 hex, `page`/`pageCount` integers with `0 ≤ page < pageCount ≤ 5000`, `bytes` a `Uint8Array` ≤ 150 MB.
  - Preload: `window.learnSomething.pageTranslation = { open, setPage, retry, read, onStatus(handler) => unsubscribe }`, present only when main reports the feature enabled (`learn:pt-enabled` invoke → boolean).

- [ ] **Step 1: Write failing tests**: server — `onModelActivity` receives `1` then `0` around a demo-mode `/api/chat` request, and `0` after an aborted request; bridge — handlers reject an untrusted sender, a hash `"../../x"`, `page: -1`, `page: 1.5`, `page ≥ pageCount`, and forward valid calls to a fake controller.
- [ ] **Step 2: Run** — FAIL.
- [ ] **Step 3: Implement**: in `main.cjs` start the controller only if `loadPdf2zhConfig(dirname(process.execPath))` returns a config; `isBusy = () => activeModelRequests > 0` and call `controller.kick()` when the count drops to 0; `isVisible = () => window && window.isVisible() && !window.isMinimized()`, `kick()` on `restore`/`show`; `await controller.dispose()` in `shutdown()` before stopping Ollama; store directory `join(profile, 'PageTranslations')`.
- [ ] **Step 4: Run** the full suite `pnpm test` — all pass; `tsc -b` — exit 0.
- [ ] **Step 5: Commit** — "Page translation: main-process wiring and IPC".

### Task 6: Reader toggle and translated page view

**Files:**
- Create: `outputs/client/src/domain/page-translation.ts`
- Create: `outputs/client/src/components/TranslatedPage.tsx`
- Modify: `outputs/client/src/adapters/desktop.ts` (types)
- Modify: `outputs/client/src/components/DocumentReader.tsx` (state, effects, render branch)
- Modify: `outputs/client/src/components/ReaderToolbar.tsx` (toggle + status + background switch)
- Modify: `outputs/client/src/i18n/messages.ts`, `outputs/client/src/i18n/traditional.ts`
- Test: `outputs/client/tests/page-translation-reader.test.ts`

**Interfaces:**
- Consumes: preload `pageTranslation` (Task 5); `loadPdfDocument(bytes, signal)` from `src/adapters/documents.ts`; `getDocumentBytes(id)` from `src/adapters/storage.ts`.
- Produces:
  - `shouldAutoTranslate(pages: { text: string }[]): boolean` — false when CJK letters > 50 % of all letters.
  - `documentHash(bytes: Uint8Array): Promise<string>` — SHA-256 hex via `crypto.subtle`.
  - `pageStatus(status, page): 'done' | 'running' | 'queued' | 'failed' | 'stopped'`.
  - `loadBackgroundTranslation(): boolean` / `saveBackgroundTranslation(value: boolean)` — localStorage key `page-translation-background`, default `true`.
  - `<TranslatedPage bytes={Uint8Array} pageNumber={number} availableWidth={number} zoom={number} />` — renders that page of the batch PDF to a canvas (scale from width × zoom × devicePixelRatio), destroys the loading task on unmount.
  - `ReaderToolbar` prop `translation?: { active: boolean; status: string; background: boolean; onToggle(): void; onRetry(): void; onBackground(value: boolean): void }` — the 原文｜譯文 segmented button is shown only when the prop is present (PDF kind and bridge available).

- [ ] **Step 1: Write failing tests** (pure functions + toolbar render with `renderToStaticMarkup`): `shouldAutoTranslate` false for mostly-Chinese pages and true for English with a few Chinese words; `documentHash` of `"abc"` equals `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`; `pageStatus` maps running/failed/done/stopped; toolbar without `translation` has no 譯文 button, with it renders a pressed state matching `active`.
- [ ] **Step 2: Run** — FAIL.
- [ ] **Step 3: Implement**: DocumentReader keeps `translated` (boolean), `hash`, `status`, `pageBytes`; on PDF load (bridge present) computes the hash from the bytes it already reads and calls `open`; on `pageIndex` change calls `setPage(hash, pageIndex, { auto: background && shouldAutoTranslate(source.pages) })`; when `translated` is on, the viewport shows `TranslatedPage` for the current page if `read()` returns bytes, otherwise the normal page with an overlay showing 翻譯中／排隊中／翻譯失敗（重試）; page navigation keeps working through the existing toolbar. Annotation, figure selection and quick translation are not attached to `TranslatedPage`. UI strings (zh-CN key → en / zh-TW): `原文`→Original/原文, `译文`→Translation/譯文, `正在翻译这一页…`→Translating this page…/正在翻譯這一頁…, `排队翻译中…`→Queued for translation…/排隊翻譯中…, `这一页翻译失败`→This page failed to translate/這一頁翻譯失敗, `重试`→Retry/重試, `背景预先翻译`→Translate ahead in the background/背景預先翻譯, `已暂停自动翻译（翻译程序多次结束）`→Auto-translation paused (the translator stopped repeatedly)/已暫停自動翻譯（翻譯程式多次結束）.
- [ ] **Step 4: Run** `pnpm test` and `tsc -b` — all pass, exit 0.
- [ ] **Step 5: Commit** — "Page translation: reader toggle and translated page view".

### Task 7: Docs, build and end-to-end check

**Files:**
- Modify: root `README.md` (feature, config file, where files live, how to turn off), root `CHANGELOG.md` via build script `-Note`

- [ ] **Step 1: Build** (Eatastar closed): `powershell -ExecutionPolicy Bypass -File scripts\build-eatastar.ps1 -Bump minor -Note "PDF 原文｜譯文切換與滾動式背景翻譯（pdf2zh 常駐 worker，目前頁＋後 4 頁）"` — expect `已部署到 …apps\eatastar`.
- [ ] **Step 2: End-to-end check** in the desktop app with `attention-is-all-you-need-1706.03762.pdf`: open on p.1 → within ~60 s pages 1–3 show 已翻好; go to p.3 → toggle 譯文 shows Chinese p.3 with layout; ask a chat question while translating → answer starts within one paragraph's time; minimize → `startup.log` shows no new batch; reopen app → translated pages appear without new batches. Verify `nvidia-smi` shows one model (`/api/ps`).
- [ ] **Step 3: Commit** Eatastar release commit "Release v1.4.0"; run `scripts\export-patches.ps1`; commit root repo (README, CHANGELOG, patches).
