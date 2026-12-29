# che-line-mcp

這個 Claude Code 外掛讓 Claude 查詢你存在這台 Mac 上的 LINE 聊天記錄，並擷取你已經在 LINE 裡打開的聊天室。它啟動本機的 `CheLineMCP --exports`。啟動時不開啟、不操作 LINE，也不要求權限。

需要 macOS 15 以上。

## 安裝

```bash
/plugin marketplace add PsychQuant/che-msg
/plugin install che-line-mcp@che-msg
```

重新啟動 Claude Code。第一次啟動時，外掛會在背景下載執行檔 `CheLineMCP` 0.12.0 到 `~/bin`，並核對它的 sha256。它來自 che-msg 的 v0.12.0 發行版，已簽章並經 Apple 公證。下載若還沒完成，Claude Code 會顯示 LINE 沒有啟動。過一分鐘再用 `/mcp` 重新連線即可。

查詢已保存的聊天記錄不需要權限。要用 `download_chat_history` 或 `search_chat_list`，請先完成下一節的設定。

## 設定權限（一次）

外掛不會替你要求權限。執行檔下載完成後，請自己在終端機執行：

```bash
~/bin/CheLineMCP --setup
~/bin/CheLineMCP --check-accessibility
```

- `--setup` 向 macOS 要求控制 LINE 的權限。macOS 27.3 起只要求控制 LINE，較舊的 macOS 使用「輔助使用」。沒有出現系統提示時，請照[伺服器說明](../../che-line-mcp/README.md#從-mcp-下載聊天室)手動加入。
- `--check-accessibility` 只檢查，不要求權限。`status` 是 `granted` 才表示已核准。
- 權限可能依執行它的程式而不同。在終端機核准後，Claude Code 裡的工具仍回報沒有權限時，請在 Claude Code 裡執行同樣的兩行。
- `~/bin/CheLineMCP` 更新之後，權限是否還在，請再執行一次 `--check-accessibility` 確認。不是 `granted` 時，重做 `--setup`。

## 七項工具

- `download_chat_history` 只擷取已載入的片段。聊天室要先在 LINE 裡打開。傳入 `{"chat_title":"讀書會"}` 指定完整名稱（群組不必寫人數），也可傳入 `{}` 使用唯一開啟的聊天室。沒有打開時不擷取：請打開它，回到原本的 App，再試一次。**程式不會自行切換聊天室**，因為那會讓 LINE 跳到前景，也可能顯示已讀。
- `search_chat_list` 用名稱的一部分搜尋 LINE 的聊天清單，例如 `{"query":"小晴"}`，回傳聊天室的名稱。要下載時，先在 LINE 裡打開那個聊天室，再把名稱交給 `chat_title`。`whole_name` 為 `false` 表示名稱可能被截短了，請只打開那個聊天室，再不指定名稱下載。只讀清單，不切換，不觸發已讀。LINE 有些列不提供名稱，`unreadable_row_count` 不是 0 時，找不到不代表沒有這個聊天室。
- `get_chats`、`get_chat`、`search_chats`、`get_chat_history`、`search_messages` 只讀取本機已保存的資料。查詢內容會傳給呼叫工具的用戶端。

下載時 LINE 須保持在背景，且視窗未隱藏或縮小。`search_chat_list` 不要求 LINE 在背景。工具不會使用滑鼠、送按鍵或打開儲存視窗。無法唯一核對對話或內容不足時會明確回報限制，不保證完整歷史。原生資料庫直讀與較早的 `che-archive-lines` 外掛均不會作為備援。

自訂來源可直接用 `CheLineMCP --exports /絕對路徑/chat.txt` 啟動唯讀模式。

## 外掛啟動哪一個執行檔

`bin/che-line-mcp-wrapper.sh` 依這個順序，使用第一個找到的：

1. 環境變數 `CHE_LINE_MCP_BINARY` 指定的絕對路徑。它不能執行時，外掛會停下來說明，不改用別的。
2. 外掛資料夾裡的 `server/CheLineMCP`（本機壓縮檔附的）。
3. `~/bin/CheLineMCP`，也就是外掛下載的那一份。
4. 你自己建置或放置的執行檔，依序是：外掛所在的 che-msg 專案的 `che-line-mcp/.build/release/CheLineMCP`、`/usr/local/bin/CheLineMCP`、`~/.local/bin/CheLineMCP`、`~/Developer/che-msg/che-line-mcp/.build/release/CheLineMCP`。
5. 都沒有時，下載外掛指定的版本（`DESIRED_VERSION`，現在是 v0.12.0）。

外掛只會更新第 3 項，其他位置的檔案都不會被取代。用到第 1、2、4 項時不下載。

- **只安裝核對過的檔案。** 外掛記著發行檔的 sha256（`SHA256_PIN`）。下載的檔案不符就刪除，原有的執行檔保留。外掛沒有這個版本的 sha256 時，不下載任何東西。
- **下載在背景進行。** 已有執行檔時，先啟動它，新版在下載完成後的下一次啟動才使用。什麼都沒有時，外掛等 3 秒，還沒下載完就停下來說明，下載會繼續。中斷的下載會在下次啟動時接續。想在第一次啟動時等久一點，把 `CHE_LINE_MCP_INSTALL_WAIT` 設成秒數，最多 600。Claude Code 也要願意等那麼久才有用（`MCP_TIMEOUT`）。
- **下載用的檔案**在 `~/bin/.che-line-mcp-download`，只有你能開啟，裡面有記錄檔 `CheLineMCP.log`。
- **較新的執行檔會保留。** 版本記在 `~/bin/.CheLineMCP.version`。記錄的版本比外掛指定的新，就不下載。記錄遺失，或不是 `x.y.z` 的形式時，會重新下載。

## LINE 沒有啟動時

外掛會把原因回覆給 Claude Code，也寫到 stderr：

- **「… is not installed yet: it is downloading in the background」**：還在下載。過一分鐘用 `/mcp` 重新連線。
- **「… could not be installed: …」**：訊息會說明原因，例如沒有網路、發行版沒有這個檔案、sha256 不符、外掛沒有這個版本的 sha256，或無法寫入 `~/bin`。用 `/mcp` 再試一次，或照下一節手動安裝。
- **「CHE_LINE_MCP_BINARY is not the absolute path of an executable file」**：改正或移除這個環境變數，再重新啟動 Claude Code。
- **「The che-line-mcp plugin is incomplete」**：重新安裝外掛。

已有執行檔時，即使新版下載失敗，也會啟動原有的，Claude Code 不會顯示失敗。原因在上述的記錄檔裡。還沒開始就被拒絕的下載沒有記錄檔，原因只在 Claude Code 的 MCP 記錄裡。

`/mcp` 是否顯示原因，依 Claude Code 的版本而定（[#59](https://github.com/PsychQuant/che-msg/issues/59)），有些只顯示 `CONNECTION_CLOSED`。MCP 記錄裡一定有，在 `Server stderr:` 那一項。它是 `~/Library/Caches/claude-cli-nodejs/<專案>/mcp-logs-plugin-che-line-mcp-line/` 裡最新的檔案，`<專案>` 是啟動 Claude Code 的資料夾路徑，其中的 `/` 和 `.` 都換成 `-`。回覆原因需要 `jq` 1.7 以上，macOS 26 已內建。較舊的 macOS 請先用 `jq --version` 確認，沒有或太舊時用 `brew install jq` 安裝。

## 手動安裝（Manual install）

先下載到旁邊，再核對：

```bash
mkdir -p ~/bin
curl -fL -C - https://github.com/PsychQuant/che-msg/releases/download/v0.12.0/CheLineMCP -o ~/bin/CheLineMCP.new
shasum -a 256 ~/bin/CheLineMCP.new
```

`shasum` 印出的值，必須和外掛 `bin/che-line-mcp-wrapper.sh` 裡的 `SHA256_PIN` 相同，發行頁上 `CheLineMCP` 的 sha256 也是同一個值。不同時，刪除 `~/bin/CheLineMCP.new` 重新下載。相同才移到定位，並記下版本：

```bash
chmod +x ~/bin/CheLineMCP.new
xattr -dr com.apple.quarantine ~/bin/CheLineMCP.new
mv ~/bin/CheLineMCP.new ~/bin/CheLineMCP
echo 0.12.0 > ~/bin/.CheLineMCP.version
```

最後一行記下安裝的版本。沒有它，外掛下次啟動時會重新下載。

## 從原始碼建置

需要 Swift 6 與 macOS 27.3 以上的 SDK。在 che-msg 專案的根目錄執行：

```sh
(cd che-line-mcp && swift build -c release --disable-automatic-resolution)
che-line-mcp/.build/release/CheLineMCP --setup
che-line-mcp/.build/release/CheLineMCP --check-accessibility
CHE_LINE_MCP_BINARY="$PWD/che-line-mcp/.build/release/CheLineMCP" claude --plugin-dir ./plugins/che-line-mcp
```

指定 `CHE_LINE_MCP_BINARY`，是因為 `~/bin/CheLineMCP` 存在時會排在建置的執行檔前面。

## 從本機壓縮檔使用

壓縮檔由 che-msg 專案的 `che-line-mcp/Tools/package_plugin.py` 產生，附有執行檔，所以不下載。它適用於檔名標示的處理器架構，不包含任何聊天室資料。解壓縮後，在包含 `che-line-mcp` 資料夾的位置執行：

```sh
./che-line-mcp/server/CheLineMCP --setup
./che-line-mcp/server/CheLineMCP --check-accessibility
claude --plugin-dir ./che-line-mcp
```

## 版本

外掛版本 0.7.0，指定 `CheLineMCP` 0.12.0，隨 che-msg 的 v0.12.0 發行。改了什麼見 [CHANGELOG.md](CHANGELOG.md)。伺服器的完整說明見專案的 [che-line-mcp/README.md](../../che-line-mcp/README.md)。
