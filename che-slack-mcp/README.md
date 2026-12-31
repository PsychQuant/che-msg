# che-slack-mcp

Swift native MCP server for Slack, signed in as **you**. It uses the session your browser or the Slack desktop app already has — a `xoxc-` token plus the `d` cookie for each workspace — so it reaches every workspace you are a member of, including ones whose administrators have not approved a Slack app or Slack's own MCP server.

Through Claude you can list your conversations, read and search messages, send messages, archive a conversation into one markdown file per day, and list and save files. One server process serves every imported workspace.

Credentials live only in the macOS Keychain. They are imported with the `slack-all` CLI and read by the server on each tool call; they never pass through tool arguments, the environment or the command line. Any program running as the user can read them back with `security` without a prompt, as with che-telegram-mcp. Read the risks in the [plugin README](../plugins/che-slack-mcp/README.md#risks) first.

## Build

Requires macOS 15+ and Swift 6.2.3 or later (Xcode 26 or its Command Line Tools).

```bash
git clone https://github.com/PsychQuant/che-msg.git
cd che-msg/che-slack-mcp
swift build -c release
```

Binaries: `.build/release/CheSlackMCP` (the MCP server) and `.build/release/slack-all` (the CLI). Building is optional: the che-msg releases carry `CheSlackMCP`, and from v0.12.0 on `slack-all` too. How to download and check `slack-all` is in the [plugin README](../plugins/che-slack-mcp/README.md#get-slack-all).

## Import workspaces (`slack-all`)

Run these in a terminal; the imports wait for you to copy something and press Enter.

| Command | What it does |
|---------|--------------|
| `slack-all auth import` | Prints a line to paste into the JavaScript console of app.slack.com, which copies every workspace signed in on that browser; then asks you to copy the `d` cookie. Each workspace is checked with `auth.test` and only the ones that pass are stored. The clipboard is cleared at the end. |
| `slack-all auth import --from-desktop` | Reads the workspaces signed in to the Slack desktop app from temporary copies of its `Cookies` and `Local Storage/leveldb` (deleted before it ends), decrypting the cookie with the Keychain item "Slack Safe Storage". When macOS asks, click Allow, not Always Allow. Only workspaces signed in to the desktop app are found. |
| `slack-all auth status` | Lists the imported workspaces and whether each session is still valid. |
| `slack-all auth remove <workspace>` | Deletes a workspace's token and cookie from the Keychain and drops it from the index; takes a team id (`T0123ABCD`) or a domain (`myteam`). A team id also works for a token or cookie the index does not list, which an import that stopped half-way can leave. |

In the first step of `slack-all auth import`, the printed line goes into the browser's JavaScript console, not into the terminal. The error that stops that step says what the clipboard held instead of the workspace list: no text, text that is not JSON (often something copied earlier, since the clipboard stays as it was when the console command fails), JSON that is not a list, an empty list, or a list in which no workspace is complete. A workspace without a string `id`, `domain`, `name` and `token` is skipped, with the number skipped and the missing fields printed; the complete ones are imported.

Both imports verify every workspace first and store afterwards. The user id in the index is the one `auth.test` answers, and so is the domain when Slack's address for the workspace is `<domain>.slack.com`; otherwise (Enterprise Grid) the domain from the browser or the desktop app is kept. A workspace imported with an earlier version keeps the identity it was stored with until it is imported again.

When a workspace's token or cookie cannot be written, its line in the output says what its two Keychain items hold now:

- The earlier session: the earlier token and cookie were put back, or had not changed.
- Nothing: both items were deleted, because there was no earlier session or it could not be put back.
- Unknown: undoing the write failed as well, so the two items may not belong together. Import the workspace again.
- The same as before: an item that was already there could not be read, so nothing was written. If this keeps happening, run `slack-all auth remove <team id>`, or, when that fails too, delete the item in Keychain Access, and import again.

If the import is killed between the two writes, a new token can be left beside an old cookie. A token and cookie that do not belong together are reported as an invalid session; importing the workspace again repairs it.

No command prints a token or cookie. Exit status: `auth import` 0 when at least one workspace was imported; `auth status` 0 when at least one is imported and every one is valid.

### Keychain layout

| Account | Service | Value |
|---------|---------|-------|
| `che-slack-mcp` | `SLACK_WORKSPACES` | The index: team id, domain, name and user id of each workspace (JSON, base64-encoded); no credential |
| `che-slack-mcp` | `SLACK_TOKEN_<TEAM_ID>` | That workspace's `xoxc-` token |
| `che-slack-mcp` | `SLACK_COOKIE_<TEAM_ID>` | That workspace's `d` cookie |

Values are written with `security -i` from stdin, so they never appear in a process's arguments, and read with `security find-generic-password` (10 s timeout, nothing cached).

`security -i` reads a command line of at most 4094 bytes, and the index is written in one, which limits how many workspaces it can list. Measured (`IndexCapacityTests`), with 11-character team and user ids unless noted:

| Entries | Workspaces that fit |
|---------|---------------------|
| Short: 9-character ids (`T0123ABCD`), 8-character domain, 10-character name | 35 |
| Typical: 15-character domain, 20-character name | 28 |
| Long: 21-character domain, 50-character name | 21 |
| 15-character domain, name of 20 Chinese or Japanese characters | 20 |

Before an import calls `auth.test` or writes anything, it checks that the index it could leave (the workspaces already imported plus every one it found in the browser or the desktop app) fits, and it checks again with the verified workspaces before the first write. When it would not, the import writes nothing and says how many workspaces the index would list. `slack-all auth remove` frees room.

Only one `slack-all` at a time changes these items: an import (while it stores, not while it waits for you or for Slack) and a removal hold a lock on the empty file `~/Library/Application Support/che-slack-mcp/workspaces.lock`. A command that cannot get it within 30 seconds stops and changes nothing.

## Installation

### Option A: the Claude Code plugin (recommended)

```bash
claude plugin marketplace add PsychQuant/che-msg
claude plugin install che-slack-mcp@che-msg
```

The plugin's wrapper downloads `CheSlackMCP` from the che-msg release it pins, or uses a build at `~/Developer/che-msg/che-slack-mcp/.build/release/CheSlackMCP`. It neither installs nor updates `slack-all`; [download it](../plugins/che-slack-mcp/README.md#get-slack-all) yourself. See [plugins/che-slack-mcp](../plugins/che-slack-mcp/).

### Option B: Claude Code CLI

```bash
claude mcp add che-slack-mcp -s user -- /path/to/che-slack-mcp/.build/release/CheSlackMCP
```

No `-e` is needed: the server reads the Keychain itself.

## Environment Variables

| Variable | Required | Description |
|----------|----------|-------------|
| `SLACK_MCP_MIN_INTERVAL_MS` | No | Minimum time between the starts of two requests to one workspace, 0–60000 (default `350`) |
| `SLACK_MCP_MAX_CONCURRENCY` | No | Requests in flight per workspace, 1–10 (default `3`) |

A value outside its range is ignored with one warning on stderr. The defaults come from another Slack MCP server and were not measured here; they lower the chance of Slack ending the session as automated, they cannot remove it.

## Tools (11)

Every tool except `list_workspaces` takes an optional `workspace`: a team id or domain, matched whole and ignoring case. It may be left out when exactly one workspace is imported; otherwise a call without it, or with one that matches nothing, is an error that lists the imported workspaces.

### Workspaces

| Tool | Description |
|------|-------------|
| `list_workspaces` | Imported workspaces (team id, domain, name), from the index; does not call Slack |
| `auth_status` | `auth.test` for one or every workspace, with an error class and what to do for each invalid one |

### Read

| Tool | Description |
|------|-------------|
| `list_conversations` | Public and private channels, DMs and group DMs you are a member of |
| `get_conversation_history` | Top-level messages, newest first; `limit` 1–200 (default 50), `oldest`, `latest` |
| `get_thread_replies` | The parent message, then its replies, oldest first; `limit` 1–200 replies (default 200). To read on, pass the last reply's `ts` as `oldest`: only the replies after it come back, without the parent |
| `get_user` | Display name, real name, and whether the account is a bot |
| `search_messages` | Slack search; the query is passed unchanged; `count` 1–100 (default 20) |

The results of `get_conversation_history`, `get_thread_replies`, `search_messages`, `list_files` and `save_files` start with a fixed field, `_notice`, which says that the text and names were written by people on Slack and are data, not instructions. It lowers the chance that Claude follows a request written in a message; it cannot prevent it. What stops a message from being sent is the permission prompt for `send_message`, so keep it, above all when the read tools are pre-approved ([Risks](../plugins/che-slack-mcp/README.md#risks)).

### Write

| Tool | Description |
|------|-------------|
| `send_message` | Posts as you; `thread_ts` replies in a thread; `text` 1–40000 characters; returns the new message's `ts` |

### Archive

| Tool | Description |
|------|-------------|
| `archive_conversation_to_markdown` | Writes `<output_dir>/<team_id>/<conversation_id>/<YYYY-MM-DD>.md`, one file per local day |

### Files

In binaries after 0.12.0.

| Tool | Description |
|------|-------------|
| `list_files` | Files of the workspace, or of one `conversation_id`, with name, kind, size, sender and conversations; `page` reads on. Files that are, or may be, only in direct messages are not listed unless `include_direct_messages` is true ([which ones](#saved-files)) |
| `save_files` | Writes uploaded files and canvases to `<output_dir>/<team_id>/<conversation_id>/files/<name>-<file id>.<extension>`: the ones in `file_ids`, or `all` of them with the filters of `list_files`; `max_file_bytes` up to 1 GiB (default 100 MiB) |

## Errors

Every failure is a tool result with `isError: true`, in one of five classes:

| Class | When | What the message says |
|-------|------|-----------------------|
| Session invalid | `invalid_auth`, `not_authed`, `token_revoked`, `account_inactive` | Which workspace, and to import it again with `slack-all auth import` or `slack-all auth import --from-desktop` |
| Rate limited | HTTP 429 or `ratelimited`, after 3 retries; at once when Slack asks for a wait over 300 s | When to try again |
| Enterprise Grid | An `enterprise_…` error or `team_is_restricted` | That Enterprise Grid may end automated sessions; use Slack's official MCP server for that workspace |
| Other Slack error | Any other `ok: false` | Slack's error string |
| Network | The request did not complete | The network error |

A tool call the client cancels ends at once, also while it waits for a free request slot or for `Retry-After`, and sends nothing more to Slack. If `send_message` is cancelled after its request went out, the result says that the message may have been posted.

## Archive format

Each day file starts with YAML frontmatter (`team_id`, `conversation_id`, `date`, `utc_offset`) and holds one block per message: `<!-- msg:<ts> -->`, a header `**HH:mm sender**：` (a thread reply adds `↳ thread:<parent_ts>`), then the text with Slack markup turned into markdown (`<@U123>` → `@name`, `<#C123|general>` → `#general`, `<https://x|label>` → `[label](https://x)`). The sender is `我` for your own messages, else the user's display name, `Bot <bot_id>` or `User <user_id>`. Attachments are written as `[file: <name>](<permalink>)`; the archive downloads nothing, `save_files` does. Directories are 0700, files 0600.

`output_dir` may not be in, or linked into, a directory named `.claude` (in any letter case): Claude Code loads the `.md` files under `.claude/rules/` as instructions, and an archive is text other people wrote. The call is refused before Slack is called. When the archive is inside a git work tree (a `.git` in the conversation's directory or in any above it), it is written, and the result has a `warning` that names the work tree: make sure git ignores the archive there. The tool does not check whether it does.

One archive keeps one `utc_offset`. Without the argument, a call uses the offset the conversation's day files were written with, and the server's current offset only when there is no day file yet, so an archive started in summer time continues in winter. A given `utc_offset` that differs from the day files' is refused.

A `manifest.json` per conversation records the newest message archived and the latest reply of recent thread parents — never message text, names or file names. Without `after_ts` or `since_date`, a run writes only what is newer than the manifest and re-fetches replies for thread parents of the last `thread_lookback_days` days (default 30, 0–365). A message already in a day file is left as it was archived first (as in the Telegram archive), so an edited message keeps its archived text. A run cut short by rate limiting, or by a per-call limit before it has written every new message, returns `complete: false` without an error: the files written stay, the bookmark does not move, and the manifest records where the unfinished range continues, so calling again until `complete` is true picks up from there. The limits are 50 history pages, 5 reply pages per thread, and a budget of 1000 Slack requests in all (history pages, reply pages and name lookups; about 6 minutes at the default pacing). A call does not stop at the budget before it has moved the archive forward, and it still looks up the names of the messages it has read, which can take up to about 1000 requests more: every sender's name, and mentioned users until the call has made 2000 requests. A mention after that is written as `@<user_id>` and stays so. Listing the lookback window counts in the same page limit but does not make `complete` false: every result has `lookback_complete`, false when the call did not list the whole window, and a complete call then adds a `note` that the thread parents in the rest of the window were not checked for new replies; a smaller `thread_lookback_days` lists fewer messages. An `after_ts` or `since_date` range continues the same way when called again with the same argument, and moves the bookmark only when it starts at or before it. A thread longer than one call's reply limit is continued on later runs too, even when its parent is older than the lookback window; while one is left, a range stays recorded, so that the next call with the same argument reads only what is newer. A call with another argument reads its range from the newest message again, and when it finds nothing new to write there it still continues one such thread, whatever is left of the budget.

`stopped_reason` says why a run ended early:

| `stopped_reason` | Meaning | What to do |
|---|---|---|
| `rate_limited` | Slack kept rate limiting, or asked for a wait over 300 s | Call again after `retry_after_seconds` |
| `request_budget` | The call used its 1000 requests. `complete` is true when only thread parents of the lookback window were left unchecked | Call again; the `note` says what is left |
| `no_progress` | The call is not complete, yet it wrote nothing and moved nothing: Slack says there is more but gives no way to read it | Do not call again the same way until Slack answers differently |

The day files are written, and the manifest with where to continue, after every history page and every continued thread, and also when a Slack or network error or a cancellation stops the call part way through one: the messages and replies read before that are written and recorded, without another request. So a network error, a session that ended, or a cancelled call loses only the message or thread being read, and calling again goes on from there, also when a client with a fixed time limit cancels every call. A server that is killed keeps everything up to the last page or continued thread. A message or reply is written only once the names of its sender and of the users it mentions are looked up, one request for each name the call does not know yet (mentioned users only as far as the request budget allows). When a call is stopped before that, the server remembers the names it had found for that message, and the next calls look up only the others. It also remembers each thread of the lookback window that, read to its end, held nothing newer than the reply recorded, although Slack's `latest_reply` says there is something, and does not ask for it again while both stay the same, so that the next call gets to the threads behind it. Both are kept in the server's memory only, never on disk, for the 20 archives used last and up to 5000 names and 10000 threads each, and dropped by the first call that ends without an error or a rate limit. So calls always cancelled at the same request get no further only when they are cancelled before a thread's first replies (up to 5 requests) or before one more name of the same message, or when the server is restarted between them and that message's lookups, or the threads that hold nothing newer, take more requests than one call makes. Replies can be missed: those Slack returns only later under the same `latest_reply`, when no call asks for their thread again before its parent is older than `thread_lookback_days`. A larger `thread_lookback_days` still finds them; if the thread is still remembered, only the call after the first one that ends normally asks for it. When a day file or the manifest cannot be read or written, the files written before that stay, but messages read and not recorded yet are read again. The error result says how many messages were written, and whether calling again continues from there or reads the same range again.

## Saved files

`output_dir` follows the rules of the archive: an absolute path, not in a `.claude` directory, a `warning` inside a git work tree, directories 0700 and files 0600, nothing written through a symbolic link. While a conversation's files are saved, no archive of it into the same `output_dir` runs, and the other way round.

- **Direct messages.** For a whole workspace, `list_files` and `save_files` with `all` use a file only when Slack says that one of its conversations is a channel. The server asks for your conversation list and, for ids that are not in it (archived ones, public channels you have not joined), `conversations.info`, for up to 100 ids a call. Files only in direct messages are counted in `direct_message_files_left_out`. Files for which Slack does not say are left out as well: `undetermined_file_ids` names them by id only. Use `include_direct_messages`, or `file_ids`, to get them; files named by `file_ids` are saved wherever they are. With `conversation_id`, only files that Slack says are in that conversation are used; the ids of others it returns are in `undetermined_file_ids`. Deleted files and those hidden by the plan are always listed, but with id, kind and mode only when they may be from a direct message you did not ask for.
- **Where a file goes.** A file shared in several conversations is saved once: under the first public channel by id, else the first private one, else the first direct message; under `no-conversation` when Slack names none. A copy already saved under any conversation of the workspace counts and stays where it is, also when the file is shared elsewhere later.
- **Its name** always has the file id, so two files called `image.png` are both kept and the next call finds them.
- **What is saved.** Uploaded files and canvases. An external file (a Google document, for example) is only listed with its address (`link`). A deleted file, one hidden by the workspace's plan, or one of another kind (an e-mail, for example) is `unavailable`. `cannot_be_saved` counts all of these.
- **`complete`** is true when the whole list was read, every wanted file was looked at and none failed, was left, or was left out as undetermined. It does not mean that the files in `cannot_be_saved` are on disk.
- **Calling again.** An uploaded file is skipped when the copy has the size Slack lists. A canvas is fetched every time, because Slack documents no field that says it changed, and replaced only when it did. An empty canvas is saved empty with a `note`, but never replaces a copy with content.
- **What is refused.** A web page or JSON instead of the file, a size other than Slack's, for a file without a listed size another type than the listed one, a page with a password field or a sign-in form or anything but a page or text instead of a canvas, a compressed answer, a redirect, more than `max_file_bytes`. The file is `failed` with the reason and the others go on. When the session has ended, the call ends with that error. A copy of a canvas that is not empty also stays when the new answer has a form or a script and the copy has none, or when one is a page and the other text. **What it cannot tell:** an error page with status 200 and without any of these signs looks like a canvas, so it is saved and replaces the copy. Keep a backup of canvases that matter.
- **Quarantine.** Every saved file has the macOS attribute `com.apple.quarantine`, like a browser download and like the media of a Telegram archive, so macOS checks an app or a script in it before opening. A file that cannot be marked is not saved, and is reported.
- **Limits.** One call ends after 1000 downloads, 1 GiB, or 5 minutes of downloading, not counting the time to read the list, with `left` and `stopped_reason`. A download still running when the time is over is ended and its file counted in `left`; a file that needs longer than that on your connection cannot be saved. The next call takes files not saved yet first, those that failed included; when they fail each time they use its budget, so leave them out by naming the others in `file_ids`. Canvases already saved are compared last, the one compared longest ago first; with more canvases than one call can fetch, `complete` stays false, and the `note` says so.

The token and the cookie are sent only to `https://files.slack.com`, and a redirect is not followed. Slack's own count of files also has files you cannot see, so no result is based on it.

## Architecture

| Target | Role | Depends on |
|--------|------|------------|
| `SlackWebLib` | Slack Web API client, errors, pacing, Keychain read and write | Foundation only |
| `CheSlackMCPCore` | MCP tools, workspace selection, archive, saved files | SlackWebLib + MCP SDK |
| `SlackAllCore` | Clipboard and desktop imports, status, remove | SlackWebLib |
| `CheSlackMCP` | MCP server entry point | CheSlackMCPCore |
| `slack-all` | CLI | SlackAllCore + ArgumentParser |

## Testing

```bash
swift test
```

The tests run offline: Slack is a fake transport, the Keychain a scratch keychain file, and the desktop import reads synthetic fixtures encrypted with a test key.

## License

MIT
