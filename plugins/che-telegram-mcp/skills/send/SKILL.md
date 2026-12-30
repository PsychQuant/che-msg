---
name: send
description: Send a Telegram message or local files to a chat
disable-model-invocation: true
argument-hint: "[chat] [message] [files]"
allowed-tools:
  - mcp__plugin_che-telegram-mcp_telegram-all__auth_status
  - mcp__plugin_che-telegram-mcp_telegram-all__search_chats
---

# Send Telegram Message

1. Check `auth_status` — must be "ready"
2. If user didn't specify a chat ID, use `search_chats` to find the target chat by name
3. Confirm the recipient, the message and every file path with the user before sending
4. Send:
   - text only: `send_message`
   - files: `send_document` (original files) or `send_photo` (photos, compressed by Telegram; pass `compress: false` when the user wants originals). Paths must be absolute. Put the message in `caption`: it goes on the first file. More than 10 files go out as albums of up to 10, in order.
5. Report the result. For a text message: an error result, report the error as it is, and say that the message was not sent only when the error shows it (an error of the type `sync_process_unavailable`, for a message or for files, does not: it may have been sent, so tell the user to check the chat, and do not send again before they say so); `status` `sent` means it was sent; `status` `unconfirmed` means no result arrived in time, so tell the user to check the chat before sending again or editing it, since it may already have arrived (telegram-all 0.10.0 answers without `status`: say that TDLib accepted the message and that delivery is not confirmed; this does not apply to `send_message` of telegram-bot, which never has a `status` and answers after Telegram has accepted the message). For files, report each file's `status`; a `failed` file with `Too Many Requests: retry after N` was held back by Telegram's rate limit, and so were the files of its album that failed with `Group send failed`: say so, and send only the failed files again, after N seconds and with the user's agreement. Binaries from 0.12.0 on wait and send files with `Too Many Requests` again by themselves when the wait fits in `timeout_seconds`, default 300, so for many files give a longer one. They never send an album with a `Group send failed` file again, whatever the timeout: only a new call that the user agrees to sends its files. In binaries from 0.12.0 on a `failed` file was not sent, and one whose error starts with `Not sent` was never tried, because an earlier file stopped the call or the call was cancelled: say so, and send it only with the user's agreement. Binaries up to 0.11.0 also report `failed` with error code 0 when Telegram may have accepted the file: tell the user to check the chat first. For an `unconfirmed` file, tell the user to check the chat before sending it again, since it may already have arrived.

**Always confirm before sending** — messages and files cannot be unsent from the recipient's view.
