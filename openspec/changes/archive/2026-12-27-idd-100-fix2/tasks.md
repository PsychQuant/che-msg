## 1. 別名

- [x] 1.1 Aliases are recorded only from a single live search result：Example「who may replace an alias」「a search finds another chat than the alias names」「one chat found among unreadable records」「a search while TDLib catches up」「what one search records」各有測試；以 `swift test --filter 'ChatCacheStoreTests|ChatCacheToolTests'` 驗證
- [x] 1.2 Aliases answer only searches that find nothing：Example「the chat of another account is not returned」有測試；同一個指令驗證
- [x] 1.3 Cache note in results：`conflicting-alias` 的位置與首行由 1.1 的測試驗證

## 2. 已讀位置

- [x] 2.1 The last-read mark advances only over messages the server returned：Example「the mark another call left」「two first calls」「a backlog of ten thousand」「the state during a read」各有測試；以 `swift test --filter 'ChatCacheStoreTests|ChatCacheToolTests|LastReadWindowTests|TDLibSyncStateTests'` 驗證
- [x] 2.2 since_last_read limits history to messages after the last-read mark，以及 `get_chat_history` MCP tool supports filtering and auto-pagination：`allow_gap` 的參數規則與十個屬性有測試；以 `swift test --filter 'ChatCacheToolTests|ServerDumpChatToolTests'` 驗證

## 3. 快取的檔案

- [x] 3.1 Cache lives in an owner-only directory per account outside every repository：Example「inherited and existing access entries」「a hard link in place of a cache file」「what is refused and what is narrowed」各有測試；以 `swift test --filter ChatCacheStoreTests` 驗證
- [x] 3.2 Cache writes are atomic and serialized across processes：Example「the time is up before the lock is taken」有測試；同一個指令驗證
- [x] 3.3 Cache failures never fail a tool call：Example「what each content of the alias file does」加上兩個很大的版本號；同一個指令驗證
- [x] 3.4 The cache directory is chosen by the logged-in account：規格與已有的 `AccountIdMemoTests` 一致，只保留成功的 `getMe`；以內容審閱確認

## 4. 不能傳送的檔案與文件

- [x] 4.1 Paths are checked before anything is sent：Example「An env file anywhere is refused」加上組合字元；以 `swift test --filter SendFileCheckTests` 驗證
- [x] 4.2 README、CHANGELOG、skill 與工具說明和規格一致；以內容審閱確認
