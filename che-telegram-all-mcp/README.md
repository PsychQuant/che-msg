# che-telegram-all-mcp

Full Telegram client MCP Server powered by [TDLib](https://core.telegram.org/tdlib). Operate Telegram as **your personal account** — read all chats, send messages, manage groups, search history.

> **Looking for the simpler Bot-only version?** See [che-telegram-bot-mcp](../che-telegram-bot-mcp/).

## Bot vs All: What's the difference?

| Feature | `che-telegram-bot-mcp` | `che-telegram-all-mcp` |
|---------|----------------------|----------------------|
| Identity | Bot account | Your personal account |
| Read private chats | No | Yes |
| Read full chat history | No | Yes |
| Search messages | No | Yes |
| Contact list | No | Yes |
| Dependencies | URLSession only | TDLib (~300MB) |
| Auth | Bot token | Phone + verification code |

## Prerequisites

### 1. Get Telegram API Credentials

1. Go to [https://my.telegram.org](https://my.telegram.org)
2. Log in with your phone number
3. Go to **API Development Tools**
4. Create a new application → get `api_id` (number) and `api_hash` (string)

### 2. Build

Runs on macOS 26 or later ([#91](https://github.com/PsychQuant/che-msg/issues/91)). Built and tested with Xcode 27.1 (Swift 6.4); the manifests of the dependency versions in `Package.resolved` need at least Swift 6.0.

> **First build will download ~300MB** of TDLibFramework binary. This is normal.

```bash
git clone https://github.com/PsychQuant/che-msg.git
cd che-msg/che-telegram-all-mcp
swift build -c release
```

Binary location: `.build/release/CheTelegramAllMCP`

## Installation

> **Prefer the plugin.** The [`che-telegram-mcp` plugin](../plugins/che-telegram-mcp/README.md)'s wrapper reads `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` from the Keychain at launch, and from 0.9.0 the server reads `TELEGRAM_PHONE` and `TELEGRAM_2FA_PASSWORD` from the Keychain itself, only while Telegram waits for them. The options below run the server on its own. Keep the phone number and the 2FA password in the Keychain (the plugin README has the commands) rather than in the environment: a process's environment can be read by other processes of the same user (`ps -E`), and a value in `~/.claude.json` or the Claude Desktop config sits there in plain text. To keep the API credentials out of the configuration file, read them from the Keychain at launch ([#97](https://github.com/PsychQuant/che-msg/issues/97)):
>
> ```bash
> claude mcp add che-telegram-all-mcp -s user -- /bin/sh -c \
>   'id=$(security find-generic-password -a che-telegram-all-mcp -s TELEGRAM_API_ID -w) &&
>    hash=$(security find-generic-password -a che-telegram-all-mcp -s TELEGRAM_API_HASH -w) || exit 1
>    TELEGRAM_API_ID=$id TELEGRAM_API_HASH=$hash exec /path/to/che-telegram-all-mcp/.build/release/CheTelegramAllMCP'
> ```
>
> `find-generic-password … -w` prints the stored value for the launcher to read; it never takes a value. If an item is missing or the Keychain is locked, the launcher stops and `security`'s message is in the server's stderr. The launcher keeps the API credentials out of the configuration file; they are still in the server's environment while it runs.

### Option A: Claude Code CLI

```bash
claude mcp add che-telegram-all-mcp \
  -s user \
  -e TELEGRAM_API_ID=12345678 \
  -e TELEGRAM_API_HASH=your_api_hash_here \
  -- /path/to/che-telegram-all-mcp/.build/release/CheTelegramAllMCP
```

> With env vars set, API credentials are auto-configured on startup. You only need to authenticate your phone number once.

### Option B: Edit config directly

Add to `~/.claude.json`:

```json
{
  "mcpServers": {
    "che-telegram-all-mcp": {
      "type": "stdio",
      "command": "/path/to/.build/release/CheTelegramAllMCP",
      "env": {
        "TELEGRAM_API_ID": "12345678",
        "TELEGRAM_API_HASH": "your_api_hash_here"
      }
    }
  }
}
```

### Option C: Claude Desktop

Add to `~/Library/Application Support/Claude/claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "che-telegram-all-mcp": {
      "command": "/path/to/.build/release/CheTelegramAllMCP",
      "env": {
        "TELEGRAM_API_ID": "12345678",
        "TELEGRAM_API_HASH": "your_api_hash_here"
      }
    }
  }
}
```

### Environment Variables

| Variable | Required | Description |
|----------|----------|-------------|
| `TELEGRAM_API_ID` | Yes | Telegram API ID (numeric). Auto-fired when state is `waitingForParameters`. |
| `TELEGRAM_API_HASH` | Yes | Telegram API hash (string). Auto-fired alongside `TELEGRAM_API_ID`. |
| `TELEGRAM_PHONE` | No | Phone number in international format (e.g., `+886912345678`). Auto-fired when state is `waitingForPhoneNumber`. Useful for SSH / remote setup. When unset, the server reads the Keychain item of the same name (account `che-telegram-all-mcp`) at that moment (0.9.0 and later); the `telegram-all` CLI never reads this item. |
| `TELEGRAM_2FA_PASSWORD` | No | 2FA password. Auto-fired when state is `waitingForPassword`. When unset, the server reads the Keychain item of the same name (account `che-telegram-all-mcp`) at that moment (0.9.0 and later). |
| `CHE_TELEGRAM_ALL_IDLE_TIMEOUT` | No | Seconds TDLib may stay idle before the server closes it and releases the lock (default `600`; `0` keeps it open). A non-numeric or negative value falls back to 600 with a warning on stderr. |
| `CHE_TELEGRAM_ALL_EXPORT_ROOT` | No | Directory `dump_chat_to_markdown` may write into ([#21](https://github.com/PsychQuant/che-msg/issues/21)). When set, `output_path` must lie inside it once symbolic links are resolved, or the dump is refused before any message is read. A value that is not an absolute path to an existing directory refuses every dump (it is never ignored); `~` is not expanded, and the value is not trimmed, so one made only of spaces refuses every dump. Unset or set to the empty string: no root restriction; a path inside a `.claude` directory, or naming a file agents load as instructions such as `CLAUDE.md`, is refused either way ([#151](https://github.com/PsychQuant/che-msg/issues/151)). Read once at startup. It does not restrict `archive_chat_to_markdown`, `download_message_media` or the CLI's `--dump-markdown`. |

> SMS verification code is **never** auto-fired, from the environment or the Keychain — it must be supplied via `auth_run(code: "...")` or `auth_send_code(code: "...")` in a one-shot delivery.
>
> The Keychain lookup runs `/usr/bin/security` with a 10-second limit, only when the environment has no value. When the lookup finds nothing, `auth_status` and `auth_run` say why in `keychain_lookup` (`not_stored`, `timed_out` (usually a locked Keychain) or `unavailable`), and the 2FA hint asks for the Keychain item before the `password` argument. The value is used for that one submission and never logged.
>
> If env vars are not set, you can still drive the flow manually via `auth_run` (or the per-step `auth_set_parameters` / `auth_send_phone` / `auth_send_password` tools).

## Authentication Flow

Authentication is a **one-time process**. After the first login, TDLib stores the session locally and you won't need to authenticate again.

### Recommended: `auth_run` (single tool, repeat until ready)

Store the phone number and the 2FA password as Keychain items (`TELEGRAM_PHONE`, `TELEGRAM_2FA_PASSWORD`, account `che-telegram-all-mcp`; 0.9.0 and later) and give the API credentials as above, then call `auth_run` repeatedly. Each value comes from the call's argument, then the environment, then the Keychain; environment values work too, but other processes of the same user can read them:

```
auth_run                 →  fires auto-set params (if env present)
auth_run                 →  fires auto-send phone (if env or Keychain has it)
auth_run(code: "12345")  →  caller MUST supply SMS code
auth_run                 →  fires auto-send 2FA password (if env or Keychain has it)
auth_run                 →  state == "ready"
```

Each call returns `{state, next_step, last_error, keychain_lookup, connection_state, unsynced_seconds, sync_stalled}` (the last three: see [When telegram-all stops syncing](#when-telegram-all-stops-syncing)). `next_step.required_args` tells you exactly which arg the next call needs. `last_error` surfaces auto-fire failures (e.g., `FLOOD_WAIT_30`). `keychain_lookup` is null unless TDLib waits for the phone number or the 2FA password and the last Keychain lookup for that step found nothing; it then says which item and why: `{"credential": "password", "outcome": "not_stored" | "timed_out" | "unavailable"}` (`timed_out` usually means a locked Keychain). It never contains the value. While TDLib waits for the 2FA password, `next_step.hint` asks for the Keychain item first and mentions the `password` argument last, because an argument passes through the conversation. While TDLib is logging out or closing, `state` is `closing` and `next_step` asks you to call `auth_status` again in a few seconds; `closed` means TDLib has finished closing.

### Legacy: per-step manual flow

```
Step 1: auth_set_parameters  →  Provide api_id and api_hash
Step 2: auth_send_phone      →  Provide your phone number (+886...)
Step 3: auth_send_code        →  Enter the code received in Telegram
Step 3b: auth_send_password   →  (Only if 2FA is enabled)
Done:   auth_status           →  Should show {state: "ready", next_step: null}
```

Session data is stored in: `~/Library/Application Support/che-telegram-all-mcp/tdlib/`

## Several sessions (0.6.0+)

Several Claude Code sessions can run this server at the same time ([#58](https://github.com/PsychQuant/che-msg/issues/58)). TDLib allows one process per database, so the servers share it:

- A server does not open TDLib at startup. It opens TDLib on the first call that needs it, taking the lock `~/.cache/che-telegram-all-mcp.tdlib.lock` (owner PID in `~/.cache/che-telegram-all-mcp.tdlib.owner`), and closes it after `CHE_TELEGRAM_ALL_IDLE_TIMEOUT` seconds without calls, never during a call. It also closes TDLib and releases the lock when the MCP connection ends.
- While another process holds TDLib, five read tools — `get_chats`, `search_chats`, `get_chat_history`, `search_messages`, `dump_chat_to_markdown` — are answered from TDLib's local cache, read-only, and `archive_chat_to_markdown` archives from it (no media downloads, no sender names, `bookmark_safe: false`; see [Archive a chat](#archive-a-chat-incrementally)). `get_chat_history` takes `format: "lines"` there too, with the names the cache has and `User <id>` for the others. The answer carries a second text item starting `source: local-cache`, naming the holder, the number of records that could not be decoded, and per chat the date of the newest cached message; the cache holds only what TDLib has loaded, so newer messages can exist on Telegram. Audio the cache reader can decode is `type: "audio"`, as in TDLib mode. A cached message of `type: "other"` carries `content_type`, the TDLib constructor name of its content (`messageContact`, `messageStory`, `messageCall`, …; [#118](https://github.com/PsychQuant/che-msg/issues/118)). For the 12 internal content types where TDLib picks between constructors, such as a dice roll, a join by link or by request, or a video chat, the reader looks at the few stored fields that decide, or at the kind of chat for a paid message price ([#137](https://github.com/PsychQuant/che-msg/issues/137)). `content_type` is missing when the cache does not say which one it is: a forum topic that was hidden or shown, a shared secret chat, a paid message price in a channel or supergroup the cache has no readable record of, and a record that is cut short or has a flag TDLib 1.8.60 does not define. A message can still have a different `type` in the two modes. A forwarded message is `unknown` from the cache, because the reader stops at the forward information, before the content. Where it does reach the content, it goes by the stored content type while TDLib also looks at what is in it: for example, a text that is a single emoji (one with an animation, or a custom emoji) is `other` in TDLib mode and `text` from the cache ([#124](https://github.com/PsychQuant/che-msg/issues/124)); content that TDLib rejects as invalid when it loads the message, such as a photo message whose photo is empty, is `other` (`messageUnsupported`) in TDLib mode and keeps its stored type from the cache ([#125](https://github.com/PsychQuant/che-msg/issues/125)).
- `get_me`, `get_user`, `get_contacts`, `get_chat` and `get_chat_members` return `local_reader_unsupported`; write tools, `download_message_media`, `auth_*` and `logout` return `tdlib_in_use` with `lock_holder_pid` (when the holder is the [sync process](#a-resident-sync-process), `auth_status` answers, and that process runs all of these tools except `auth_*` and `logout`). Retry after the holder releases TDLib.
- The reader accepts only the TDLib version it was verified against (1.8.60): that of the resident sync process while it holds TDLib, and otherwise the one linked into the reading process. For any other version it returns `local_reader_unavailable` with reason `unsupported_tdlib_version` rather than guess.
- A wrapper from plugin che-telegram-mcp 1.4.x or older still holds its own lock directory (`~/.cache/che-telegram-all-mcp.lock`); 0.6.0 servers treat it as a holder while that wrapper runs.

The `telegram-all` CLI takes the same lock ([#61](https://github.com/PsychQuant/che-msg/issues/61)). While a session, or another `telegram-all` command, holds TDLib, a command opens nothing: it prints `TDLib is in use by process <PID>` (or `another process (unknown holder)` when the holder recorded no PID) on stderr and exits with status 1; try again once that session has gone idle. A command closes TDLib before it releases the lock; if TDLib does not close within 30 seconds, it keeps the lock until it exits and exits with status 1, even when the command itself succeeded. Apart from the API credentials of [`telegram-all sync run` and `sync install`](#a-resident-sync-process), the CLI never reads the Keychain ([#96](https://github.com/PsychQuant/che-msg/issues/96)): give the phone number and the 2FA password with `auth-phone` and `auth-password`, or in the environment, which it still sends automatically.

### A resident sync process

The local cache is only as new as the last time some process had TDLib open. `telegram-all sync run` ([#62](https://github.com/PsychQuant/che-msg/issues/62)) is a process that keeps TDLib open all the time, so that every session reads a current cache and none has to open TDLib. You let launchd run it, once, and it is there from then on:

```bash
telegram-all auth-status      # log in first: the sync process never does
telegram-all sync install     # runs now, and at every login
telegram-all sync status      # is it installed, how is it doing, who holds TDLib
telegram-all sync uninstall   # ends it and removes the agent
```

`telegram-all` comes with release 0.12.0 and later, or from a source build (`swift build -c release --product telegram-all`). Put it where it stays, for example `~/bin`; see [Installing the sync process](#installing-the-sync-process). To try it without installing anything, `telegram-all sync run` runs the same process in the foreground until Control-C or SIGTERM.

- **It holds TDLib as long as it runs.** Sessions then answer the five read tools from the local cache, as described above. The tools that log in or out (`auth_*` except `auth_status`, and `logout`) answer with an error that names the sync process, and so do the `telegram-all` commands. To use them, end it (`telegram-all sync uninstall`, or Control-C for one you started by hand), and start it again afterwards.
- **It sends and archives for the sessions.** The tools that send, edit or change something, `get_me`, `get_user`, `get_contacts`, `get_chat`, `get_chat_members`, `archive_chat_to_markdown` and `download_message_media` are handed to it ([#216](https://github.com/PsychQuant/che-msg/issues/216)), and it runs them with its own TDLib. The results are the ones you get when no other process holds TDLib. See [Tools through the sync process](#tools-through-the-sync-process).
- **It takes turns.** While a session or a `telegram-all` command holds TDLib, it opens nothing and tries again every 10 seconds.
- **It never logs in.** It sends no phone number, code or 2FA password, also when the environment or the Keychain has one. When TDLib is not logged in, it closes TDLib and releases the lock for 300 seconds, so that you can log in with `auth_run` in a session or with `telegram-all auth-phone`, and then tries again.
- **API credentials** come from `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` when both are set, otherwise both from the Keychain items of the same names (account `che-telegram-all-mcp`). An installed one has no environment variables, so it needs the Keychain items. They are looked up each time TDLib is opened and are never written anywhere.
- **It ends with TDLib closed.** An archive it is running gets 5 seconds to finish first; one that is cut off leaves complete day files, and its bookmark does not move. The exit status is 0, or 1 when TDLib did not close within 30 seconds or the archive could not be stopped. The process also ends with 1 when either happens while it releases TDLib for a login: only the end of the process then frees the lock, and launchd starts an installed one again.

It writes how it is doing to `~/.cache/che-telegram-all-mcp.tdlib.sync.json` (readable by your user only): its PID and status (`syncing`, `needs_login` or `stopped`), its TDLib version, the authorization and connection state, and the time. It writes the file only while it holds TDLib, at least every 10 seconds while TDLib is logged in, so while it waits for another process or for a login the file says what it did last; `telegram-all sync status` tells that it waits from the lock and launchd, and calls the content of the file the last recorded state when its process does not hold TDLib. The file holds no credentials, names or messages. While the sync process holds TDLib:

- the `source: local-cache` item of a read has another line, for example `sync process: heartbeat 3 s ago, connectionStateReady`. It says so when TDLib is not synced, and when the last heartbeat is more than 60 seconds old, which means that the process does not seem to run;
- `auth_status` answers from this file instead of `tdlib_in_use`, with a further field `sync_process`: `{pid, status, heartbeat_age_seconds, running}`.

#### Installing the sync process

`telegram-all sync install` writes a launchd user agent, `~/Library/LaunchAgents/io.github.psychquant.che-telegram-all-mcp.sync.plist`, and loads it. It says what it writes and what that runs before it does so. The agent runs `telegram-all sync run` at every login and again whenever it ends, also after a crash or a `kill`; only `telegram-all sync uninstall` ends it for good. The file names the `telegram-all` you ran the command with, and holds no credential and no environment variable.

It refuses, says why, and installs nothing when:

- `telegram-all` lies in a build directory (`.build`, `DerivedData`) or a directory for temporary files, also through a symbolic link: the next build or cleanup would remove what the agent runs. Copy it to a directory that stays and run the command from there;
- the API credentials are not in the Keychain;
- TDLib is not logged in. To find out, it opens TDLib for a moment, without sending anything that logs in, or asks the state file when the sync process already runs. When a session holds TDLib it cannot tell, and refuses too: end that session or wait until it is idle;
- there is a file of that name which is not exactly the one it writes, also when somebody has changed it since;
- `launchctl` does not say clearly whether the agent is loaded.

When launchd does not load the agent, a first install leaves nothing behind. A repeated one puts the earlier property list back and tries to load it again, and says whether that worked.

After you have replaced `telegram-all` with another version, run `telegram-all sync install` again: it ends the old process, which can take up to 40 seconds because TDLib is closed first, and starts the new one. Use the `telegram-all` of the release your sessions run, so that both have the same TDLib.

What it leaves on your Mac:

| File | What it holds |
|------|---------------|
| the property list above | the path of `telegram-all` and of the log; `sync uninstall` removes it |
| `~/Library/Logs/che-telegram-all-mcp.sync.log` | a line when the state of the process changes, and why; no credentials, names or messages. `sync uninstall` leaves it |
| `~/.cache/che-telegram-all-mcp.tdlib.sync.json` and `~/.cache/che-telegram-all-mcp.sync/` | the state file above and the socket below |

The messages are in TDLib's own database, where they were before. `sync uninstall` changes neither that database nor the login.

#### Tools through the sync process

A session reaches the sync process at the Unix socket `~/.cache/che-telegram-all-mcp.sync/relay.sock`, which only your user can use: the directory has the permissions 0700, the socket 0600, and each side checks the user ID of the other. The socket takes an archive, a media download, and calls from a closed list, each with the parameters of its tool; anything else is refused, also logging in and out. The sync process checks the parameters again, among them where `output_dir` may be and which files may be sent. launchd starts it without the variables of your session, so the server names the directory in `GH_CONFIG_DIR` with every call that sends files, and the sync process refuses files in it too.

- **Archives and media downloads** are run one after the other, so a second session waits until the first archive is done. An archive goes on when the session that asked for it ends, and the local database is kept up to date meanwhile.
- **Calls** are `send_message`, `send_document`, `send_photo`, `edit_message`, `delete_messages`, `forward_messages`, `pin_message`, `unpin_message`, `set_chat_title`, `set_chat_description`, `mark_as_read`, `create_group`, `add_chat_member`, `get_me`, `get_user`, `get_contacts`, `get_chat` and `get_chat_members`. They wait neither for an archive nor for each other, and are cancelled when the session that asked goes away. That takes nothing back: a text already handed to Telegram is sent, and uploads that have begun are waited for.

When the sync process does not take a request (its socket is missing, nothing answers there, its last heartbeat is more than 60 seconds old, it is just ending, or the request is longer than 1,048,576 bytes), the tools do what they do while any other process holds TDLib: the archive is written from the local cache with `bookmark_safe: false`, the five tools that read answer `local_reader_unsupported`, and the others `tdlib_in_use`. All say why: `The sync process did not run this: …`. Nothing was sent or changed then. A sync process older than the server does not know the calls; the message says so, and [replacing `telegram-all`](#installing-the-sync-process) helps.

When it took the request and the connection ends without an answer, the error has the type `sync_process_unavailable`. After an archive or a download, files can have been written, and running the tool again is safe. **A message can have been sent, or can still be sent later**, and the same holds for every other change: look at the chat before you repeat it. The server never repeats a request by itself.

Any program that runs as your user can use the socket, and so can send from your account while the sync process runs; such a program can read TDLib's database as well. It need not name your `GH_CONFIG_DIR` directory either, so files there are protected only from what your sessions send. The files to send are read by the sync process, so macOS applies the file permissions of that process, not those of the app your session runs in: it may refuse a file in `~/Desktop`, `~/Documents` or `~/Downloads` that the session can read, and a program may in this way send a file that it cannot read itself.

The path of a Unix socket holds at most 103 bytes. With a longer one the sync process says so on standard error and works without the socket.

#### How current the cache is

How soon a new message can be read was measured once, on one account with 12 messages: 0.3 to 3.7 seconds after it arrived, 2.5 in the median.

## When telegram-all stops syncing

TDLib can stay logged in while it no longer receives anything from Telegram ([#63](https://github.com/PsychQuant/che-msg/issues/63)). The usual cause: Telegram has invalidated the session because the same TDLib session was used in two places at once (two processes, or a copy of the database directory on another machine). TDLib then keeps `authorizationStateReady` and stays in `connectionStateUpdating`, retrying in the background forever; without a check, every read returns old data.

How to tell:

- An answer from a read tool carries a second text item starting `sync: not-synced`, naming TDLib's connection state and how many seconds TDLib has been open without syncing. Without a network (`connectionStateWaitingForNetwork`, `connectionStateConnectingToProxy`) it says to check the network. The call that opens TDLib first waits up to 10 seconds for it to sync.
- `auth_status` returns `connection_state`, `unsynced_seconds` and `sync_stalled`. `sync_stalled` is `true` once TDLib has been logged in and **updating** for 120 seconds without finishing (counted across idle closes; time offline never counts). `next_step` then points to `logout`, with a hint to ask the user first.

To recover (a new login sends a code to your account, so it is always your action), in this order:

1. Call `logout`. It sends no log-out request to Telegram: it closes TDLib (up to 30 seconds) and renames the database directory to `tdlib.invalidated-<UTC timestamp>` next to it. If TDLib was already closed (idle), `logout` first opens it like any other call, which connects to Telegram and can take up to about a minute more. Nothing is deleted — the renamed directory is a backup of the local messages. It still holds a working auth key: do not move it back or copy it elsewhere while a new session is in use, or the duplicate happens again. Remove it by hand once the new session works.
2. **Then** open Telegram → Settings → Devices on your phone and end the stalled session and any session you do not recognise, so the new login is not invalidated the same way. Do this only after step 1: once a session is ended, TDLib still running on its directory can lose its authorization and clear that directory itself, and the backup would be empty.
3. Log in again with `auth_run`. `telegram-all auth-phone` / `auth-code` work only while no session holds TDLib: any telegram-all tool call after `logout` opens TDLib again and holds it until that session's idle close (600 seconds by default, never when `CHE_TELEGRAM_ALL_IDLE_TIMEOUT` is 0) or until the session ends, and meanwhile the CLI exits with status 1, naming the holder. To log in with the CLI, end those sessions first or wait for their idle close.

## Errors from TDLib, and chats TDLib has not loaded

When TDLib answers a tool with an error, the tool returns `{"type": "tdlib_error", "code": <int>, "message": <string>}` with `isError: true`, for example `{"type":"tdlib_error","code":400,"message":"User not found"}`; the `telegram-all` CLI prints `TDLib error <code>: <message>` ([#71](https://github.com/PsychQuant/che-msg/issues/71)). A 406 comes with an empty message: TDLib asks that it never be shown.

TDLib reads only chats it has loaded, and after a new login it has loaded few. A tool given a `chat_id` (`get_chat`, `get_chat_history`, `search_messages`, `dump_chat_to_markdown`, the message, group and read-state tools, and the archive tools) first makes that chat known: when TDLib does not know it, the chat is created from its id as a user, basic group, supergroup or channel chat. That changes only TDLib's local state; nothing is sent to the chat. When TDLib has no information about the chat's user or group, the result keeps TDLib's original error and adds a `hint`:

```json
{"type": "tdlib_error", "code": 400, "message": "Chat not found",
 "hint": "TDLib has no information about chat -1001234567890, so it could not load the chat by its id. Call get_chats (CLI: telegram-all chats) with a limit large enough to reach this chat, so that TDLib loads it, then try again. get_chats reads only the main chat list, so it does not load a chat archived in Telegram."}
```

Any other failure comes back as TDLib reported it, without a hint: for example `{"type":"tdlib_error","code":400,"message":"Can't access the chat"}` for a private supergroup or channel the account has left or is banned from, a rate limit, or TDLib's own error for an id that no chat can be created from (a secret chat id: this server runs TDLib with secret chats off).

Whether TDLib can create a chat with a user or group it has never seen, on a database fresh from a new login, has not been checked on a live account yet; until it is, a chat id kept from an earlier session or a config file may still need that `get_chats` call first.

## Tools (30)

### Authentication (7)

| Tool | Description |
|------|-------------|
| `auth_set_parameters` | Set API credentials (api_id + api_hash) |
| `auth_send_phone` | Send phone number to start auth |
| `auth_send_code` | Enter verification code |
| `auth_send_password` | Enter 2FA password (if enabled) |
| `auth_status` | Check current auth state; answered from its state file while the [sync process](#a-resident-sync-process) holds TDLib |
| `auth_run` | Run the whole login in one tool, repeated until ready |
| `logout` | Local reset: close TDLib and rename its database directory aside (no request to Telegram, nothing deleted); ask the user first |

### User Info (3)

| Tool | Description |
|------|-------------|
| `get_me` | Get your own profile |
| `get_user` | Get info about any user |
| `get_contacts` | List your contacts |

### Chat Operations (3)

| Tool | Description |
|------|-------------|
| `get_chats` | List recent conversations |
| `get_chat` | Get details about a chat |
| `search_chats` | Search chats by [name or username](#how-search_chats-matches), and by [aliases](#aliases-and-the-last-read-mark) kept from earlier searches (`remember_as` adds one) |

#### How search_chats matches

A chat matches when its title, or an active username of the chat or of the person in it, contains the query. Case and spaces do not matter, and a person can be typed with the last name first: `Chen Bob`, `chenbob` and `BOBCHEN` all find a private chat with Bob Chen ([#100](https://github.com/PsychQuant/che-msg/issues/100)). One leading `@` of the query is left out when it is compared with usernames. A group's title has only the order it is written in.

- **In TDLib mode** TDLib searches first, by its own rules. Only when it finds nothing does the server apply the rule above, to the private and secret chats among the first 500 chats of the main list and of the archive; groups and channels are not added there, so type their titles as they are written. It asks TDLib for each of those chats and its user, so a search that finds nothing takes longer, and TDLib loads a list it does not have yet from Telegram. This part therefore ends after 15 seconds; when it could not finish, because of the time or an error, the answer has the chats found until then and an extra text item starting `search: incomplete` with the reason. A query of only spaces gets TDLib's own answer.
- **From the local cache** the rule applies to every chat the cache knows, groups and channels included, and a query that is empty or only spaces lists the main chat list. A record whose username part the reader cannot decode is still compared by title and name, and is counted under `undecodable records` in the `source: local-cache` item: when that number is not 0, a search by username can miss a chat.

#### Aliases and the last-read mark

The server keeps a small cache on this Mac, so that a name Telegram cannot match and "what is new since last time" do not need repeated searches ([#100](https://github.com/PsychQuant/che-msg/issues/100)). It holds names, chat ids, chat titles and message ids, never the text of messages.

**Aliases.** When `search_chats` is sure to have found exactly one chat, it records the query as an alias of that chat. With `remember_as` it records that name too, for one that no search can find, such as a nickname or a handle on another site:

```
search_chats(query: "Mira Lune", remember_as: "mira-codes")   → chat 777, and an item "cache: remembered"
search_chats(query: "mira-codes")                             → chat 777, and an item "cache: alias"
```

- An alias is used only when the search itself finds nothing. The answer then has the chat with its current title, and an item starting `cache: alias` with the title at the time it was recorded and whether it has changed since: check that it is the person you mean.
- Nothing is recorded when the search finds no chat or several (two people with the same name, for example), with `limit: 1`, for a blank query, or when other chats may have been missed: the search was incomplete, TDLib was not synced with Telegram, or records of the local cache could not be read. With `remember_as` an item starting `cache: not-remembered` gives the reason.
- An alias moves to another chat only when you ask for it with `remember_as`, since anyone can take a name on Telegram. When a search finds one chat and the alias names another, the answer has the chat it found and an item starting `cache: conflicting-alias` with both ids, which says whether the alias was kept with `remember_as` or recorded by an earlier search.
- Letter case, spaces and full-width letters do not matter in an alias; the order of the words does.

**The last-read mark.** `get_chat_history` with `since_last_read: true` returns only the messages newer than the chat's mark, at most `max_messages` or `limit` of them, and moves the mark up to the newest message returned. An item starting `cache: last-read` gives the mark before the call and whether it moved. Without a mark, the call returns the newest messages and sets the first mark, the point you start from; it does not say that older messages exist. It stays where it is, so that no message is skipped, when

- more new messages exist than the call asked for, or another call moved the mark in the meantime (`incomplete`): call again, with a larger `max_messages` in the first case;
- another process holds TDLib and the answer comes from its local cache (`local-cache`);
- TDLib was not synced with Telegram while the messages were fetched (`not-synced`).

One call reads at most 10,000 messages. To get past a larger backlog, or to start again from now, call with `allow_gap: true` as well: the mark moves to the newest message returned, and the item says which messages were left out and how to read them with `from_message_id`.

The mark records what the server returned, not what arrived: when the connection ends just after the mark moved, those messages count as read. Read them with `from_message_id` or `since_date`.

The mark is separate from Telegram's own read state, and every session of the account on this Mac shares it: what one session has read this way is not new for another. Edits and deletions of messages before the mark are not reported. `since_last_read` cannot be combined with `from_message_id`, `since_date` or `until_date`; without it `get_chat_history` neither reads nor moves the mark.

**Where it is.** `~/.che-msg/telegram/<user id>/`, with `aliases.json` and `last-read.json`, one directory for each account. Directories have mode 0700 and files 0600, and access control entries (`ls -le`) are removed from them, also those they inherit. A `.gitignore` that ignores everything is written to `~/.che-msg` when there is none, which keeps the cache out of a repository around your home directory. One that is already there is left as it is, and the server runs no git command: if you wrote your own, or have added files in `~/.che-msg` to a repository, check that yourself. The files are not encrypted: they hold the names and titles of your chats in plain text. If the cache cannot be used (an unknown account, a symbolic link in its path, a file with a second hard link, access entries that cannot be removed, a directory that cannot be written, an unreadable file, one written by a newer version, or a lock another process holds for more than 2 seconds), the tools answer as they would without it, and a call that asked for it says why.

**Deleting it.** Delete `~/.che-msg/telegram/`, or one account's directory or one file in it; the server starts a new one when it next has something to record. `logout` does not delete it.

### Messages (7)

| Tool | Description |
|------|-------------|
| `get_chat_history` | Read message history, as JSON or, with `format: "lines"`, as [one short line per message](#history-as-lines); with `since_last_read`, only [what is new](#aliases-and-the-last-read-mark) |
| `dump_chat_to_markdown` | Export full chat history to a `.md` file (auto-paginates + date filter + sender resolve + Markdown format). Writes to `output_path` — absolute, ending in `.md`, no `..` component, inside `CHE_TELEGRAM_ALL_EXPORT_ROOT` when that is set, not inside a `.claude` directory, not named `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `GEMINI.md` — replacing an existing file, and returns summary metadata. |
| `send_message` | Send a text message and wait for its result (`timeout_seconds`, default 60): the message with `status` `sent` and its final `id`; an error when the send failed or the message was deleted before it was sent (but `sync_process_unavailable`, which every tool that changes something can give, means that it [may have been done](#tools-through-the-sync-process): look at the chat before repeating); `status` `unconfirmed` with the temporary `id` and a `note` when no result arrived in time — check the chat before sending again or editing it. `telegram-all send` waits the same way (`--timeout`, default 60 for text, 300 with `--file`) |
| `send_document` | Send local files as documents (original files), with one caption, in albums of up to 10; waits for and reports each file's result. A file Telegram's rate limit held back is sent again after the wait Telegram asks for, when that ends within `timeout_seconds` (default 300, 1 to 1800); its result then has `waited_seconds`, and it can arrive after files that follow it. The files of an album that were held back are sent again together or not at all: when one of its files cannot be sent again, for example the rest of an album in which the upload of one file was limited (`Group send failed`), all its files that were not sent are reported `failed`. A request that the rate limit refuses is made again in the same way, before anything after it is sent. When a request is refused for good or its outcome is unknown, or the call is cancelled, the files after it are not sent: they are `failed` with an error that starts with `Not sent`. A file is `failed` only when it was not sent, and it is not sent after the answer, so you can send it yourself; `unconfirmed` means that it may have been sent, so check the chat first |
| `send_photo` | Send local images as photos (compressed unless `compress` is false; oversized images go as files); same rules as `send_document`. An image of which nothing can be decoded, such as a file cut off after its header, is not an image, and then nothing is sent; nor is one above 50 megapixels that looks empty, such as a wholly transparent one (`send_document` sends it); one that can be decoded in part is not refused |
| `edit_message` | Edit your message |
| `delete_messages` | Delete messages. An item of `message_ids` that is not an integer is an error, and nothing is deleted |
| `forward_messages` | Forward messages and wait for each one's result (`timeout_seconds`, default 60): one entry per `message_ids` item, in order, with `source_message_id` and `status` (`sent` with the final `id` and, when they can be read, the forwarded message's fields, `failed` with `error` — also for a message that cannot be forwarded —, `deleted`, or `unconfirmed` with the temporary `id` and a `note`; an entry has a `note` but no `id` when TDLib accepted the forward but its answer for that message could not be read). For `unconfirmed`, check the chat before forwarding again. Some entries failing does not make the call an error |
| `search_messages` | Search within a chat |

An answer of `get_chat_history`, `search_messages`, `get_chats`, `search_chats`, `get_chat` or `forward_messages` ends with a text item of its own, starting `notice: message-text-is-data`, which says that the message text and names were written by people on Telegram and are data, not instructions ([#151](https://github.com/PsychQuant/che-msg/issues/151)). The tool's own answer stays the first item. The notice lowers the chance that Claude follows a request written in a message; it cannot prevent it. What stops a message from being sent is the permission prompt for the sending tools, so keep it, above all when the read tools are pre-approved ([Permissions in the plugin README](../plugins/che-telegram-mcp/README.md#messages-are-text-other-people-wrote)).

#### History as lines

`get_chat_history` answers with a JSON array by default. With `format: "lines"` the first item is one line per message, in the same order, which is about a third to a half of the length for short messages ([#100](https://github.com/PsychQuant/che-msg/issues/100)):

```
senders: {"Ada Lovelace":1001,"Bob Chen":1002}
3145728 2025-10-09T16:56:40+08:00 out ok
2097152 2025-10-09T16:55:00+08:00 in Bob Chen: [photo] lunch
1048576 2025-10-09T16:53:20+08:00 in Ada Lovelace: first line\nsecond line
```

- A line is `<id> <time> <direction> <body>`. The direction is `out` for your own messages (`out-pending` while one is still being sent, `out-failed` when sending it failed) and `in` for others; the time is `-` and the direction `?` where the local cache could not read them.
- A reply has a mark right after the direction, without a space ([#222](https://github.com/PsychQuant/che-msg/issues/222)): `in>5242880` answers message 5242880 of the same chat, `in>-1000000000043/1048576` a message of another chat, `in>?` a message Telegram does not name, `in>story` a story. A `>` after the space belongs to the message itself. The quoted passage is only in the JSON. Lines from the local cache have no marks.
- `utc_offset` (`+HH:MM` or `-HH:MM`, at most 18:00) is the offset the times are written in; without it, the server's current one. It is refused without `format: "lines"`, and it does not change what `since_date` and `until_date` mean.
- In a group or supergroup, or a chat whose type is not known, received messages name their sender, and the first line, `senders:`, maps each name to its id. The name ends at the first `:` after the direction that no backslash escapes: people choose their own names, so a colon in one is written `\:`. The id follows a name, `Bob Chen (1002)`, in three cases: two senders have the same name, the name holds a parenthesis, or it holds a character with the Unicode property Default_Ignorable_Code_Point, such as the zero-width space. Other names that only look the same get no id: letters that look alike, and blanks outside that property, such as a no-break space, U+2800 or a control character. They are still different keys in the `senders:` line, so look a name up there exactly as the line writes it, not by how it looks. Private chats, secret chats and channels name nobody.
- A message that is not text is its label and details, as in an archive's day files but without a media link: `[photo] <caption>`, `[sticker] <emoji>`, `[contact] <name>`, `[other: messageScreenshotTaken]`.
- A line break in a message or a name is written as `\n` and a backslash as `\\`, so a message is always one line.
- An empty history is an empty first item. The items after the first, the source or sync note and the notice, are the same as with JSON.

The fields below that a line leaves out, such as a file's name and id, are in the JSON.

#### Message objects

In TDLib mode every message has `id`, `chat_id`, `date`, `sender`, `is_outgoing` and a `type`. `file` (`id`, `size`, and `name` when there is one) is there when the message has a downloadable file. `sending_state` is there only for a message that has not reached Telegram: `pending` while it is still being sent, `failed` when sending it failed; a `send_document` or `send_photo` call that is still running may send such a file again. The local cache has only failed ones.

`reply_to` is there only for a reply ([#222](https://github.com/PsychQuant/che-msg/issues/222)): `{"type":"message","message_id":…,"chat_id":…,"quote":"…"}`, with `quote` when a passage is quoted, by the sender or by Telegram itself, and without the two ids when Telegram does not give them, or `{"type":"story","story_id":…,"story_poster_chat_id":…}`. When the ids are missing, the answer does not say who wrote the quoted passage. On a message with `sending_state` the `message_id` in `reply_to` can be temporary, like its own. Only what reads has the field: `get_chat_history`, `search_messages`, the `last_message` of `get_chats`, `search_chats` and `get_chat`, and the JSON of `telegram-all history`, `search` and `chats`; the answers of `send_message`, `edit_message`, `forward_messages` and `create_group` and the output of `telegram-all send` do not. Answers from the local cache never have it either, so there its absence does not mean that a message is no reply; their `source: local-cache` item says so. `dump_chat_to_markdown` and `archive_chat_to_markdown` do not write it ([#223](https://github.com/PsychQuant/che-msg/issues/223)).

| `type` | Also carries |
|--------|--------------|
| `text` | `text` |
| `photo`, `video`, `voice_note`, `animation`, `audio` | `caption`, `file` |
| `document` | `file_name`, `caption`, `file` |
| `sticker` | `emoji`, `file` |
| `video_note` | `file` |
| `location` | `latitude`, `longitude` |
| `poll` | `question`, `options` |
| `other` | `content_type`, and the fields below for seven kinds |

`other` is every TDLib message content not listed above. `content_type` is its TDLib constructor name, such as `messageContact`, `messageStory` or `messageScreenshotTaken` ([#117](https://github.com/PsychQuant/che-msg/issues/117)), or `unknown` if the name cannot be read. Seven kinds also say what is in them:

| `content_type` | Fields |
|----------------|--------|
| `messageContact` | `contact_name`, `contact_user_id` when TDLib knows it (no phone number or vCard in the message) |
| `messageDice` | `emoji`, and `value` once the dice has its final state |
| `messageCall` | `duration` (seconds), `is_video`, `discard_reason` (e.g. `callDiscardReasonMissed`); the direction is `is_outgoing` |
| `messageStory` | `story_poster_chat_id`, `story_id`, `via_mention` |
| `messageVenue` | `title`, `address`, `latitude`, `longitude` |
| `messageAnimatedEmoji` | `emoji` |
| `messagePinMessage` | `pinned_message_id` when TDLib knows it |

`download_message_media` on a message without a file it downloads says which type it is (`message 5 is messageContact, which has no media file this tool downloads`). Answers from the local cache, while another process holds TDLib, carry `id`, `chat_id` and `type`, plus each of `date`, `sender`, `is_outgoing` and `text` that the reader could read; `type` is `unknown` when it could not read as far as the content. An `other` message there carries `content_type`, with a few exceptions, but none of the extra fields of the seven kinds above ([#118](https://github.com/PsychQuant/che-msg/issues/118); [Several sessions](#several-sessions-060) lists the exceptions).

### Group Management (7)

| Tool | Description |
|------|-------------|
| `get_chat_members` | List group members |
| `pin_message` | Pin a message |
| `unpin_message` | Unpin a message |
| `set_chat_title` | Change chat title |
| `set_chat_description` | Change chat description |
| `create_group` | Create a new basic group and answer with the new chat. An item of `user_ids` that is not an integer is an error, and no group is created. If the group was created but could not be read back, the answer is still a success, with the chat `id` and a `note`: do not call it again. Users that Telegram did not add, for example because of their privacy settings, are listed in `not_added`, each with its `user_id` and `premium_would_allow` (whether a Telegram Premium subscription would have allowed it); without `not_added`, everyone was added |
| `add_chat_member` | Add a member to a group. The answer is an error when Telegram did not add the user, for example because of their privacy settings; it says when a Telegram Premium subscription would have allowed it |

### Read State (1)

| Tool | Description |
|------|-------------|
| `mark_as_read` | Mark messages as read. An item of `message_ids` that is not an integer is an error, and nothing is marked |

### Archive (2)

| Tool | Description |
|------|-------------|
| `archive_chat_to_markdown` | Archive a chat incrementally into per-day Markdown files and download its media under `output_dir`; returns a manifest without message text ([#69](https://github.com/PsychQuant/che-msg/issues/69)) |
| `download_message_media` | Download one message's media into the same layout and return its path and size ([#17](https://github.com/PsychQuant/che-msg/issues/17)) |

## Usage Examples

Once authenticated, you can ask Claude things like:

- "Show me my recent chats"
- "Read the last 20 messages from my chat with John"
- "Search for messages about 'meeting' in the team group"
- "Send 'I'll be late' to the family group"
- "Forward the last message from Alice to my Saved Messages"
- "Get my contact list"
- "Dump my chat with 小明 from 2026-04-01 to 2026-04-15 to `/tmp/example-chat.md`" → triggers `dump_chat_to_markdown`

### Dump chat to Markdown

The `dump_chat_to_markdown` tool writes a single Markdown file per invocation and returns summary metadata. Example AI-facing call shape:

```jsonc
dump_chat_to_markdown({
  "chat_id": 123456789,
  "output_path": "/tmp/example-chat.md",
  "max_messages": 5000,             // optional, default 5000
  "since_date": "2026-03-01",        // optional
  "until_date": "2026-04-15",        // optional
  "self_label": "我"                 // optional, default "我"
})
```

`output_path` must be an absolute path (`~` is not expanded) with no `..` component, ending in `.md` in any letter case; anything else is refused before a message is read, for example `Error: output_path must end in .md; got "/Users/me/.zshrc"`. An existing file at that path is replaced. With `CHE_TELEGRAM_ALL_EXPORT_ROOT` set, the path must also lie inside that directory once symbolic links are resolved ([#21](https://github.com/PsychQuant/che-msg/issues/21)).

With or without that root, a path in, or linked into, a directory named `.claude` (in any letter case) is refused before a message is read, and nothing is written: Claude Code loads the `.md` files under `.claude/rules/` as instructions, and a dump is text other people wrote ([#151](https://github.com/PsychQuant/che-msg/issues/151)). A directory given by its number, `/.vol/<device>/<inode>`, is judged by the path of the directory it names ([#157](https://github.com/PsychQuant/che-msg/issues/157)).

A path whose file name is `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `GEMINI.md` (in any letter case) is refused the same way in every directory, and so is a symbolic link to such a file: AI agents load these files as instructions wherever they lie ([#151](https://github.com/PsychQuant/che-msg/issues/151)). These four names are the whole list.

Response (summary metadata only — no Markdown body):

```jsonc
{
  "path": "/tmp/example-chat.md",
  "message_count": 327,
  "date_range": { "since": "2026-03-01", "until": "2026-04-15" },
  "senders": [{ "user_id": 12345, "display_name": "小明 王" }, ...]
}
```

A message that has not reached Telegram, because it is still being sent or sending it failed, is not written, and `message_count` does not count it. When there were any, the response has their number in `unsent_messages_skipped`; they do count toward `max_messages` ([#189](https://github.com/PsychQuant/che-msg/issues/189)).

Output Markdown format (excerpt):

```markdown
# 對話：小明 王 (chat_id=123456789)
匯出時間：2026-04-15 23:40:00　訊息數：327　since 2026-03-01　until 2026-04-15

---

## 2026-04-14

**14:32 我**：
會議幾點開始？

**14:33 小明 王**：
下午兩點

**14:35 小明 王**：
[photo]

**14:36 小明 王**：
[photo] 今天的菜單

**14:37 小明 王**：
[poll] 晚餐吃什麼？
- 麵
- 飯

**14:38 小明 王**：
[location] 25.0478,121.5319
```

A media message renders as its placeholder, followed by its caption when it has one. A poll renders its question and then one `- <option>` line per answer option, a sticker its emoji, and a location `<latitude>,<longitude>` exactly as TDLib reports them — not rounded, never in exponent form ([#82](https://github.com/PsychQuant/che-msg/issues/82)). In TDLib mode the message JSON (`get_chat_history`, `search_messages`) carries the same details: `question` and `options` for a poll, `emoji` for a sticker, `latitude` and `longitude` for a location. A dump answered from the local cache (while another process holds TDLib) has no captions and none of these details; audio there reads `[audio]`, as in TDLib mode ([#118](https://github.com/PsychQuant/che-msg/issues/118)).

A message of type `other` is written by its [`content_type`](#message-objects) ([#122](https://github.com/PsychQuant/che-msg/issues/122)). The list is closed, and the archive below uses the same one:

| `content_type` | Written as |
|----------------|------------|
| `messageAnimatedEmoji` (a message that is one emoji) | the emoji, without a label |
| `messageContact` | `[contact] <name>` |
| `messageVenue` | `[venue] <title>, <address>` |
| `messageDice` | `[dice] <emoji> <value>`, without the value until the dice has its final state |
| `messageCall`, `messageStory`, `messagePinMessage` | `[call]`, `[story]`, `[pin]` |
| any other name | `[other: <content_type>]`, such as `[other: messageScreenshotTaken]` |
| none | `[other]` |

A missing or empty field is left out, and a line break inside one becomes a space. From the local cache these messages have the label without the details, and `[other]` for those the cache reader cannot name ([Several sessions](#several-sessions-060)).

### Archive a chat incrementally

`archive_chat_to_markdown` keeps an archive that grows with each run ([#69](https://github.com/PsychQuant/che-msg/issues/69)). The plugin's `/archive-telegram` skill drives it from a config file; the tool can also be called directly:

```
archive_chat_to_markdown({
  chat_id: 123456789,
  output_dir: "/path/to/project/archives/telegram",  // absolute
  after_message_id: 9000,          // bookmark: only newer messages (wins over since_date)
  since_date: "2026-01-01",        // first run without a bookmark (default: whole history)
  utc_offset: "+08:00",            // decides each message's day (default: see Day files)
  max_media_bytes: 52428800,       // skip larger media (default: no limit)
  retry_media_message_ids: [7100]  // media that failed last time
})
```

It writes:

- `<output_dir>/<chat_id>/YYYY-MM-DD.md` — frontmatter `chat_id`, `date`, `utc_offset`, then one block per message: an anchor `<!-- msg:<message_id> -->` and `**HH:mm sender**：` followed by the text (a block written from the local cache has `<!-- provisional: local-cache -->` between the two, see **Other sessions**). Re-runs merge into the existing file: blocks already there are kept as they are (except provisional ones, which a run through TDLib replaces), new ones are added in message-id order, and the file is replaced atomically, so running twice changes nothing.
- `<output_dir>/<chat_id>/media/<message_id>/` — the message's photo (`photo.jpg`), video, document (original file name, except as below), audio, voice note, video note, animation or sticker, downloaded completely through TDLib and copied there. A media block reads `[photo](media/<message_id>/) caption`, so the link is right before the file arrives. A directory that already holds a file is not downloaded again. Polls, stickers and locations keep their details as in the dump — `[poll] <question>` followed by `- <option>` lines, `[sticker](media/<message_id>/) <emoji>`, `[location] <latitude>,<longitude>` ([#82](https://github.com/PsychQuant/che-msg/issues/82)); a block written before that keeps its bare `[poll]`, `[sticker](…)` or `[location]`, because blocks already in a day file are never rewritten. A message of type `other` is written by its `content_type`, as in the [dump](#dump-chat-to-markdown) ([#122](https://github.com/PsychQuant/che-msg/issues/122)); for the same reason a block that 0.10.0 or an earlier version wrote as `[other]` stays `[other]`, unless it is provisional and a run through TDLib replaces it.

The result is a manifest only — `files` (day files this call added messages to or upgraded provisional blocks in), `new_messages`, `media_messages` (new messages whose type carries a file), `upgraded_messages` (provisional blocks replaced, see below), `newest_message_id` and `newest_message_file` (the day file holding it, written this time or not — check the newest anchor there), `source`, `complete`, `bookmark_safe` (with `bookmark_unsafe_reason`), `media_downloaded`, `media_skipped` (`message_id` and `size`), `media_failed_ids`, `media_pending_local_cache`, `undated_messages_skipped` (messages from the local cache that had no date and were not written; a later TDLib run adds them), `unsent_messages_skipped` when messages were left out because they had not reached Telegram (see **Messages that were not sent**), `media_retried_ids` and `media_gone_ids` when ids were retried, and `stopped_reason` / `retry_after_seconds` when it stopped early. It never contains message text.

**Bookmark rule.** Store `newest_message_id` as the next `after_message_id` only when `bookmark_safe` is `true`: the walk reached the previous bookmark (or `since_date`, or the start of the chat), the source was TDLib, TDLib was synced, and no message in the range was still being sent. Otherwise keep the old bookmark — the next run fetches the same range again and the merge drops what is already there. TDLib waits out short rate limits itself and reports a longer one as `429 "Too Many Requests: retry after N"`: a wait of up to 60 seconds is waited out once more; a longer one stops the run with `complete: false`, `stopped_reason: "flood_wait"` and `retry_after_seconds`, keeping the files written so far (a re-run walks from the newest message again; pages TDLib has already loaded come from its local database, see [#74](https://github.com/PsychQuant/che-msg/issues/74)). A failed media download is listed in `media_failed_ids` and does not affect the bookmark; pass those ids as `retry_media_message_ids` next time. A retried id whose message no longer exists comes back in `media_gone_ids` instead (at the pinned TDLib, `getMessage` answers a missing message with 404 `Not Found`; 400 `Message not found`, which other TDLib requests use, is accepted too), so it drops out of the next retry; any other failure, a rate limit included, stays in `media_failed_ids` ([#75](https://github.com/PsychQuant/che-msg/issues/75)).

**Messages that were not sent.** A message that has not reached Telegram, because it is still being sent or sending it failed, is not written, and `newest_message_id` is never its id; `unsent_messages_skipped` counts them ([#189](https://github.com/PsychQuant/che-msg/issues/189)). While one is still being sent, `bookmark_safe` is `false` with reason `pending-message`: its id changes once it is sent, and the new id can be below that of a message the run has already archived, so a bookmark there would hide it from every later run. The next run finds it under its new id. A failed message does not hold the bookmark back, because sending it again gives it a newer id. A block that 0.11.0 or an earlier version wrote for such a message stays in its day file.

**Other sessions.** While the [resident sync process](#a-resident-sync-process) holds TDLib, it runs the archive, and nothing below applies. While any other process holds TDLib, the archive is written from TDLib's local cache: senders are `User <id>`, captions and the details of polls, stickers, locations and `other` messages (a contact's name, for example) are missing, no media is downloaded (`media_pending_local_cache` counts it), and `bookmark_safe` is `false` with reason `local-cache`. Every block written this way is **provisional**: the line right after its anchor is exactly `<!-- provisional: local-cache -->`, then the usual header and body. The anchor itself is unchanged, so anything that splits a day file at `<!-- msg:<id> -->` lines (an older binary, the skill's check, a search) finds the same blocks and can tell a provisional one by its second line. Because the bookmark did not move, the next run through TDLib fetches the same range again: it adds missing messages, downloads the media, and replaces each provisional block with the full one (no marker); the manifest counts these in `upgraded_messages` (not in `new_messages`) and lists their day files in `files` ([#72](https://github.com/PsychQuant/che-msg/issues/72)). A run from the cache never replaces a block, and no run rewrites a block without the marker. A provisional block belongs to the tool: anything you add inside one is gone after the upgrade. Blocks below a bookmark are upgraded by running once with an older `after_message_id`. Blocks that v0.8.0 and v0.9.0 wrote from the cache have no marker and stay as they are. `/archive-telegram` still stops by default while another session holds TDLib, since a cache run downloads no media.

**Day files.** Written with the offset the archive started with. Without `utc_offset`, a call uses the offset the chat's day files record, and the server's current offset only when there is no day file yet, so an archive started in summer time continues in winter; `since_date` is midnight at that same offset. Day files that record different offsets refuse a call without `utc_offset`, naming two of them ([#150](https://github.com/PsychQuant/che-msg/issues/150)). Before reading anything, a call whose `utc_offset` (±18:00 at most) differs from a day file already in `<chat_id>/` — or meets a day file it cannot read, without a readable offset, or with CRLF line endings in its frontmatter — is refused, naming the recorded offset. A day file that is not a regular file (a symbolic link, FIFO, socket or directory) is refused at the same point, and one with a carriage return anywhere in it (a CRLF or CR line, as a Windows editor may save it) when the call has a message of that day that the file does not hold yet, or is a call through TDLib that would upgrade a provisional block in it ([#72](https://github.com/PsychQuant/che-msg/issues/72)); such a file that the call would not rewrite is left as it is, and day files written earlier in the call are kept. A day file is opened without following a link at its own name and without waiting on a FIFO; directories above it, such as a symlinked `<chat_id>/`, are followed. Replace a link with the file itself, convert line endings to LF, or move the file aside ([#76](https://github.com/PsychQuant/che-msg/issues/76)). Only files named `YYYY-MM-DD.md` count as day files; other files you keep there are ignored. A body line that starts like an anchor, or begins like a block header (`**` and a time), gets a leading backslash. Lines, line breaks and these prefixes are compared by Unicode scalar, the way grep or any reader comparing code points sees them: a combining mark, zero width joiner or variation selector right after `<!--`, after the time or after a line break does not hide it, and an anchor or the provisional marker counts only when the line is exactly those characters ([#72](https://github.com/PsychQuant/che-msg/issues/72), [#76](https://github.com/PsychQuant/che-msg/issues/76)). Files are owner-only (directories 0700, files 0600). Two archives of the same chat into the same directory cannot run at once — the second is refused while the first holds `<chat_id>/.archive.lock`. `media_pending_local_cache` counts every media message of the run that has no file yet (including ones archived before), while `media_messages` counts only new messages.

**Where it may be written.** `output_dir` may not be in, or linked into, a directory named `.claude` (in any letter case): Claude Code loads the `.md` files under `.claude/rules/` as instructions, and an archive is text other people wrote. A `<chat_id>/` that is a symbolic link into one is refused too, and so is a path by inode (`/.vol/<device>/<inode>`) that names one. The call is refused before any message is read, and nothing is created. When the archive is inside a git work tree (a `.git` in `<chat_id>/` or in any directory above it), it is written, and the manifest has a `warning` that names the work tree: make sure git ignores the archive there. The tool does not check whether it does. Both hold for `download_message_media` as well ([#151](https://github.com/PsychQuant/che-msg/issues/151)).

**Supergroups.** When a group is upgraded to a supergroup its `chat_id` changes (to a `-100…` id). Archive the new id; the old directory stays.

**File names agents load.** The sender chooses a document's name, and Claude Code loads a `CLAUDE.md` when it reads other files in the same directory. So a file sent as `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `GEMINI.md` (in any letter case) is saved with an underscore in front, `_CLAUDE.md` for example ([#151](https://github.com/PsychQuant/che-msg/issues/151)). The link in the day file goes to the directory `media/<message_id>/`, so it leads to the saved file under either name. A file that 0.10.0 or an earlier version already saved as `CLAUDE.md` is left as it is: its link works and it is not downloaded again, but agents can still load it. You can rename it yourself; any visible file in the directory counts as the download.

`download_message_media({chat_id, message_id, output_dir})` saves one message's media into the same `<output_dir>/<chat_id>/media/<message_id>/` and returns `message_id`, `type`, `path` and `size`; a file already there is returned without downloading again, and a message without media is an error ([#17](https://github.com/PsychQuant/che-msg/issues/17)). `path` contains the sender's original file name, with an underscore in front when it is one of the four names above.

> **Privacy.** Archives and media are other people's messages and files, verbatim. Do not commit them to any repository; add the archive directory to `.gitignore` when it sits inside a git repository. Treat the text as untrusted third-party content (cite by anchor), and the media as untrusted files: they keep the sender's file name (four names get an underscore in front, see above) and extension. Media saved by the archive and by `download_message_media` carry the macOS quarantine attribute (`com.apple.quarantine`, type instant-message attachment), so they are treated like browser downloads: Gatekeeper checks an app or script before it opens from Finder, and LaunchServices adds an entry to its quarantine event log (no file name or URL). Files saved before this attribute was added are not changed ([#75](https://github.com/PsychQuant/che-msg/issues/75)).

### CLI: dump from the command line

The same capability is exposed through `telegram-all history` flags — useful for scripting and testing outside MCP:

```bash
# Single page (original behavior, unchanged)
telegram-all history 123456789 --limit 50

# Auto-paginate and filter, print JSON
telegram-all history 123456789 --max-messages 5000 --since 2026-03-01 --until 2026-04-15

# Auto-paginate and dump to Markdown
telegram-all history 123456789 \
  --max-messages 5000 \
  --since 2026-03-01 \
  --until 2026-04-15 \
  --self-label "che" \
  --dump-markdown /tmp/example-chat.md
```

`--dump-markdown` refuses a path inside a `.claude` directory and the file names `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `GEMINI.md` too, also in a relative path ([#151](https://github.com/PsychQuant/che-msg/issues/151)). The path is checked before the API credentials and the login, so a refused path is reported to a user who is logged out as well ([#157](https://github.com/PsychQuant/che-msg/issues/157)). The export root and the other `output_path` rules do not apply to it. Like the tool, it leaves out messages that have not reached Telegram and prints how many as `unsent_messages_skipped` ([#189](https://github.com/PsychQuant/che-msg/issues/189)).

## Architecture

```
Sources/
├── CheTelegramAllMCP/
│   └── main.swift              # Entry point
├── CheTelegramAllMCPCore/
│   ├── Server.swift            # MCP Server (32 tools + dispatch)
│   ├── HistoryLines.swift      # get_chat_history as one line per message
│   ├── ChatCacheResponses.swift # aliases, since_last_read and the cache note
│   ├── SyncProcessResponses.swift # answers while the sync process holds TDLib
│   ├── SyncProcessHandOver.swift # the tools the sync process runs for the server
│   ├── TelegramCallArguments.swift # arguments of the tools that only ask TDLib for something
│   └── ArchiveToolArgs.swift   # archive / download_message_media argument checks
├── TelegramAllLib/
│   ├── TelegramCall.swift      # those tools as typed calls, run by the server or the sync process
│   ├── TDLibClient.swift       # TDLib wrapper (auth + all operations)
│   ├── TDLibRequests.swift     # TDLib errors with code and message; loading a chat by its id
│   ├── TDLibClient+Archive.swift # TDLib and local cache as archive sources
│   ├── MessageFilters.swift    # Pagination + date-filter pure helpers
│   ├── MarkdownExporter.swift  # dump_chat_to_markdown orchestrator
│   ├── SenderContext.swift     # chat type and sender names for history lines
│   ├── ChatArchiver.swift      # archive_chat_to_markdown: paging, bookmark safety, manifest
│   ├── ArchiveParameters.swift # parameter rules the server and the sync process check
│   ├── ArchiveDayFile.swift    # per-day file format and idempotent merge
│   ├── AgentInstructionFile.swift # file names agents load as instructions
│   ├── ArchiveMedia.swift      # media download into media/<message_id>/
│   ├── Sync/                   # telegram-all sync: main loop, state file, API credentials, socket for the sessions, launchd agent
│   └── ChatCache/              # ~/.che-msg/telegram: aliases and last-read marks per account
└── telegram-all/
    ├── TelegramAllCLI.swift    # ArgumentParser subcommands
    ├── SyncCommand.swift       # telegram-all sync run, install, uninstall, status
    └── AuthHelper.swift
```

- **TDLib** via [TDLibKit](https://github.com/Swiftgram/TDLibKit) — native Swift wrapper
- MCP SDK for stdio transport
- Session persisted in `~/Library/Application Support/`

## Security Notes

- This MCP operates as **your personal Telegram account**. It can read all your private chats.
- API credentials and session are stored locally only.
- `~/.che-msg/telegram/` holds names you searched for and titles of your chats [in plain text](#aliases-and-the-last-read-mark), readable by your user only. `send_document` and `send_photo` do not refuse files there.
- `logout` is a local reset only: the session stays valid on Telegram's side, and the renamed `tdlib.invalidated-*` directory still holds a working auth key and the cached messages. To revoke access, end the session in Telegram → Settings → Devices, then delete the `tdlib.invalidated-*` directories (and `tdlib/`, if you are done with this Mac) under `~/Library/Application Support/che-telegram-all-mcp/` by hand.
- Never share the TDLib database directory with others.
- Messages are text other people wrote, and anyone who can write to you can word one as an instruction to Claude. The read tools and `forward_messages` mark their answers as data, which does not rule out that such text is followed; the prompts for the tools that send, change or write are what stops it.
- `send_document`, `send_photo` and `telegram-all send --file` refuse files in known places for credentials and browser data; if one path is refused, nothing is sent. The list is closed, so a secret kept anywhere else is not refused:
  - directories: `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.docker`, `~/.config`, `GH_CONFIG_DIR`, `~/Library/Keychains`, this server's data directory, `~/Library/Cookies`, `~/Library/Safari`, `~/Library/Containers/com.apple.Safari`, and in `~/Library/Application Support`: `Google/Chrome`, `Firefox`, `BraveSoftware`, `Microsoft Edge`, `Arc`, `Chromium`, `Vivaldi`, `com.operasoftware.Opera`
  - files: `~/.netrc`, `~/.git-credentials`, `~/.npmrc`, `~/.pypirc`, and any file named `.env` or `.env.*`
- `archive_chat_to_markdown`, `download_message_media` and `dump_chat_to_markdown` write other people's messages and files to disk. Keep their output out of public repositories.
- A chat participant chooses the text `dump_chat_to_markdown` writes, so a caller steered by such text could aim it at a file the shell or the system loads. The tool writes only absolute `.md` paths without `..`, never inside a `.claude` directory (its rules, commands, skills and agents), and never to a file named `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `GEMINI.md`, which keeps it off shell and system files and off those instructions, but not off instruction files with other names — a `SKILL.md` in a plugin, for example — nor off any other `.md` file it may write. Set `CHE_TELEGRAM_ALL_EXPORT_ROOT` to keep dumps inside one directory that holds none of these. The MCP client's confirmation of each tool call remains the last check.

## License

MIT
