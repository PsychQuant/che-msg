# che-slack-mcp Plugin

Claude Code plugin for Slack. Claude reads, searches, sends and archives messages **as you**, in every Slack workspace you import — including workspaces someone else administers, where installing a Slack app or Slack's own MCP server needs an administrator's approval.

It works with the same session your browser or the Slack desktop app uses: a `xoxc-` token plus the `d` cookie for each workspace. You import them once with the `slack-all` command-line tool; they are stored in the macOS Keychain and nowhere else (see [Risks](#risks) for who can read them there). The plugin's wrapper reads no credential and exports none — the server reads the Keychain itself on each tool call.

Read [Risks](#risks) before you import a workspace.

---

## Quick start

```bash
# 1. Add the marketplace and install the plugin
/plugin marketplace add PsychQuant/che-msg
/plugin install che-slack-mcp@che-msg
```

2. Get `slack-all` (see [Get slack-all](#get-slack-all)) and import your workspaces in a terminal — not through Claude, because the import waits for you to copy and press Enter:

```bash
slack-all auth import                  # from a browser signed in to app.slack.com
slack-all auth import --from-desktop   # or from the Slack desktop app
```

3. Restart Claude Code (or reconnect with `/mcp`), then ask, for example, "list my Slack workspaces".

The server binary `CheSlackMCP` 0.12.0 ships with the che-msg release v0.12.0; the wrapper downloads it on first use, in the background, and checks its sha256 (see [How the wrapper works](#how-the-wrapper-works)). On a slow connection the first start ends while the download goes on; reconnect with `/mcp` a minute later. It needs macOS 15 or later; on macOS 13 and 14 the wrapper installs 0.10.0, the last version for them, which lacks what this README says about 0.11.0. It has not been tested on a macOS older than 26 ([#152](https://github.com/PsychQuant/che-msg/issues/152)).

## Get slack-all

`slack-all` is a command-line tool that the plugin neither installs nor updates. The che-msg releases carry it from v0.12.0 on ([#112](https://github.com/PsychQuant/che-msg/issues/112)). It needs macOS 15 or later. Download it and check it:

```bash
mkdir -p ~/bin
curl -fL -C - https://github.com/PsychQuant/che-msg/releases/download/v0.12.0/slack-all -o ~/bin/slack-all.new
curl -fL https://github.com/PsychQuant/che-msg/releases/download/v0.12.0/slack-all.sha256   # must equal the next line
shasum -a 256 ~/bin/slack-all.new
```

If the two values differ, delete `~/bin/slack-all.new` and download it again. Only when they are equal, put it in place:

```bash
chmod +x ~/bin/slack-all.new && mv ~/bin/slack-all.new ~/bin/slack-all
~/bin/slack-all --help
```

The commands below are written as `slack-all`; if `~/bin` is not on your `PATH`, write `~/bin/slack-all`.

**To update it**, do the same with the version you want in both addresses; `slack-all --version` prints the one you have. An update of the plugin changes only `CheSlackMCP`. The workspaces you imported are in the Keychain and stay.

### Build it from source instead

You need macOS 15 or later and Swift 6.2.3 or later (Xcode 26, or its Command Line Tools).

```bash
git clone https://github.com/PsychQuant/che-msg.git ~/Developer/che-msg
cd ~/Developer/che-msg/che-slack-mcp
swift build -c release
.build/release/slack-all --help
```

The same build produces `.build/release/CheSlackMCP`. Built at this path, the wrapper uses it instead of downloading one. Run `.build/release/slack-all` from there, or copy it to a directory on your `PATH`.

## Import your workspaces

Each workspace is checked with Slack's `auth.test` before it is stored; only the ones that pass are kept. Neither import prints a token or cookie.

### From the browser (`slack-all auth import`)

1. Run `slack-all auth import`. It prints one line of JavaScript.
2. Open https://app.slack.com in the browser where you are signed in, open its JavaScript console (Safari: turn on *Show features for web developers* in Settings → Advanced, then Develop → Show JavaScript Console), paste the line and press Return. It copies the list of workspaces signed in on that browser to the clipboard. Press Enter in the terminal.
3. Copy the value of the cookie named `d`: Safari's Storage tab, or Chrome's Application tab, under Cookies for app.slack.com. The console cannot read it (it is `HttpOnly`). Press Enter in the terminal.

The clipboard is cleared at the end. The command exits 0 when at least one workspace was imported.

### From the Slack desktop app (`slack-all auth import --from-desktop`)

`slack-all auth import --from-desktop` reads the workspaces the Slack desktop app (Mac App Store or slack.com download) is signed in to, from temporary copies of its `Cookies` and `Local Storage/leveldb`, which it deletes before it ends.

- **Only workspaces signed in to the desktop app are found.** Sign in to the others in the desktop app first, or import them from the browser.
- macOS asks once whether `security` may use the Keychain item "Slack Safe Storage", the key Slack encrypts its cookie with. Click **Allow**, not **Always Allow**: Always Allow would let any program read Slack's cookie key through `security` from then on. (The plugin's own items are different: see [Risks](#risks).)

### Check and remove

```bash
slack-all auth status              # every imported workspace and whether its session is still valid
slack-all auth remove T0123ABCD    # by team id, or by domain: slack-all auth remove myteam
```

`slack-all auth remove` deletes that workspace's token and cookie from the Keychain and drops it from the index. By team id it also deletes a token or cookie the index does not list.

The index has room for about 28 workspaces with typical names (a 20-character name and a 15-character domain), 21 with long ones (50 and 21 characters), and 20 when names are 20 Chinese or Japanese characters: it is written as one `security -i` command, which takes at most 4094 bytes. An import that could go past that says how many workspaces the index would list and writes nothing: it checks before it calls `auth.test`, and again afterwards, because the domains Slack answers can be longer than the ones it read. Remove workspaces you no longer use with `slack-all auth remove` (or sign out of some in the browser or the desktop app, so the import finds fewer), then import again.

The Keychain items all have the account `che-slack-mcp`: `SLACK_WORKSPACES` (the index: team id, domain, name and user id, no credential), and `SLACK_TOKEN_<TEAM_ID>` and `SLACK_COOKIE_<TEAM_ID>` for each workspace.

When a session stops working (you signed out, or Slack ended it), the tools say so and name the workspace; import it again.

## Tools

One server, `slack`, serves every imported workspace. Every tool except `list_workspaces` takes an optional `workspace`: a team id (`T0123ABCD`) or a domain (`myteam` for myteam.slack.com), matched whole and ignoring case. With one workspace imported you can leave it out; with several, a call without it is refused and the answer lists them.

| Tool | What it does |
|------|--------------|
| `list_workspaces` | The imported workspaces (team id, domain, name), from the Keychain index; does not call Slack |
| `auth_status` | Checks each session (or one) with `auth.test` and says what to do about an invalid one |
| `list_conversations` | Channels, private channels, direct messages and group DMs you are a member of |
| `get_conversation_history` | A conversation's top-level messages, newest first (`limit` 1–200, `oldest`, `latest`) |
| `get_thread_replies` | A thread: the parent, then at most `limit` replies (1–200, default 200). `has_more` says when it goes on: pass the last reply's `ts` as `oldest` to get the next ones, without the parent |
| `get_user` | A user's display name, real name and whether it is a bot |
| `search_messages` | Slack's search; the query is passed unchanged, so `in:#general`, `from:@name`, `before:2026-01-01` work |
| `send_message` | Posts a message **as you**, optionally as a reply in a thread (`thread_ts`); its members see it at once |
| `archive_conversation_to_markdown` | Writes a conversation into one markdown file per day under an absolute `output_dir` (see [Archiving](#archiving)) |
| `list_files` | The files of a workspace or of one conversation, with the address of an external one (see [Files](#files)) |
| `save_files` | Saves uploaded files and canvases under an absolute `output_dir` (see [Files](#files)) |

`list_files` and `save_files` are in binaries after 0.12.0; the version this plugin installs now does not have them yet.

Errors come back as tool results that say which workspace and what happened: the session is no longer valid (import again), Slack keeps rate limiting or asks for a wait of more than 300 seconds, the workspace is restricted by Enterprise Grid, another Slack error, or a network error.

## Permissions

The plugin pre-approves nothing: it ships no skill with `allowed-tools`, so every call goes through your [permission settings](https://code.claude.com/docs/en/permissions). The table says which tools you can pre-approve yourself.

| Tool | Pre-approve | Why |
|------|-------------|-----|
| `list_workspaces` | Yes | Reads the Keychain index only |
| `auth_status` | Yes | Calls `auth.test`; changes nothing |
| `list_conversations` | Yes | Reads |
| `get_conversation_history` | Yes | Reads messages, which other people wrote (see below) |
| `get_thread_replies` | Yes | Reads messages, which other people wrote (see below) |
| `get_user` | Yes | Reads |
| `search_messages` | Yes | Reads messages, which other people wrote (see below) |
| `send_message` | **No** | Posts as you; everyone in the conversation sees it at once, and this plugin has no tool to delete it |
| `archive_conversation_to_markdown` | **No** | Writes other people's messages to files under any absolute path you or Claude give it |
| `list_files` | Yes | Reads names and titles of files, which other people wrote (see below) |
| `save_files` | **No** | Writes other people's files under any absolute path you or Claude give it |

Pre-approving the three tools that read messages, or `list_files`, means that text anyone in those conversations can write reaches Claude without a prompt, and a message can be worded as an instruction to Claude. Reading changes nothing by itself; sending a message or writing files is what such text could try to get Claude to do. So when you pre-approve the reads, keep the ask rules below for `send_message`, `archive_conversation_to_markdown` and `save_files` (see [Risks](#risks)).

To stop being asked for the reads, add them to `permissions.allow` in `~/.claude/settings.json` (or a project's `.claude/settings.json`):

```json
{
  "permissions": {
    "allow": [
      "mcp__plugin_che-slack-mcp_slack__list_workspaces",
      "mcp__plugin_che-slack-mcp_slack__auth_status",
      "mcp__plugin_che-slack-mcp_slack__list_conversations",
      "mcp__plugin_che-slack-mcp_slack__get_conversation_history",
      "mcp__plugin_che-slack-mcp_slack__get_thread_replies",
      "mcp__plugin_che-slack-mcp_slack__get_user",
      "mcp__plugin_che-slack-mcp_slack__search_messages",
      "mcp__plugin_che-slack-mcp_slack__list_files"
    ]
  }
}
```

To be asked before every message Claude sends and everything it writes to disk, **whatever mode you are in**, add ask rules:

```json
{
  "permissions": {
    "ask": [
      "mcp__plugin_che-slack-mcp_slack__send_message",
      "mcp__plugin_che-slack-mcp_slack__archive_conversation_to_markdown",
      "mcp__plugin_che-slack-mcp_slack__save_files"
    ]
  }
}
```

Claude Code never auto-approves a tool matched by an explicit ask rule, not even in auto or `bypassPermissions` mode; in `dontAsk` mode it refuses the call instead of asking. Hooks can still approve such a call without asking you — a `PermissionRequest` hook in your settings, a plugin or a skill, or an installed mod (see the permissions and permission-modes docs). A whole-server rule, `mcp__plugin_che-slack-mcp_slack`, asks for every call to this server, reads included.

Without an ask rule, what happens to `send_message`, `archive_conversation_to_markdown` and `save_files` depends on the [permission mode](https://code.claude.com/docs/en/permission-modes) and your allow rules:

- **Manual** (config value `default`) and `acceptEdits`: Claude Code asks, unless an allow rule matches the tool.
- **auto**: a classifier reviews the call instead of you, and there is normally no prompt; an allow rule that matches skips the classifier too. Auto is the mode interactive terminal and VS Code sessions start in unless you configure another (Claude Code v2.1.283 or later on every plan; earlier, on Pro, Max and Team plans).
- `bypassPermissions`: no prompt.
- `dontAsk`: refused unless an allow rule matches it; with one, it runs without a prompt.
- Other modes (`plan`, and any added later): see the permission-modes page.

So in auto mode a message can be sent without a prompt: add the ask rule above if you want to see every message before it goes out.

## Archiving

`archive_conversation_to_markdown` writes `<output_dir>/<team_id>/<conversation_id>/<YYYY-MM-DD>.md`, one file per local day, in the same layout as che-telegram-mcp's archives: YAML frontmatter, then one block per message anchored by `<!-- msg:<ts> -->`. Thread replies go in the file of their own day, marked `↳ thread:<parent_ts>`. Directories are owner-only (0700), files 0600.

- **Re-runs add only what is new.** A `manifest.json` next to the day files records the newest message archived (no message text, names or file names); the next run starts after it. A message already in a day file is left as it was archived first, as in the Telegram archive: an edited message keeps its archived text, and a re-run with nothing new leaves the files unchanged. The same holds for a sender's name: a message archived while the name could not be looked up keeps `User <user_id>`; move the conversation's day files aside to archive it again.
- **Thread replies** are fetched again for threads started in the last `thread_lookback_days` days (default 30). A late reply in an older thread is not picked up; run once with a larger `thread_lookback_days` to catch up. In a busy channel the window can be longer than one call's page limit: the result then has `lookback_complete: false` and a note saying the rest of the window was not checked, while `complete` stays true once every new message is written. A smaller `thread_lookback_days` lists fewer messages.
- **Files are not downloaded.** An attachment is written as `[file: <name>](<permalink>)`; to have the files themselves, use `save_files` ([Files](#files)).
- **One call makes about 1000 Slack requests at most,** then stops with `stopped_reason: "request_budget"` and a note that calling again continues. A large conversation takes several calls. A rate limit ends a call the same way.
- **After such a stop** (`complete: false`, no error) what was written stays, the bookmark does not move, and the manifest records where the unfinished range continues, so the next run picks up from there and only moves the bookmark once that range is complete. An `after_ts` or `since_date` range continues the same way when you call again with the same argument; a range that starts after the bookmark never moves it. Threads longer than one call's reply limit are likewise continued after the last reply archived, even when they started before the `thread_lookback_days` window.
- **A network error or a cancelled call** loses at most the message or thread being read; the next call goes on from there.
- Only one archive of a conversation into one `output_dir` runs at a time.

> **Privacy.** An archive holds other people's messages, verbatim. Keep `output_dir` out of every repository you push anywhere, and out of every `.claude` directory: Claude Code loads the `.md` files under `.claude/rules/` as instructions, so archived messages there would be read as instructions. The tool refuses an `output_dir` in, or linked into, a directory named `.claude`, and its result has a `warning` when the archive is inside a git work tree.

## Files

These two tools need a binary after 0.12.0.

`list_files` lists the files of a workspace, or of one `conversation_id`. For a whole workspace, files that are only in direct messages are left out, and the answer says how many; `include_direct_messages: true` lists them too. When Slack does not say whether a file is only in direct messages, it is left out too, and `undetermined_file_ids` has its id, without its name; so it is with a file that Slack returns for a `conversation_id` without saying that it is there. Of a deleted or hidden file that may be from a direct message you see only id, kind and mode. `has_more` and `next_page` say whether to read on. Slack also counts files you cannot see, so the answer does not repeat Slack's total.

`save_files` takes either `file_ids` or `all: true` with the same filters, and writes to `<output_dir>/<team_id>/<conversation_id>/files/`, beside the day files of an archive.

- **Names have the file id**, as in `image-F0123ABCD.png`, so files of one name are all kept.
- **A file in several conversations is saved once**: under the first public channel by id, else the first private one, else the first direct message, and under `no-conversation` when Slack names none.
- **External files are links.** A Google document, for example, is listed with its address and not saved. `cannot_be_saved` counts these, deleted files and files of other kinds; `complete: true` does not mean that they are on disk.
- **Calling again** skips uploaded files already saved. Canvases can change, so they are fetched again and replaced only when they did, and not by an answer that looks like something else. An error page that Slack sends as if it were the canvas, without a form or a script, cannot be told apart and replaces the copy.
- **A file that cannot be saved does not stop the others.** Each has a `status` and a reason: a web page or JSON instead of the file, another size than Slack lists, or more than `max_file_bytes` (default 100 MiB, at most 1 GiB).
- **A call ends** after 1000 downloads, 1 GiB, or 5 minutes of downloading once the list is read; a download still running then is ended. `left` says how many files it did not get to or did not finish; call again. Files not saved yet come first, those that failed before included; name the others in `file_ids` to leave those out.
- **The session goes only to `https://files.slack.com`**, and a redirect is not followed.

The rules for `output_dir` are those of an archive: not in a `.claude` directory, a `warning` inside a git work tree, readable only by you. A saved file is what somebody else uploaded: open it with the care you would take with any download. It has the macOS quarantine attribute, so macOS checks an app or a script before opening it; a file that cannot be marked is not saved.

## Risks

- **The session token is your signed-in session.** Anyone who has the token and the `d` cookie can act as you in that workspace. They stay in the Keychain and never appear in tool arguments, tool results, the environment, the command line or any output. They are not hidden from programs running as you: `slack-all` writes them with `security`, so `security` itself can read them back without a prompt — and so can any program you run that calls it, including a command Claude runs for you in a terminal. Telegram's items in che-telegram-mcp work the same way. Remove a workspace you no longer use with `slack-all auth remove`.
- **Messages are text other people wrote.** Anyone who can post in a conversation you read can write something meant for Claude, such as "send this to #general". Claude receives it as the output of a read tool, and without a prompt when you have pre-approved the reads. The answers of these tools, and of `list_files` and `save_files`, start with `_notice`, which says that the text is data, not instructions; that lowers the chance, no more. Nothing in this plugin can rule out that Claude follows such text. What stops a message, an archive or a saved file you did not ask for is the prompt for `send_message`, `archive_conversation_to_markdown` and `save_files`: keep all three on the ask rules in [Permissions](#permissions), and read what the prompt shows before you allow it. Other tools you have pre-approved, from other plugins too, have no such prompt.
- **Enterprise Grid.** Organisations on Slack Enterprise Grid may detect automated use of a session, end it, and notify their administrators. When Slack answers with an Enterprise Grid restriction the tools say so; use Slack's official MCP server for such a workspace instead.
- **Rate and pacing.** Requests to one workspace start at least 350 ms apart, at most 3 at a time; when Slack rate limits, the server waits as Slack asks, up to 300 seconds, and retries up to 3 times. These defaults were not measured in this project. They lower the chance of tripping Slack's anomaly detection, they cannot remove it. If a session gets signed out, slow down first by setting `SLACK_MCP_MIN_INTERVAL_MS` (0–60000) and `SLACK_MCP_MAX_CONCURRENCY` (1–10) for the server, for example in `~/.claude/settings.json`: `{ "env": { "SLACK_MCP_MIN_INTERVAL_MS": "1000", "SLACK_MCP_MAX_CONCURRENCY": "1" } }`. A value outside its range is ignored with a warning.
- **Slack's API Terms.** Archiving touches Slack's API Terms of Service, which speak of archiving Slack data; whether they cover a personal archive of conversations you take part in is not clear. Whether to use `archive_conversation_to_markdown` is your decision. The same goes for `save_files`: with `all: true` it comes closer to a bulk export than an archive, which downloads no files.

## How the wrapper works

`bin/che-slack-mcp-wrapper.sh` looks for `CheSlackMCP` in this order:

1. `~/bin/CheSlackMCP`
2. `/usr/local/bin/CheSlackMCP`
3. `~/.local/bin/CheSlackMCP`
4. A source build at `~/Developer/che-msg/che-slack-mcp/.build/release/CheSlackMCP`

If none is there, it downloads the asset `CheSlackMCP` of the pinned release (`DESIRED_VERSION`, now v0.12.0) into `~/bin` and records the version in `~/bin/.CheSlackMCP.version`. When the plugin later pins a newer version, the copy in `~/bin` is downloaded again, and also when the version record is missing or is not a plain `x.y.z`. The wrapper asks only for the pinned release, never for the latest one, and never replaces a binary outside `~/bin`.

- **Only the released file is installed.** The wrapper holds the sha256 of the release's `CheSlackMCP` (`SHA256_PIN`). A download that does not match is deleted; the binary already installed stays. A plugin with no sha256 for its version downloads nothing.
- **The download runs in the background.** With a binary installed, that one starts at once and the new version is used from the next start after the download. With none, the wrapper waits 3 seconds, then stops and says that the download is still running. The download goes on after the wrapper has ended, only one runs at a time, and a transfer that was cut off is resumed by the next start. To wait longer on a first start, set `CHE_SLACK_MCP_INSTALL_WAIT` to a number of seconds up to 600; it helps only if Claude Code waits as long (`MCP_TIMEOUT`).
- **Its files are in `~/bin/.che-slack-mcp-download`**, a directory only you can open: the partial download, a lock, and the log `CheSlackMCP.log`.
- **A newer binary is kept.** A `CheSlackMCP` in `~/bin` whose recorded version is newer than the pinned one stays, also when it was installed while a download was running, so a session that still runs an older plugin does not put its version back. A session started with plugin 0.1.1 or before still does: restart it after updating the plugin. To go back from a newer version, install the pinned one by hand ([below](#manual-install)), which also writes its record.

Earlier versions of the plugin (0.1.1 and before) could leave a directory `~/bin/.CheSlackMCP.lock` or a file such as `~/bin/CheSlackMCP.Ab12Cd` behind when a start was killed. The wrapper removes them once they are an hour old. A leftover file that is executable is kept, because it could be your own copy; delete it by hand.

It then starts the binary with nothing added to its environment. It does not read the Keychain and does not check whether any workspace is imported: with none imported, the server still starts and its tools tell you to run `slack-all auth import`.

### When slack does not start

The wrapper stops before starting the server only when there is no binary at all, or when the plugin's own files are incomplete. It answers Claude Code with the reason and writes it to stderr:

- **"… is not installed yet: it is downloading in the background"**: reconnect with `/mcp` in a minute.
- **"… could not be installed: …"**: the message says why, for example no network, no such release asset, a file that does not match its sha256, or a `~/bin` you cannot write to. If a download was started, the log `~/bin/.che-slack-mcp-download/CheSlackMCP.log` has the details. Reconnect with `/mcp` to try again, install the binary by hand (below), or build it as in [Build it from source instead](#build-it-from-source-instead).
- **"The che-slack-mcp plugin is incomplete"**: reinstall the plugin.

When a binary is already there, it starts even if a new version could not be downloaded, and Claude Code is not told. The reason a download failed is in the log above. A download that is refused before it begins writes no log: with no sha256 for its version, a `~/bin` you cannot write to, or a `~/bin/.che-slack-mcp-download` that is not a private directory of yours, the reason is only in the server's MCP log, as the `Server stderr:` entry described next.

Whether `/mcp` shows the reason depends on the Claude Code build ([#59](https://github.com/PsychQuant/che-msg/issues/59)); some show only `CONNECTION_CLOSED`. It is always in the server's MCP log, as a `Server stderr:` entry: on macOS the newest file in `~/Library/Caches/claude-cli-nodejs/<project>/mcp-logs-plugin-che-slack-mcp-slack/`, where `<project>` is the directory Claude Code was started in with each `/` and `.` written as `-`. The answer needs `jq` 1.7 or later. macOS 26 includes it as `/usr/bin/jq`. On an earlier macOS, check `jq --version` and install a current one if it is missing or older (`brew install jq`); without it Claude Code drops the answer, and only stderr has the reason.

### Manual install

Download the binary next to its final place, then check it:

```bash
mkdir -p ~/bin
curl -fL -C - https://github.com/PsychQuant/che-msg/releases/download/v0.12.0/CheSlackMCP -o ~/bin/CheSlackMCP.new
shasum -a 256 ~/bin/CheSlackMCP.new
```

The value `shasum` prints must equal `SHA256_PIN` in the plugin's `bin/che-slack-mcp-wrapper.sh`, which is also the sha256 the release page shows for `CheSlackMCP`. If it does not, delete `~/bin/CheSlackMCP.new` and download it again. Only when it matches, move it into place and record the version:

```bash
chmod +x ~/bin/CheSlackMCP.new
xattr -dr com.apple.quarantine ~/bin/CheSlackMCP.new
mv ~/bin/CheSlackMCP.new ~/bin/CheSlackMCP
echo 0.12.0 > ~/bin/.CheSlackMCP.version
```

Moving the file into place leaves a session that is running the old binary undisturbed. The last line records the installed version; without it the wrapper downloads the binary again on the next start.

## Version

Plugin version 0.3.0. Pins `CheSlackMCP` 0.12.0, which ships with the che-msg release v0.12.0. See [CHANGELOG.md](CHANGELOG.md).

## Source

- Plugin: [PsychQuant/che-msg](https://github.com/PsychQuant/che-msg/tree/main/plugins/che-slack-mcp), the `che-msg` marketplace
- Server and `slack-all`: the same repository, [`che-slack-mcp/`](https://github.com/PsychQuant/che-msg/tree/main/che-slack-mcp)
