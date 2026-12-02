# telegram-file-sending Specification

## Purpose

Send local files from the user's own Telegram account through the `telegram-all` MCP server, so that an agent can deliver files the way the user would in a Telegram client: several at once, with the description in the same message, photos compressed unless the user says otherwise, and a per-file report of what was delivered.

## Requirements

### Requirement: File-sending tools are offered

The server SHALL offer two tools that send local files from the user's own account. `send_document` SHALL take a required `chat_id` (integer), a required `paths` (array of 1 or more strings), and optional `caption` (string), `reply_to_message_id` (integer) and `timeout_seconds` (integer). `send_photo` SHALL take the same parameters plus an optional `compress` (boolean, default `true`). Each tool's description SHALL state that sent files cannot be recalled. A call whose `paths` is missing or empty, or whose `timeout_seconds` lies outside 1 to 1800, SHALL be refused before any file is read, with an error naming the parameter.

#### Scenario: Both tools are listed

- **WHEN** a client lists the server's tools
- **THEN** the list SHALL contain `send_document` and `send_photo` with the parameters above, and each description SHALL say that sent files cannot be recalled

##### Example: Tool list includes both file-sending tools

- **GIVEN** the server's tool definitions
- **WHEN** the tools named `send_document` and `send_photo` are read
- **THEN** both declare `chat_id` and `paths` as required, `send_photo` declares `compress`, and both descriptions contain "cannot be recalled"

#### Scenario: Out-of-range timeout is refused

- **WHEN** `send_document` is called with `timeout_seconds` 0
- **THEN** the call SHALL fail naming `timeout_seconds`, and no file SHALL be read or sent

##### Example: Timeout outside 1 to 1800 is refused

| `timeout_seconds` | Result |
| ----------------- | ------ |
| 0 | refused, error names `timeout_seconds` |
| 1801 | refused, error names `timeout_seconds` |
| 300 | accepted |

---
### Requirement: Paths are checked before anything is sent

Before any upload, every entry of `paths` SHALL be checked. An entry SHALL be accepted only when it is an absolute path that, with every symlink resolved, names an existing regular file that is none of the protected locations below. The protected locations are three closed lists; nothing is added to them by similarity.

- Protected directories: the server's data directory (`~/Library/Application Support/che-telegram-all-mcp`, which holds the TDLib database), `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.docker`, `~/Library/Keychains`, `~/.config`, `~/Library/Cookies`, `~/Library/Safari`, `~/Library/Application Support/Google/Chrome`, `~/Library/Application Support/Firefox`, and the directory named by `GH_CONFIG_DIR` when that variable is set and not empty. An entry is in a protected directory when its resolved path is that directory or lies inside it, compared component by component and without regard to letter case, with each directory's own symlinks resolved when it exists, or when the entry or one of its ancestor directories has the same device and inode as an existing protected directory (which covers the same directory reached through an APFS firmlink such as `/System/Volumes/Data`).
- Protected files: `~/.netrc`, `~/.git-credentials`, `~/.npmrc`, `~/.pypirc`. An entry is a protected file when its resolved path equals one of them, compared as above, or when it has the same device and inode as an existing one.
- Protected file names: a file whose name is `.env` or begins with `.env.`, without regard to letter case, wherever it is, when either the name in the given path or the name after resolving symlinks matches.

When any entry is not accepted, the call SHALL fail with an error naming that entry and the reason (`not absolute`, `not found`, `not a regular file`, `in a protected directory`, or `protected file` for a protected file or file name), and no file of the call SHALL be sent.

#### Scenario: A file inside a protected directory refuses the whole call

- **WHEN** `send_document` is called with two paths and the second resolves inside `~/.ssh`
- **THEN** the call SHALL fail naming the second path with reason `in a protected directory`, and neither file SHALL be sent

##### Example: A path under the ssh directory is refused

- **GIVEN** a home directory containing `.ssh/id_ed25519` and `notes.txt`
- **WHEN** paths `[<home>/notes.txt, <home>/.ssh/id_ed25519]` are checked
- **THEN** the check fails for `<home>/.ssh/id_ed25519` with reason `in a protected directory`

##### Example: A symlink into the server data directory is refused

- **GIVEN** `<home>/Desktop/db` is a symlink to `<home>/Library/Application Support/che-telegram-all-mcp/tdlib/td.binlog`
- **WHEN** path `<home>/Desktop/db` is checked
- **THEN** the check fails with reason `in a protected directory`

##### Example: Letter case does not get past the list

- **GIVEN** a file at `<home>/.SSH/key` on a case-insensitive volume
- **WHEN** path `<home>/.SSH/key` is checked
- **THEN** the check fails with reason `in a protected directory`

##### Example: Non-file entries are refused

| Entry | Reason |
| ----- | ------ |
| `relative/file.txt` | `not absolute` |
| `<tmp>/missing.txt` | `not found` |
| `<tmp>` (a directory) | `not a regular file` |

##### Example: Browser data directories are refused

| Entry | Reason |
| ----- | ------ |
| `<home>/Library/Cookies/Cookies.binarycookies` | `in a protected directory` |
| `<home>/Library/Safari/History.db` | `in a protected directory` |
| `<home>/Library/Application Support/Google/Chrome/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Firefox/Profiles/a.default/cookies.sqlite` | `in a protected directory` |

##### Example: Any tool's settings under the config directory are refused

| Entry | Reason |
| ----- | ------ |
| `<home>/.config/gh/hosts.yml` | `in a protected directory` |
| `<home>/.config/other-tool/settings.json` | `in a protected directory` |

#### Scenario: A credential file or env file refuses the whole call

- **WHEN** `send_document` is called with a report and `~/.netrc`
- **THEN** the call SHALL fail naming `~/.netrc` with reason `protected file`, and neither file SHALL be sent

##### Example: A credential file in the home directory is refused

| Entry | Reason |
| ----- | ------ |
| `<home>/.netrc` | `protected file` |
| `<home>/.git-credentials` | `protected file` |
| `<home>/.npmrc` | `protected file` |
| `<home>/.pypirc` | `protected file` |
| `<home>/Desktop/netrc-copy` (a symlink to `<home>/.netrc`) | `protected file` |
| `<home>/projects/.npmrc` | accepted |

##### Example: An env file anywhere is refused

| Entry | Reason |
| ----- | ------ |
| `<tmp>/project/.env` | `protected file` |
| `<tmp>/project/.env.local` | `protected file` |
| `<tmp>/project/.ENV` | `protected file` |
| `<tmp>/link.txt` (a symlink to `<tmp>/project/.env`) | `protected file` |
| `<tmp>/.env` (a symlink to `<tmp>/project/notes.txt`) | `protected file` |
| `<tmp>/project/.environment` | accepted |
| `<tmp>/project/env.txt` | accepted |

---
### Requirement: send_photo accepts only images

`send_photo` SHALL treat an entry as an image only when ImageIO identifies its type as conforming to `public.image` (so a PDF, which ImageIO can also render, is not an image), reads at least one image from it, and reports a pixel width and height above zero. When any entry is not an image, the call SHALL fail naming that entry with reason `not an image`, and no file of the call SHALL be sent.

#### Scenario: A PDF given to send_photo refuses the call

- **WHEN** `send_photo` is called with a PNG file and a PDF file
- **THEN** the call SHALL fail naming the PDF with reason `not an image`, and the PNG SHALL NOT be sent

##### Example: Non-image entry stops send_photo

- **GIVEN** `a.png` (a 4×3 PNG) and `b.pdf`
- **WHEN** the send plan for `send_photo` is built from `[a.png, b.pdf]`
- **THEN** building fails for `b.pdf` with reason `not an image`

---
### Requirement: Photos outside the compressed-photo limits are sent as files

`send_photo` with `compress` `true` SHALL send an image as a compressed photo only when its size is at most 10 MB (10 485 760 bytes), its width plus height is at most 10000 pixels, and its longer side is at most 20 times its shorter side. Any other image SHALL be sent as a file of the original bytes, and its result SHALL carry `sent_as: "document"` with `fallback_reason` set to `size`, `dimensions` or `aspect_ratio` (the first that applies, in that order). With `compress` `false`, every image SHALL be sent as a file with `sent_as: "document"` and no `fallback_reason`.

#### Scenario: An oversized image is sent as a file

- **WHEN** `send_photo` is called with a 12 MB image and `compress` left at its default
- **THEN** that image SHALL be sent as a file and its result SHALL carry `fallback_reason: "size"`

##### Example: Photo send form follows the limits

| Image | `compress` | Sent as | `fallback_reason` |
| ----- | ---------- | ------- | ----------------- |
| 2 MB, 4000×3000 | true | photo | — |
| 11 MB, 4000×3000 | true | document | `size` |
| 2 MB, 6000×5000 | true | document | `dimensions` |
| 1 MB, 4200×200 | true | document | `aspect_ratio` |
| 2 MB, 4000×3000 | false | document | — |

---
### Requirement: Files are sent in groups of at most ten

The files of one call SHALL be sent in input order. Consecutive entries sent in the same form (photo or document) SHALL form a run; each run SHALL be split into groups of at most 10 entries, in order. A group of 2 to 10 entries SHALL be sent as one album; a group of 1 entry SHALL be sent as a single message. `caption` SHALL be attached to the first file of the first group only, and `reply_to_message_id` SHALL apply to the first group only.

#### Scenario: Twelve documents are sent as two albums

- **WHEN** `send_document` is called with 12 paths and a caption
- **THEN** the files SHALL be sent as an album of the first 10 and an album of the last 2, and only the first file SHALL carry the caption

##### Example: Twelve documents make groups of ten and two

- **GIVEN** 12 document entries `d1` … `d12` and caption "報告"
- **WHEN** the send plan is built
- **THEN** the groups are `[d1…d10]` and `[d11, d12]`, and only `d1` carries "報告"

##### Example: A fallback photo splits the photo run

- **GIVEN** photo entries `p1`, `p2`, `big` (over 10 MB), `p4`
- **WHEN** the send plan for `send_photo` is built
- **THEN** the groups are `[p1, p2]` as photos, `[big]` as a document, and `[p4]` as a photo

---
### Requirement: The tools wait for each file's send result

After the sends of a call are issued, the tool SHALL wait for each file's result, matched by the temporary message id that TDLib returned when the message was created: `updateMessageSendSucceeded` (by its `old_message_id`) SHALL mark the file `sent` with the new message id; `updateMessageSendFailed` SHALL mark it `failed` with TDLib's error code and message; `updateDeleteMessages` naming the temporary id with `from_cache` false SHALL mark it `deleted` (a message removed only from the cache is not deleted). Results are matched by chat id and temporary id. A result that arrives before the tool starts waiting for that id SHALL still be matched. When `timeout_seconds` (default 300) passes, every file still without a result SHALL be marked `unconfirmed`, with the message "still uploading or already sent; check the chat before sending again", and no upload SHALL be cancelled.

#### Scenario: A result arriving early is not lost

- **WHEN** TDLib reports `updateMessageSendSucceeded` for a temporary id before the tool registers that id
- **THEN** the file SHALL be reported `sent` with the new message id

##### Example: Result before registration is matched

- **GIVEN** a waiter that has received a success for temporary id 101 with new id 5001
- **WHEN** the waiter is asked for the results of ids `[101]`
- **THEN** it returns `101 → sent(5001)` without waiting

##### Example: Missing result becomes unconfirmed at the timeout

- **GIVEN** a waiter with no result for temporary id 102
- **WHEN** it waits for `[102]` with a timeout of 1 second
- **THEN** it returns `102 → unconfirmed` after about 1 second

##### Example: Failure and deletion are matched to their files

| Update received | Temporary id | Result |
| --------------- | ------------ | ------ |
| `updateMessageSendFailed` code 400 "PEER_ID_INVALID" | 103 | `failed`, code 400, message "PEER_ID_INVALID" |
| `updateDeleteMessages` with `message_ids` [104], `is_permanent` true | 104 | `deleted` |

#### Scenario: Send-result updates are read without the rest of the message

- **WHEN** TDLib delivers `updateMessageSendSucceeded`, `updateMessageSendFailed` or `updateDeleteMessages` as JSON
- **THEN** the client SHALL read the chat id, the temporary id, the new message id and the error from it, also when other fields of the message would not decode, so that a result is never lost to a decoding failure of an unrelated field

##### Example: Send-result update JSON is read by the send-result reader

| Payload (abridged) | Read as |
| ------------------ | ------- |
| `{"@type":"updateMessageSendSucceeded","old_message_id":101,"message":{"@type":"message","id":5001,"chat_id":42,"content":{"@type":"messageUnknownFutureType"}}}` | chat 42, id 101 → `sent(5001)` |
| `{"@type":"updateMessageSendFailed","old_message_id":103,"message":{"id":103,"chat_id":42},"error":{"@type":"error","code":400,"message":"PEER_ID_INVALID"}}` | chat 42, id 103 → `failed(400, "PEER_ID_INVALID")` |
| `{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[104],"is_permanent":true,"from_cache":false}` | chat 42, id 104 → `deleted` |
| `{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[105],"is_permanent":false,"from_cache":true}` | nothing |
| `{"@type":"updateNewMessage","message":{"id":7}}` | nothing |

---
### Requirement: Results are reported per file

A call that passed the checks SHALL return a JSON object with `chat_id` and `files`, one entry per input path in input order, each with `path`, `status` (`sent`, `failed`, `deleted` or `unconfirmed`), `sent_as` (`photo` or `document`), and, when present, `message_id`, `fallback_reason`, `error` (`code`, `message`) and `note`. The result SHALL NOT be an MCP error when the sends were issued, also when some files failed; the object SHALL include `summary` with the count of each status. When TDLib refuses to create a group, every file of that group and of the groups not yet sent SHALL be reported `failed` with TDLib's error, and the files already reported SHALL keep their results.

#### Scenario: One failure in a group of three

- **WHEN** a group of three documents is sent and the second reports `updateMessageSendFailed`
- **THEN** `files` SHALL list the three in order as `sent`, `failed`, `sent`, and `summary` SHALL count 2 `sent` and 1 `failed`

##### Example: Mixed outcome report keeps input order

- **GIVEN** results `sent(5001)`, `failed(400, "FILE_PARTS_INVALID")`, `sent(5003)` for `a.txt`, `b.txt`, `c.txt`
- **WHEN** the report is built
- **THEN** `files` lists `a.txt sent 5001`, `b.txt failed 400`, `c.txt sent 5003`, and `summary` is `{"sent": 2, "failed": 1, "deleted": 0, "unconfirmed": 0}`

---
### Requirement: File sending follows the client's existing chat and lifecycle rules

The file-sending client methods SHALL make the chat known to TDLib before their first request, as the `telegram-all-lib` requirement "A chat TDLib has not loaded is loaded by its id" defines for `sendMessage`. While another process holds TDLib, `send_document` and `send_photo` SHALL return a `tdlib_in_use` error, as `telegram-tdlib-lifecycle` defines for every tool not answered by the local reader. As tools that change data, they SHALL NOT carry the not-synced note.

#### Scenario: File sending while TDLib is held

- **WHEN** `send_document` is called while another process holds TDLib
- **THEN** the result SHALL be a `tdlib_in_use` error and no file SHALL be read for sending

##### Example: Held TDLib refuses send_document and send_photo

- **GIVEN** a server whose TDLib is held by process 4242
- **WHEN** `send_document` and `send_photo` are called
- **THEN** each returns an error whose JSON `type` is `tdlib_in_use`

#### Scenario: Unknown chat is made known first

- **WHEN** a file-sending method is called with the id of a chat TDLib has not loaded
- **THEN** the method SHALL make the chat known before uploading

##### Example: sendFiles loads the chat before its first request

- **GIVEN** the source of `TDLibClient.sendFiles`, which takes `chatId`
- **WHEN** the static chat-loading check scans every method that takes a chat id and sends a TDLib request
- **THEN** `try await knownChat(chatId)` stands on a line of its own before the method's first request

---
### Requirement: The send skill and README keep file sending behind confirmation

The plugin README and the `send` skill SHALL list `send_document` and `send_photo` with `send_message` wherever they name the tools that are left out of pre-approval and recommended for ask rules, using the full tool names `mcp__plugin_che-telegram-mcp_telegram-all__send_document` and `mcp__plugin_che-telegram-mcp_telegram-all__send_photo`.

#### Scenario: Ask rules cover the file-sending tools

- **WHEN** a user follows the README's ask-rule recommendation
- **THEN** the recommended rules SHALL cover both file-sending tools

##### Example: README ask-rule list names both file-sending tools

- **GIVEN** `plugins/che-telegram-mcp/README.md`
- **WHEN** it is searched for the full tool names
- **THEN** both `mcp__plugin_che-telegram-mcp_telegram-all__send_document` and `mcp__plugin_che-telegram-mcp_telegram-all__send_photo` appear
