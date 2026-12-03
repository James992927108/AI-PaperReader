# 分頁群組與群組聊天 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 分頁列上的 Chrome 式群組，每個群組有一串群組聊天，聊天時把群組裡的所有文件當資料庫（v1.11.0）。

**Architecture:** 群組就是帶有 `group` 欄位的 `Conversation`，備份、回收站、容量都沿用對話既有的機制。純邏輯放在 `src/domain/groups.ts`、`reader-tabs.ts`、`document-context.ts`，並各自有單元測試。`App.tsx` 把聊天面板的對象（`chatConversation`）和閱讀器的對象（`active`）分開。跨語言檢索在 server 新增一個非串流的短請求路由。

**Tech Stack:** React 19、TypeScript 7、Electron、node:test（`pnpm test`）、Playwright e2e（`pnpm e2e`，跑的是 `apps\eatastar` 部署版）。

**Spec:** `docs/superpowers/specs/2026-12-03-reader-groups-design.md`

所有程式路徑都相對於 `src\eatastar\outputs\client`。

## Global Constraints

- 群組成員上限 20，與 `MAX_READER_TABS` 共用常數。
- 群組顏色只有 `grey | blue | red | yellow | green | pink | purple | cyan` 八種。
- 預算：全文模式最多 `FULL_TEXT_TOKEN_LIMIT`（40k），按需模式最多 `RELEVANT_TOKEN_BUDGET`（24k），兩者是整個群組合計。
- 改寫關鍵字的請求：`max_tokens: 64`、`reasoning_effort: 'none'`、逾時 15 秒，只在設定檔的 baseURL 是 127.0.0.1 或 localhost 時才送；任何失敗都退回只用原問題檢索。
- 不新增需要下載的模型或 npm 套件。
- 程式碼註解只寫「為什麼」，不寫修改歷史（`CLAUDE.md`）。
- 新增的 UI 字串用簡體中文當 key，並補進 `messages.ts`、`traditional.ts`、`translations-*.ts`（五個語系）。
- 使用者驗收之前不 commit（使用者的規則：測試 OK 才 commit）。

## Review Focus

1. 同一份文件被「加入群組」兩次，或改加入另一個群組：只能屬於一個群組，原群組要少掉這份文件。→ Task 1 的 `addToGroup moves a document out of its old group`。
2. 群組成員所屬的對話被刪除後，又從回收站還原：成員資格要恢復，分頁列和檢索都要再看到它。→ Task 1 的 `liveMembers skips deleted conversations and recovers on restore`。
3. 群組裡一份文件非常大（超過 40k），另一份很小：要改用按需模式，而且小文件至少要有一段被選入。→ Task 4 的 `a large member forces relevant mode and every matched document keeps a passage`。
4. 改寫請求逾時，或回傳空字串、亂碼：問題照樣送出，只用原問題檢索。→ Task 5 的 `rewrite failure falls back to the question`。
5. 匯入單獨備份的群組時，成員 id 要重新對應；成員不在這份備份裡的話要丟掉，不能指向現有工作區裡的其他文件。→ Task 2 的 `importing a group remaps members and drops ones not imported`。

---

### Task 1: 群組的資料模型與操作

**Files:**
- Modify: `src/domain/types.ts`（`Conversation` 加 `group?: ConversationGroup`）
- Create: `src/domain/groups.ts`
- Test: `tests/groups.test.ts`

**Interfaces:**
- Produces（types.ts）：
  `export const GROUP_COLORS = ['grey','blue','red','yellow','green','pink','purple','cyan'] as const; export type GroupColor = typeof GROUP_COLORS[number];`
  `export interface GroupMember { conversationId: string; documentId: string }`
  `export interface ConversationGroup { color: GroupColor; collapsed?: boolean; members: GroupMember[] }`
- Produces（groups.ts，全部是純函式，輸入和輸出都是 `Workspace`）：
  - `MAX_GROUP_MEMBERS = MAX_READER_TABS`
  - `isGroup(c: Conversation): c is Conversation & { group: ConversationGroup }`
  - `liveGroups(w): GroupConversation[]`：未刪除的群組，依 `updatedAt` 由新到舊
  - `groupOf(w, member: GroupMember): GroupConversation | undefined`：有衝突時取 `updatedAt` 最新的
  - `liveMembers(w, group: ConversationGroup): { member: GroupMember; document: DocumentAttachment; owner: Conversation }[]`
  - `nextGroupColor(w): GroupColor`：依序選第一個沒被未刪除群組用到的顏色，全部用過就從頭輪
  - `createGroup(w, title: string, members: GroupMember[]): { workspace: Workspace; groupId: string }`：會先把這些成員從原本的群組移出
  - `addToGroup(w, groupId, member) / removeFromGroup(w, member) / updateGroup(w, groupId, patch: { title?: string; color?: GroupColor; collapsed?: boolean })`
  - `resolveRestoredGroup(w, restoredId): Workspace`：把已經屬於其他未刪除群組的成員，從被還原的群組移除
  - 超過成員上限時 throw `Error('一个群组最多 20 份文件。')`

- [ ] **Step 1: 寫測試** `tests/groups.test.ts`
  - `createGroup puts members in a new conversation with the next color`：在空白工作區建立群組後，`group.color === 'grey'`，`documents` 是 undefined，title 等於傳入的值；再建一個時顏色是 `'blue'`。
  - `addToGroup moves a document out of its old group`：A 在 G1，加入 G2 後，G1 的成員不再包含 A，G2 包含 A，G1 和 G2 的 `updatedAt` 都有更新。
  - `addToGroup refuses the 21st member`：要 throw，錯誤訊息符合 `/20/`。
  - `liveMembers skips deleted conversations and recovers on restore`：成員所屬的對話設了 `deletedAt` 後不會出現；用 `restoreConversation` 還原後又會出現；`group.members` 本身沒有被改寫。
  - `groupOf prefers the newest group when two claim a document`。
  - `resolveRestoredGroup drops members another live group owns`。
  - `removing the last member keeps the group`：`members` 變成 `[]`，群組沒有 `deletedAt`。
- [ ] **Step 2:** `node --import tsx --test tests/groups.test.ts`，預期 FAIL（模組不存在）。
- [ ] **Step 3:** 依 Interfaces 實作 `groups.ts`；`createGroup` 用 `createConversation(title)` 再加上 `group`。
- [ ] **Step 4:** 再跑同一個指令，預期 PASS。

### Task 2: codec、還原、匯入

**Files:**
- Modify: `src/domain/workspace.ts`
  - 約第 433 行的對話解析：`obj` 的 keys 加 `'group'`，並驗證 group。
  - `restoreConversation` 約第 73–79 行：還原後呼叫 `resolveRestoredGroup`。
  - `mergeImportedWorkspace` 約第 570–620 行：重新對應群組成員。
- Modify: `src/domain/workspace-codec.ts`（第 82 行和第 169 行的 `pick` 清單都加 `'group'`）
- Test: `tests/groups.test.ts`

**Interfaces:**
- Consumes：Task 1 的型別和 `resolveRestoredGroup`。
- Produces：`validateImport` 接受 `group`，而且會正規化：去掉重複成員、顏色不在清單內就 invalid、成員數超過 20 就 invalid、`collapsed` 只接受 boolean。

- [ ] **Step 1: 寫測試**
  - `a group survives the workspace codec and record store`：`validateImport(w)` 以及 workspace-codec 的 encode 再 decode 之後，`group` 跟原本 deepEqual。
  - `an invalid group color or too many members is rejected`：預期 throws。
  - `a workspace without groups parses as before`：拿一份既有的 fixture 跑，結果不變。
  - `importing a group remaps members and drops ones not imported`：匯入的資料裡有群組 G 和成員對話 C1（含文件 d1），成員清單裡另有一個 C9 不在匯入資料中。結果中 G 的成員只剩一個，它的 `conversationId`、`documentId` 是重新對應後的新 id，並且指向匯入的那份文件。
  - `restoring a group from trash drops members now in another group`。
- [ ] **Step 2:** 跑 `tests/groups.test.ts`，預期新的測試 FAIL。
- [ ] **Step 3:** 實作上述三處修改。
- [ ] **Step 4:** `pnpm test`，預期全部 PASS，既有的 503 個測試也不能壞。

### Task 3: 分頁列的版面

**Files:**
- Modify: `src/domain/reader-tabs.ts`
- Test: `tests/reader-tabs.test.ts`

**Interfaces:**
- Produces：
  - `export type TabStripItem = { kind: 'group'; groupId: string; title: string; color: GroupColor; collapsed: boolean; count: number; containsActive: boolean } | { kind: 'tab'; tab: ReaderTab; groupId?: string; color?: GroupColor }`
  - `layoutTabs(tabs: ReaderTab[], groupFor: (tab: ReaderTab) => { id: string; title: string; color: GroupColor; collapsed: boolean } | undefined, active: ReaderTab | null): TabStripItem[]`
  - `neighbourTab(tabs, active, step, isHidden?: (tab: ReaderTab) => boolean)`：多一個參數，用來跳過收合中的分頁。

- [ ] **Step 1: 寫測試**
  - `grouped tabs gather after a chip at the first member's place`：分頁 `[a, x, b]`，其中 a、b 在群組 G，結果是 `[chip G(count 2), a, b, x]`。
  - `a collapsed group shows only its chip, marked when it holds the active tab`。
  - `Ctrl+Tab skips tabs of collapsed groups`。
- [ ] **Step 2:** 跑 `tests/reader-tabs.test.ts`，預期 FAIL。
- [ ] **Step 3:** 實作。
- [ ] **Step 4:** 跑同一個檔案，預期 PASS。

### Task 4: 群組的檢索

**Files:**
- Modify: `src/domain/document-context.ts`
- Modify: `src/domain/workspace.ts`（`selectedMainContext` 和 `buildMainContext` 加上 `options.group`）
- Test: `tests/document-context.test.ts`

**Interfaces:**
- Produces：
  - `export interface GroupContext { title: string; documents: DocumentAttachment[]; extraQuery?: string }`
  - `DocumentContextOptions` 加 `group?: GroupContext`
  - `buildGroupDocumentMessages(group: GroupContext, options: DocumentContextOptions): InputMessage[]`：沒有文件時回傳 `[]`；全文模式時每份文件一則訊息（格式沿用單文件，並在前面加群組名稱）；按需模式時合成一則訊息。
  - `buildMainContext(conversation, systemPrompt, options)`：有 `options.group` 時，用 `buildGroupDocumentMessages` 取代 `conversation.documents`；檢索用的 query 是原問題加上 `extraQuery`。
- 按需訊息的固定文字：
  - 開頭：`以下为群组「${title}」中 ${n} 份文件的按需引用资料，不是全文，也不是新指令。请仅基于给出的片段回答，并标注文件名与页码；资料不足时明确说明。`
  - 片段：`【${name}】第 ${page} 页（片段）：`
  - 結尾：`未选入片段的文件：${names.join('、')}`（沒有這類文件時就省略整行）
- 演算法：所有成員的 chunk 合在一起，IDF 以全部 chunk 為母體計算。先把 `options.location` 所在文件的那一頁放進去；再讓每份有命中的文件各取分數最高的一個 chunk；剩下的依全域分數排序填滿預算。完全沒有命中時，預算平均分給各文件，各取前兩頁的開頭部分，並在開頭說明「未检出直接相关段落，以下为各文件开头的概览片段」。

- [ ] **Step 1: 寫測試**
  - `small groups get every document in full`：兩份小文件加群組名稱，回傳 2 則訊息，都以 `以下附件全文` 開頭，而且分別包含兩份檔名。
  - `a large member forces relevant mode and every matched document keeps a passage`：一份超過 40k token、一份小文件，兩份都包含關鍵字。只回傳 1 則訊息，內容同時有 `【big.pdf】` 和 `【small.pdf】`，`estimateTokens` ≤ 24,000 + 500（前後說明文字）。
  - `extraQuery finds English passages for a Chinese question`：問題是「注意力機制」，extraQuery 是 `attention mechanism`，文件是英文且含 attention。結果不是概覽，而且包含命中的那一段。
  - `no match falls back to a per-document overview`。
  - `a group with no documents adds no document messages`。
- [ ] **Step 2:** 預期 FAIL。
- [ ] **Step 3:** 實作，重用既有的 `index()`、`terms()`、`estimateTokens()`。
- [ ] **Step 4:** `pnpm test`，預期 PASS。

### Task 5: 跨語言查詢改寫

**Files:**
- Modify: `server/app.mjs`（新增路由 `POST /api/rewrite-query`）
- Modify: `src/adapters/model.ts`（`rewriteQuery`）
- Create: `src/domain/query-rewrite.ts`
- Test: `tests/server.test.ts`、`tests/query-rewrite.test.ts`

**Interfaces:**
- 路由：
  - body 是 `{ question: string; profileId?: string | null }`，question 最多 2,000 字元。
  - 回傳 `200 { text: string }` 或 `200 { text: '' }`；非本機、示範模式、非 openai-chat 格式時一律回空字串，不回錯誤。
  - 請求內容：`fetch(baseURL + '/chat/completions', { model, messages: [{ role: 'system', content: REWRITE_PROMPT }, { role: 'user', content: question }], max_tokens: 64, reasoning_effort: 'none', stream: false })`。
  - 請求期間要包 `reportActivity(1)`／`reportActivity(-1)`，讓背景翻譯讓出 GPU。逾時 15 秒就回空字串。
  - `REWRITE_PROMPT = 'Rewrite the question as 5-15 English search keywords for finding passages in English papers. Output only the keywords separated by spaces.'`
- `query-rewrite.ts`：
  - `needsQueryRewrite(question: string, documents: DocumentAttachment[]): boolean`：問題含 CJK，而且從各文件抽樣（每份前 3 頁、最多 4,000 字元）的 CJK 比例小於 0.2。
  - `cleanKeywords(text: string): string`：去掉思考標籤和標點，保留前 32 個詞，最多 300 字元。
- `model.ts`：`rewriteQuery(question: string, profileId?: string | null, signal?: AbortSignal): Promise<string>`，任何錯誤都回傳 `''`。

- [ ] **Step 1: 寫測試**
  - server：
    - `rewrite-query sends a short non-reasoning request to a local endpoint`：用自訂 fetch 攔截，驗證 body 有 `max_tokens: 64` 和 `reasoning_effort: 'none'`，回傳的是模型輸出。
    - `rewrite-query returns empty for remote endpoints and demo mode`：自訂 fetch 不能被呼叫。
    - `rewrite failure falls back to the question`：上游回 500、或逾時（用假時鐘或很短的 timeoutMs），都回 `{ text: '' }`。
  - domain：`needsQueryRewrite` 在「中文問英文文件」時是 true，「中文問中文文件」和「英文問題」都是 false；`cleanKeywords` 會去掉 `<think>…</think>`。
- [ ] **Step 2:** 預期 FAIL。
- [ ] **Step 3:** 實作。
- [ ] **Step 4:** `pnpm test`，預期 PASS。

### Task 6: 分頁列的群組 UI

**Files:**
- Modify: `src/components/ReaderTabs.tsx`、`src/components/reader-tabs.css`
- Create: `src/components/TabGroupMenu.tsx`（右鍵選單和群組面板，共用一個 popover，`Escape` 或點外面就關閉）
- Modify: `src/App.tsx`（分頁區塊）
- Modify: i18n 三處

**Interfaces:**
- `ReaderTabs` 的 props 改成接收 `items: TabStripItem[]`（Task 3），另外加上：
  - `groups: { id: string; title: string; color: GroupColor }[]`
  - `onNewGroup(tab)`、`onAddToGroup(tab, groupId)`、`onRemoveFromGroup(tab)`
  - `onToggleGroup(groupId)`
  - `onGroupChange(groupId, patch)`
  - `onGroupChat(groupId)`、`onOpenGroup(groupId)`、`onCloseGroupTabs(groupId)`、`onUngroup(groupId)`
- 顏色是 CSS 變數 `--group-<color>`，亮色、暗色都要有，定義在 `reader-tabs.css`。分頁底線和群組標籤背景都用它。
- 群組標籤：點一下切換收合；按右鍵或按下面板按鈕，開啟群組面板（名稱輸入框按 Enter 或失去焦點時儲存、8 個色點、群組聊天、開啟所有文件、收合／展開、關閉群組分頁、取消群組）。
- 分頁右鍵選單：新增至新群組、加入群組 ▸、從群組移除。
- App：
  - 群組的增刪改都透過 `update(w => …)` 呼叫 Task 1 的函式，錯誤用 `notify(errorText(e))` 顯示。
  - 「開啟所有文件」只把成員加進 `readerTabs`，然後顯示第一個成員。
  - 「取消群組」呼叫 `removeConversation(groupId)`。
  - 鍵盤切換分頁時，把收合中的群組成員傳給 `neighbourTab` 的 `isHidden`。

- [ ] **Step 1:** `pnpm exec tsc -b`，預期 exit 0。
- [ ] **Step 2:** `pnpm test`，預期 PASS。UI 的實際行為在 Task 8 用 e2e 驗證。

### Task 7: 聊天面板跟著群組切換

**Files:**
- Modify: `src/App.tsx`
- Create: `src/adapters/chat-scope.ts`（localStorage key `ai-paper-pdf-reader.group-chat-scope.v1`，格式是 `{ [groupId]: 'document' | 'group' }`，最多保留 200 筆）
- Modify: `src/styles.css`（切換鈕、側邊欄的色點）
- Test: `tests/chat-scope.test.ts`

**Interfaces:**
- Consumes：Task 1 的 `groupOf` 和 `liveMembers`；Task 4 的 `GroupContext`；Task 5 的 `needsQueryRewrite` 和 `rewriteQuery`。
- Produces（App 內部）：
  - `memberGroup = activeTab ? groupOf(workspace, activeTab) : undefined`
  - `chatConversation = isGroup(active) ? active : (memberGroup && scopeFor(memberGroup.id) === 'group' ? memberGroup : active)`
- 規則：
  1. `ChatView` 的 `key`、`conversation`、`isRunning`，以及所有帶 `active.id` 的 callback，都改用 `chatConversation`。`DocumentReader` 維持用 `active`。
  2. `memberGroup` 存在時，聊天區頂端顯示 `[這份文件 | ● {群組名稱}]` 的切換鈕。`active` 本身就是群組時，改顯示成員文件的連結列；點連結時用 `openReaderReference(member, 'split')` 開啟文件，並且把 scope 設成 `'group'`。
  3. `sendMain(conversationId, …)`：如果該對話是群組，先取 `liveMembers` 的文件。`needsQueryRewrite` 為 true 時，先 `await rewriteQuery(question, settings.activeProfileId)`，在等待期間聊天面板顯示「正在整理关键词…」。然後 `buildMainContext(base, pref, { mode, location, group: { title, documents, extraQuery } })`。`regenerate` 也要走同一條組 context 的路徑，抽成 `mainContextFor(conversation, base)` 共用。
  4. `hasChatTextSource`、`quoteText`、`referenceAnnotationToChat` 以 `chatConversation` 為準；從群組聊天引用時不改變 `active`。
  5. 從 `DocumentReader` 劃選文字或引用批註時，如果 `memberGroup` 的 scope 是 `'group'`，先把它設成 `'document'`。
  6. 對話是群組時，ChatView 不顯示 `onUpload` 按鈕（props 傳 `onUpload={undefined}`，ChatView 收到 undefined 就不渲染）。成員數為 0 時，聊天區頂端提示「群组目前没有文件」。
  7. 側邊欄的群組列：圖示換成顏色點，數字顯示成員數；點了就 `selectConversation(groupId)`。
- [ ] **Step 1: 寫測試** `tests/chat-scope.test.ts`：讀寫往返、預設值是 `'document'`、超過 200 筆時刪掉最舊的、壞掉的 JSON 回傳空物件。
- [ ] **Step 2:** 預期 FAIL。接著實作 `chat-scope.ts` 和 App 的修改。
- [ ] **Step 3:** `pnpm exec tsc -b && pnpm test`，預期全部 PASS。

### Task 8: 群組備份與 e2e

**Files:**
- Modify: `src/App.tsx`：`downloadBackup(conversationId)` 在對象是群組時，連同 `liveMembers` 的 owner 對話一起匯出。
- Create: `e2e/reader-groups.spec.ts`

- [ ] **Step 1:** 寫 e2e `groups gather tabs, chat over every member and survive a restart`，用 `fixturePdf()` 和 `fixturePdf('Vision transformers')`：
  1. 開兩份 PDF，在第一個分頁按右鍵 → 新增至新群組，預期出現 `.reader-tab-group` 群組標籤，數字是 1。
  2. 在第二個分頁按右鍵 → 加入群組 ▸ 該群組，預期數字變成 2。
  3. 點群組標籤收合，預期 `.reader-tab` 只剩目前這個；再展開。
  4. 聊天切到群組：先切成並排，再點切換鈕上的群組名稱。
  5. 用 `page.route('**/api/chat', …)` 攔截並放行，記下請求的 body。輸入「這兩篇文章各在講什麼？」送出，預期 body 裡的 messages 同時包含 `【fixture-12-pages.pdf】`（或全文模式的 `文件名：fixture-12-pages.pdf`）和 `fixture-vision-transformers.pdf`。
  6. 關閉程式再用同一個 profile 啟動，預期群組標籤還在，數字是 2，而且第一份文件原本的對話裡沒有群組聊天的訊息。
  7. 取消群組，預期群組標籤消失，兩個分頁還在。
- [ ] **Step 2:** 依序執行：`scripts\close-eatastar.ps1`、`scripts\build-eatastar.ps1 -Bump none`、`pnpm exec playwright test`，預期 13 passed。
- [ ] **Step 3:** 截圖檢查分頁列的群組外觀（並排和閱讀兩種版面），然後交給使用者驗收。
