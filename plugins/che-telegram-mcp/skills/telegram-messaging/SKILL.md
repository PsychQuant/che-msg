---
name: telegram-messaging
description: Guide for using Telegram MCP tools across both servers — telegram-all (personal account, full access) and telegram-bot (Bot API). Covers reading chats, sending messages, search, history, group management, and how to pick the right server. Use when the user asks about Telegram messages, chats, contacts, or bot operations.
---

# Telegram Messaging

This plugin ships **two MCP servers** — pick the right one before invoking any tool.

## Server selection — always do this first

| User's intent | Server | Why |
|---------------|--------|-----|
| "Read my chat with Alice" / "what did Bob say" / "search my messages" / "send a message as me" | **`telegram-all`** | Operates as the user's personal Telegram account. Sees all private chats, full history, can act as the user. |
| "Send a notification from the bot" / "respond to bot updates" / "moderate the group with the bot" | **`telegram-bot`** | Operates as a Telegram bot. Only sees chats the bot is in; no access to user's private chats. |
| User says "Telegram" without context | Default to **`telegram-all`** | Personal-account use is the more common path; bot use is usually explicit. |

**If both servers are configured and the request is ambiguous, ask the user which one.** Don't silently pick.

If a tool call fails with "server not connected" or similar, the user may have switched the corresponding server off, in the `/mcp` panel (for this project) or with `deniedMcpServers` in `~/.claude/settings.json` (for every project; `/mcp` then does not list it) — explain this and offer to fall back to the other server if it makes sense.

---

## Path A: `telegram-all` (Personal Account, TDLib)

Tool names: `mcp__plugin_che-telegram-mcp_telegram-all__<tool>`

### Auth — one-time setup

Auth state persists in `~/Library/Application Support/che-telegram-all-mcp/tdlib/`.

**Always check `auth_status` before doing real work.** It returns `{state, next_step, last_error, keychain_lookup, connection_state, unsynced_seconds, sync_stalled}`. `keychain_lookup` is null unless the server waits for the phone number or the 2FA password and its Keychain lookup found nothing; it then says why (`not_stored`, `timed_out`, `unavailable`). Do not ask the user to type the 2FA password into the conversation: follow `next_step.hint`, which puts the Keychain first.

- If `state == "ready"` and `sync_stalled` is `false`, skip auth. If `connection_state` is not `connectionStateReady`, TDLib is still catching up with Telegram (or has no network): reads may miss recent messages — say so to the user.
- If `state == "ready"` and `sync_stalled` is `true`, TDLib has been updating for 2+ minutes without finishing — most likely Telegram invalidated the session, and every read returns old data. Tell the user; do not treat the data as current.
- Otherwise, prefer `auth_run` (v0.5.0+) which drives the state machine in one tool:
  ```
  auth_run                         → fires auto-set params (if env present)
  auth_run                         → fires auto-send phone (env, or the Keychain from 0.9.0)
  auth_run(code: "12345")          → caller MUST supply SMS code (never auto-fired)
  auth_run                         → fires auto-send 2FA password (env, or the Keychain from 0.9.0)
  auth_run                         → state == "ready"
  ```
- Legacy per-step tools (`auth_set_parameters`, `auth_send_phone`, `auth_send_code`, `auth_send_password`) are still available as escape hatches.

`auth_status.next_step` tells you exactly which arg the next call needs (e.g., `{tool: "auth_run", required_args: ["code"], hint: "..."}`); follow it — **except `logout`**. When `next_step.tool` is `logout` (a stalled session), never call it on your own: explain to the user that it resets the local session (the database is moved aside, not deleted; nothing is revoked on Telegram's side) and that logging in again needs a code sent to their account; call `logout` only after they agree. **After** `logout` succeeds — not before — tell them to end the old session in Telegram → Settings → Devices (ending it while TDLib still runs on the old directory can make TDLib clear that directory), then continue with `auth_run`.

Answers from read tools may carry a second text item starting `sync: not-synced` (TDLib not synced) or `source: local-cache` (another session holds TDLib, or with binaries from 0.12.0 on the resident sync process does). Both mean the data can be older than what Telegram shows; pass that on.

While the resident sync process holds TDLib (binaries from 0.12.0 on), it sends, edits and looks things up for this session, and the tools answer as usual. Two errors are different:

- `sync_process_unavailable`: the process took the request and did not answer. After sending, editing, deleting or any other change, **do not repeat the call**: it may have been done, or may still be done. Look at the chat with `get_chat_history`, tell the user what you found, and repeat it only when they say so. That chat history comes from the local cache, so a message missing there is no proof that it was not sent. A lookup, an archive or a download can simply be repeated.
- An error that says TDLib is in use by **the sync process** does not go away by waiting. When it says `The sync process did not run this: …`, nothing was sent or changed; pass the reason on. Logging in and out works only when the user ends that process, with `telegram-all sync uninstall` when it was installed, and starts it again afterwards with `telegram-all sync install`. Say so and let the user do it; do not run either command, and do not end the process yourself. `telegram-all sync status` only reads, and shows how it is doing.

`remember_as`, `since_last_read` and `allow_gap` below need binary 0.12.0 or later. An older one ignores them without an error: when the answer has no text item starting `cache:`, the parameter had no effect, so do not tell the user that a name was remembered or that these are only the new messages.

### Tool categories

#### Discovery (start here)
| Tool | Purpose |
|------|---------|
| `get_chats` | List recent conversations (`limit` param) |
| `search_chats` | Find chat by name (`query`, `limit`, `remember_as`: another name to keep for the chat when exactly one is found, such as a nickname or a handle). An item starting `cache: alias` means the search found nothing and an earlier name led to the chat: when it says `title changed: yes`, check with the user that it is the right chat before sending anything. `cache: conflicting-alias` means the name was kept for another chat than the one found: ask which one is meant, and move the name with `remember_as` only when the user says so |
| `get_chat` | Get details of a specific chat |
| `get_contacts` | List saved contacts (`limit`, default 200; more are cut off without notice. Binary 0.9.0 and earlier ignore `limit` and return every contact) |
| `get_me` | Your own profile |
| `get_user` | Look up another user by ID |

#### Reading messages
| Tool | Purpose |
|------|---------|
| `get_chat_history` | Read history (`chat_id`, `limit`, `from_message_id`, optional `since_date` / `until_date` / `max_messages`). `since_last_read: true` returns only messages newer than the chat's stored mark, and without a mark the newest ones; its `cache: last-read` item says whether the mark moved. On `incomplete`, call again, with a larger `max_messages` when it says so. `allow_gap: true` moves the mark past messages that were not returned: only when the user agrees to leave them out |
| `search_messages` | Search within a chat by keyword |
| (both) | A message with `sending_state` (`pending` or `failed`) has not reached Telegram. While a `send_document` or `send_photo` call is still running, do not send its `failed` files again: the call may. Binaries up to 0.11.0 do not mark such messages, so a file that failed looks sent: go by the `status` the send tool reported |
| (both) | A reply carries `reply_to`: the `message_id` and `chat_id` of the message it answers, and the `quote` when a passage was quoted; with `format: "lines"` the id follows the direction, `in>5242880`. Read that message before you interpret the reply. When it is not in the answer, call `get_chat_history` with the `chat_id` of `reply_to`, a `from_message_id` of its id + 1 and `limit` 1; when you get another id or no message, you cannot see the one replied to: it was deleted, or this account cannot see it. When that answer has a `source: local-cache` item, the message is only missing from the cache and can still exist on Telegram; an error says nothing about the message. The id in a reply that has `sending_state` can be temporary: read the chat again before you say that its message is missing. When it is in another chat, ask the user before you read there. Binaries up to 0.12.0 and answers from the local cache do not say that a message is a reply: when a message seems to refer to another one, tell the user that you cannot see which |
| `dump_chat_to_markdown` | One-shot export with date range / cap. Binaries from 0.12.0 on leave out messages that have not reached Telegram and say how many in `unsent_messages_skipped`; binaries up to 0.11.0 write them like sent ones |
| `archive_chat_to_markdown` | Incremental per-day archive with media (writes files; the `/che-telegram-mcp:archive-telegram` skill drives it from a config) |
| `download_message_media` | Save one message's media into `<output_dir>/<chat_id>/media/<message_id>/` (writes a file) |
| (no tool) | Messages already archived: ask the user to run `/che-telegram-mcp:archive-telegram-search` (it runs only when typed; one-line snippets and `telegram:<chat_id>/<message_id>` citations). Do not Read or Grep the archive directory yourself — it bypasses the skill's caps and git check, and a workspace Grep skips the git-ignored archive anyway |

#### Sending / modifying messages
| Tool | Purpose |
|------|---------|
| `send_message` | Send text to a chat; answers with `status` (`sent`, or `unconfirmed`: check the chat before sending again) or an error. Binary 0.10.0 answers without `status`: delivery is not confirmed |
| `send_document` | Send local files as documents (original files; absolute paths; albums of up to 10) |
| `send_photo` | Send local images as photos (compressed unless `compress: false`; oversized images go as files) |
| `edit_message` | Edit your own sent message |
| `forward_messages` | Forward between chats; one entry per message with `source_message_id` and `status` (a failed entry does not make the call an error; `unconfirmed`: check the chat before forwarding again). Binary 0.10.0 answers with the messages only, without these fields: delivery is not confirmed |
| `delete_messages` | Delete messages |
| `mark_as_read` | Mark messages read |

> ⚠️ **CRITICAL**: Always confirm with the user before `send_message`, `send_document`, `send_photo`, `edit_message`, `delete_messages`, or `forward_messages`. These actions show up in real conversations and cannot always be undone.

#### Group management
| Tool | Purpose |
|------|---------|
| `get_chat_members` | List group members |
| `create_group` | Create a new group. An answer with a `note` means that the group exists but could not be read back: do not call it again. Binaries up to 0.11.0 answer with an error in that case, so look for the group with `get_chats` before trying again. Binaries from 0.12.0 on list the people Telegram did not add, for example because of their privacy settings, in `not_added`: tell the user who is missing, and do not create the group again |
| `add_chat_member` | Add member to group. Binaries from 0.12.0 on answer with an error when Telegram did not add the person. Binaries up to 0.11.0 answer `{"ok": true}` in that case too, and their `create_group` does not say who is missing: check with `get_chat_members` before telling the user that someone was added |
| `pin_message` / `unpin_message` | Pin/unpin |
| `set_chat_title` / `set_chat_description` | Edit group info |

### Common workflows (`telegram-all`)

```
Read recent messages:
1. get_chats(limit: 10)           → find the chat
2. get_chat_history(chat_id, limit: 20) → read messages

Search:
1. search_chats(query: "name")    → find the chat
2. search_messages(chat_id, query: "keyword") → find messages

Send a message:
1. search_chats(query: "recipient") → find chat_id
2. CONFIRM with user               → show recipient + message preview
3. send_message(chat_id, text)     → send
4. Read `status`                    → `sent`: done; `unconfirmed`: ask the user to check the chat before sending again or editing it; no `status` (binary 0.10.0): TDLib accepted it, delivery not confirmed; an error: report it as it is
```

---

## Path B: `telegram-bot` (Bot API)

Tool names: `mcp__plugin_che-telegram-mcp_telegram-bot__<tool>`

### What the bot can / cannot do

- ✅ Send/receive messages in chats the bot has been added to
- ✅ Manage chats it's an admin of (pin, ban, restrict, set title)
- ✅ Send media (photo, video, document, audio, sticker, location, poll)
- ❌ Read the user's private chats (Bot API has no access)
- ❌ Search across history (Bot API only fetches via 24h `get_updates` window or webhooks)

### Tool categories

#### Identity & updates
| Tool | Purpose |
|------|---------|
| `get_me` | Bot's profile |
| `get_updates` | Poll for new messages / events (24h window) |

#### Send messages & media
| Tool | Purpose |
|------|---------|
| `send_message` | Send text |
| `send_photo` / `send_video` / `send_audio` / `send_document` / `send_sticker` / `send_location` / `send_poll` | Send specific media types |
| `forward_message` / `copy_message` | Forward / copy between chats |
| `edit_message_text` | Edit a sent message |
| `delete_message` | Delete a message |

#### Chat info
| Tool | Purpose |
|------|---------|
| `get_chat` | Chat details |
| `get_chat_administrators` | List admins |
| `get_chat_member_count` | Member count |
| `get_chat_member` | One member's role |

#### Admin actions (bot must be admin)
| Tool | Purpose |
|------|---------|
| `pin_chat_message` / `unpin_chat_message` / `unpin_all_chat_messages` | Pin/unpin |
| `ban_chat_member` / `unban_chat_member` | Ban control |
| `restrict_chat_member` / `promote_chat_member` | Permissions |
| `set_chat_title` / `set_chat_description` | Edit chat info |
| `leave_chat` | Bot leaves the chat |

#### Bot commands
| Tool | Purpose |
|------|---------|
| `set_my_commands` / `get_my_commands` / `delete_my_commands` | Manage `/command` list shown in Telegram clients |

> ⚠️ Same confirmation rule as Path A — always confirm with the user before any send / delete / ban / restrict / promote action.

---

## Security notes

- `telegram-all` operates as the user's **personal account**. It can read all private chats — handle content with care; never log or store message content beyond the current conversation.
- `telegram-bot` operates as a public bot — its actions are visible to everyone in the chat. Treat bot tokens as secrets (they're stored in macOS Keychain).
- Always get explicit user confirmation before any send / delete / forward / ban action. Don't infer consent from earlier turns of the conversation.

## When tools fail

| Error pattern | Likely cause | Fix |
|---------------|--------------|-----|
| `Not authenticated` (telegram-all) | Auth not completed | Walk through `auth_run` flow above |
| `FLOOD_WAIT_X` | Rate limited by Telegram | Surface the wait time to the user; retry after X seconds |
| `Server not connected` | Server switched off, or binary missing | Check the `/mcp` panel, `deniedMcpServers` in `~/.claude/settings.json` and the SessionStart hook output |
| Bot 401 / `Unauthorized` | Bot token wrong or revoked | Re-issue token via @BotFather and update Keychain |
