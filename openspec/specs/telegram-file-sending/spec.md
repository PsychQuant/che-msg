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

- Protected directories: the server's data directory (`~/Library/Application Support/che-telegram-all-mcp`, which holds the TDLib database), `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.docker`, `~/Library/Keychains`, `~/.config`, `~/.config/gh` (on its own as well, since it can be a link to a place outside `~/.config`), `~/Library/Cookies`, `~/Library/Safari`, `~/Library/Application Support/Google/Chrome`, `~/Library/Application Support/Firefox`, `~/Library/Containers/com.apple.Safari`, `~/Library/Application Support/BraveSoftware`, `~/Library/Application Support/Microsoft Edge`, `~/Library/Application Support/Arc`, `~/Library/Application Support/Chromium`, `~/Library/Application Support/Vivaldi`, `~/Library/Application Support/com.operasoftware.Opera`, and the directory named by `GH_CONFIG_DIR` when that variable is set and not empty. An entry is in a protected directory when its resolved path is that directory or lies inside it, compared component by component and without regard to letter case, with each directory's own symlinks resolved when it exists, or when the entry or one of its ancestor directories has the same device and inode as an existing protected directory (which covers the same directory reached through an APFS firmlink such as `/System/Volumes/Data`).
- Protected files: `~/.netrc`, `~/.git-credentials`, `~/.npmrc`, `~/.pypirc`. An entry is a protected file when its resolved path equals one of them, compared as above, or when it has the same device and inode as an existing one.
- Protected file names: a file whose name is `.env` or begins with `.env.`, compared by Unicode scalar and without regard to letter case, wherever it is, when either the name in the given path or the name after resolving symlinks matches.

When any entry is not accepted, the call SHALL fail with an error naming that entry and the reason (`not absolute`, `not found`, `not a regular file`, `in a protected directory`, or `protected file` for a protected file or file name), and no file of the call SHALL be sent.

When the call is handed to the sync process, as the `telegram-tdlib-lifecycle` capability defines, the server SHALL check the entries before it hands the call over, and the sync process SHALL check the same entries, as they were given, again before it sends anything. The sync process does not have the environment of the session, so with every such call the server SHALL send the directory `GH_CONFIG_DIR` names, made absolute and with its symlinks resolved, or an empty list, in a field of its own. The sync process SHALL add these directories to its own protected directories for that call only; they can forbid a file and never allow one. A call without the field SHALL be refused. A program that uses the socket itself can leave the directory out; this rule does not cover it.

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

##### Example: Safari's container and the other listed browsers are refused

| Entry | Reason |
| ----- | ------ |
| `<home>/Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies` | `in a protected directory` |
| `<home>/Library/Application Support/BraveSoftware/Brave-Browser/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Microsoft Edge/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Arc/User Data/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Chromium/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Vivaldi/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/com.operasoftware.Opera/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Containers/com.example.notes/Data/notes.txt` | accepted |
| `<home>/Library/Application Support/Arcade/notes.txt` | accepted |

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
| `<tmp>/project/.env.` followed by the combining mark U+0301 and `x` | `protected file` |
| `<tmp>/link.txt` (a symlink to `<tmp>/project/.env`) | `protected file` |
| `<tmp>/.env` (a symlink to `<tmp>/project/notes.txt`) | `protected file` |
| `<tmp>/project/.environment` | accepted |
| `<tmp>/project/env.txt` | accepted |

#### Scenario: Files of a call that is handed over

- **WHEN** `send_document` is called while the sync process holds TDLib
- **THEN** the files are checked by the server and again by the sync process

##### Example: refused by the server and by the sync process

| The entry `report.txt` | Result |
| --- | --- |
| does not exist | the error `not found` from the server; the sync process is not asked |
| is a link to an accepted file for the server, and then a link into the directory that `GH_CONFIG_DIR` names for the server and not for the sync process | the error `in a protected directory` from the sync process, and nothing is sent |

---
### Requirement: send_photo accepts only images

`send_photo` SHALL treat an entry as an image only when ImageIO identifies its type as conforming to `public.image` (so a PDF, which ImageIO can also render, is not an image), reads at least one image from it, reports a pixel width and height above zero, and decodes at least a part of the first image. The first image SHALL be read before any file of the call is sent, from the picture itself and not from a thumbnail stored in the file. A picture that is wholly transparent or black is an image. A file of which a part of the picture can be decoded, such as a JPEG file cut off in the middle, is not refused: the check does not promise that the picture is complete. When any entry is not an image, the call SHALL fail naming that entry with reason `not an image`, and no file of the call SHALL be sent. When a small version of the first image has no visible pixel, only the full picture tells an empty image from a damaged one; above 50,000,000 pixels the full picture SHALL NOT be decoded, and the entry SHALL be refused as not an image.

#### Scenario: A PDF given to send_photo refuses the call

- **WHEN** `send_photo` is called with a PNG file and a PDF file
- **THEN** the call SHALL fail naming the PDF with reason `not an image`, and the PNG SHALL NOT be sent

##### Example: Non-image entry stops send_photo

- **GIVEN** `a.png` (a 4×3 PNG) and `b.pdf`
- **WHEN** the send plan for `send_photo` is built from `[a.png, b.pdf]`
- **THEN** building fails for `b.pdf` with reason `not an image`

#### Scenario: A damaged image refuses the call

- **WHEN** `send_photo` is called with an image and a file that was cut off after its header, so that its size can be read but nothing of its picture
- **THEN** the call SHALL fail naming the damaged file with reason `not an image`, and no file SHALL be sent

##### Example: images cut off and images without a visible pixel

Each file follows a good PNG in the same call; the result is the same with `compress` true and false.

| File | Plan for `send_photo` |
| ---- | --------------------- |
| a 400×300 PNG, cut off after 430 bytes | fails with `not an image` |
| a 400×300 JPEG, cut off after 700 bytes | fails with `not an image` |
| a 400×300 HEIC, cut off after 700 bytes | fails with `not an image` |
| the whole JPEG, the whole HEIC | built |
| a wholly transparent PNG | built |
| a wholly black grayscale PNG | built |
| a 9000×6000 PNG | built |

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

The files of one call SHALL be sent in input order; only a file that "A file held back by the rate limit is sent again" sends again can arrive after files that follow it in the call. Consecutive entries sent in the same form (photo or document) SHALL form a run; each run SHALL be split into groups of at most 10 entries, in order. A group of 2 to 10 entries SHALL be sent as one album; a group of 1 entry SHALL be sent as a single message. `caption` SHALL be attached to the first file of the first group only, and `reply_to_message_id` SHALL apply to the first group only.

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

After the sends of a call are issued, the tool SHALL wait for each file's result, matched by the temporary message id that TDLib returned when the message was created: `updateMessageSendSucceeded` (by its `old_message_id`) SHALL mark the file `sent` with the new message id; `updateMessageSendFailed` SHALL mark it `failed` with TDLib's error code and message, except that the message SHALL be empty when the code is 406 (TDLib requires such a message not to be shown), and a message TDLib returns already in the failed state SHALL follow the same rule; a failure after which the file is sent again ("A file held back by the rate limit is sent again") SHALL NOT mark it, and the result of the message sent in its place SHALL count instead; `updateDeleteMessages` naming the temporary id with `from_cache` false SHALL mark it `deleted` (a message removed only from the cache is not deleted). Results are matched by chat id and temporary id. A result that arrives before the tool starts waiting for that id SHALL still be matched. When `timeout_seconds` (default 300) passes, every file still without a result SHALL be marked `unconfirmed`, with the message "still uploading or already sent; check the chat before sending again", and no upload SHALL be cancelled.

The first final result TDLib reports for a message SHALL be the one that is reported: a later update for the same message, such as its deletion after a failure, SHALL NOT replace it, whether or not the tool was already waiting. Results SHALL be recorded in the order in which TDLib delivers the updates. When the timeout passes, every file of the call SHALL be decided in one step, so that a result recorded afterwards changes no part of the answer. Every wait for a message SHALL get that message's result, also when the message is named twice in one wait or by two waits at the same time. A recorded result SHALL be kept for one hour, and longer while a send that was in progress when the result arrived has not ended. A failure SHALL be recorded when its chat id, its `old_message_id` and its error can be read, also when the new message id is missing or not a number.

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
| the same failure with `message` `{"chat_id":42}` | chat 42, id 103 → `failed(400, "PEER_ID_INVALID")` |
| the same failure with `message` `{"id":"x","chat_id":42}` | chat 42, id 103 → `failed(400, "PEER_ID_INVALID")` |
| `{"@type":"updateMessageSendSucceeded","old_message_id":101,"message":{"chat_id":42}}` | nothing |
| `{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[104],"is_permanent":true,"from_cache":false}` | chat 42, id 104 → `deleted` |
| `{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[105],"is_permanent":false,"from_cache":true}` | nothing |
| `{"@type":"updateNewMessage","message":{"id":7}}` | nothing |

#### Scenario: The first final result stays

- **WHEN** TDLib reports that a message failed and then that it was deleted
- **THEN** the file SHALL be reported `failed` with TDLib's code and message

##### Example: A deletion after a failure does not replace it

- **GIVEN** the update JSON of a failure (code 400, "PEER_ID_INVALID") and then of a deletion, both for chat 42 and temporary id 107, given to the client's update step one after the other
- **WHEN** the results of `[107]` are asked for after both updates, and, in a second run, before both
- **THEN** both runs give `107 → failed(400, "PEER_ID_INVALID")`

##### Example: The update step has recorded the result when it returns

- **GIVEN** the update JSON of a success for chat 42 and temporary id 108
- **WHEN** the client's update step returns
- **THEN** the waiter already holds the result of 108

#### Scenario: The deadline decides all files together

- **WHEN** the timeout passes while two files have no result, and a result for one of them is recorded right afterwards
- **THEN** both files SHALL be reported `unconfirmed`

##### Example: A result recorded after the deadline is not used

- **GIVEN** a wait for temporary ids `[109, 110]` whose deadline the test controls
- **WHEN** the deadline passes and `sent(5110)` is recorded for 110 at once
- **THEN** the wait returns `109 → unconfirmed` and `110 → unconfirmed`, and a later wait for `[110]` returns `sent(5110)`

#### Scenario: Every wait gets the result

- **WHEN** a message is waited for more than once
- **THEN** each wait SHALL return its result

##### Example: One key waited for twice

| Waits for temporary id 111 | Result recorded | Each wait returns |
| -------------------------- | --------------- | ----------------- |
| one wait for `[111, 111]` | before | `sent(5111)` |
| one wait for `[111]`, and another after it returned | before | `sent(5111)` |
| two waits for `[111]` at the same time | after both began | `sent(5111)` |

#### Scenario: A long send keeps its early results

- **WHEN** creating the later groups of a call takes longer than an hour after the first file was sent
- **THEN** the first file SHALL be reported `sent`

##### Example: Results older than an hour during a send

- **GIVEN** a send in progress, `sent(5112)` recorded for temporary id 112, and 3601 seconds later another result
- **WHEN** the results of `[112]` are asked for before the send ends, and, in a second run, after it has ended and one more result was recorded
- **THEN** the first run gives `sent(5112)` and the second `unconfirmed`

#### Scenario: A failure with code 406 is reported without its message

- **WHEN** a file's send fails with error code 406
- **THEN** the file SHALL be reported `failed` with code 406 and an empty message

##### Example: Code 406 drops the failure message

| Source of the failure | Code | Message in the report |
| --------------------- | ---- | --------------------- |
| `updateMessageSendFailed` | 406 | "" |
| message returned in `messageSendingStateFailed` | 406 | "" |
| `updateMessageSendFailed` | 400 | "PEER_ID_INVALID" |

---
### Requirement: Results are reported per file

A call that passed the checks SHALL return a JSON object with `chat_id` and `files`, one entry per input path in input order, each with `path`, `status` (`sent`, `failed`, `deleted` or `unconfirmed`), `sent_as` (`photo` or `document`), and, when present, `message_id`, `fallback_reason`, `waited_seconds` (how long the file waited for the rate limit before it was sent again), `error` (`code`, `message`) and `note`. The result SHALL NOT be an MCP error when the sends were issued, also when some files failed; the object SHALL include `summary` with the count of each status. When TDLib refuses to create a group and the request is not made again ("A request the rate limit refused is made again"), every file of that group SHALL be reported `failed` with TDLib's error, the files of the groups after it as "A file is failed only when it was not sent" says, and the files already sent SHALL keep their results.

#### Scenario: One failure in a group of three

- **WHEN** a group of three documents is sent and the second reports `updateMessageSendFailed`
- **THEN** `files` SHALL list the three in order as `sent`, `failed`, `sent`, and `summary` SHALL count 2 `sent` and 1 `failed`

##### Example: Mixed outcome report keeps input order

- **GIVEN** results `sent(5001)`, `failed(400, "FILE_PARTS_INVALID")`, `sent(5003)` for `a.txt`, `b.txt`, `c.txt`
- **WHEN** the report is built
- **THEN** `files` lists `a.txt sent 5001`, `b.txt failed 400`, `c.txt sent 5003`, and `summary` is `{"sent": 2, "failed": 1, "deleted": 0, "unconfirmed": 0}`

---
### Requirement: File sending follows the client's existing chat and lifecycle rules

The file-sending client methods SHALL make the chat known to TDLib before their first request, as the `telegram-all-lib` requirement "A chat TDLib has not loaded is loaded by its id" defines for `sendMessage`. While another process that is not the sync process holds TDLib, `send_document` and `send_photo` SHALL return a `tdlib_in_use` error, as `telegram-tdlib-lifecycle` defines for every tool not answered by the local reader; while the sync process holds it, they SHALL be handed to that process, as the same capability defines. As tools that change data, they SHALL NOT carry the not-synced note.

#### Scenario: File sending while TDLib is held

- **WHEN** `send_document` is called while another process, which is not the sync process, holds TDLib
- **THEN** the result SHALL be a `tdlib_in_use` error and no file SHALL be read for sending

##### Example: Held TDLib refuses send_document and send_photo

- **GIVEN** a server whose TDLib is held by process 4242, which is not the sync process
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

---
### Requirement: A file held back by the rate limit is sent again

When a file of `send_document` or `send_photo` fails and TDLib's failed state says that the message can be sent again after a wait (`can_retry` true and `retry_after` greater than 0), the tool SHALL wait until that time has passed, counted from when the failure was recorded, and then ask TDLib to send the message again with `resendMessages`, which replaces the failed message, provided that the wait ends before `timeout_seconds` passes. `timeout_seconds` SHALL cover the waits: it starts once, with the first request of the call. The results of the other files SHALL be taken while a file waits. The waiting files of one group SHALL be sent again in one request, once the longest of their waits has ended, so that an album stays an album. While a file of an album has no result yet, no file of that album SHALL be sent again, because TDLib can still fail that file for good. While several groups wait, a group SHALL NOT be sent again before an earlier group of the call that waits, also when the earlier one has just been sent again and has to wait once more. A file SHALL be sent again at most 5 times in one call, the repeated requests of "A request the rate limit refused is made again" included.

The file SHALL be reported `failed` with the code and message of its last failure, without a further request, in exactly these cases: (1) TDLib gives no wait or says the message cannot be sent again; (2) the wait does not end before `timeout_seconds` passes; (3) the file has been sent again 5 times; (4) TDLib refuses the request to send it again, other than for a rate limit with a wait ("A request the rate limit refused is made again"), or answers `null` for the message; (5) another file of its group failed and is not sent again, for example because TDLib failed the rest of the album with code 400 "Group send failed" when the upload of one file was limited, or the result of another file of its group cannot be known (see below). In case (5) no file of the group is sent again from then on. When the request to send again does not end with TDLib's refusal and its answer for the message cannot be read, the file SHALL be `unconfirmed`. Once `timeout_seconds` has passed, the tool SHALL NOT ask TDLib to send any file again, because the caller may send the files reported `failed` a second time. It SHALL NOT ask after the call was cancelled either; the files that are being sent are still waited for, and a cancelled call that only waits to send again SHALL end at once. A result recorded before `timeout_seconds` passed SHALL be reported, also when a request to send again was under way at that moment; a result recorded later SHALL change nothing. The state in TDLib's own answer to a request to send again counts whenever that answer comes.

The entry of a file that was sent again SHALL carry `waited_seconds`: the seconds between each failure and the request that followed it, added up and rounded to a whole number, at least 1. The entry of any other file SHALL NOT carry it. `send_message` and `forward_messages` do not send again.

#### Scenario: A rate-limited album is sent again after the wait

- **WHEN** Telegram limits the sending rate while an album is sent, and the wait TDLib gives ends before the timeout
- **THEN** the files are sent again in one request after the wait and are reported with the result of that request

##### Example: two of three files wait 32 seconds

- **GIVEN** an album `a`, `b`, `c` with temporary ids 201, 202, 203 and a timeout of 300 seconds; `a` succeeds as 5001; `b` and `c` fail with code 429 "Too Many Requests: retry after 32", `can_retry` true and `retry_after` 32, as the failed messages 302 and 303
- **WHEN** 32 seconds have passed and TDLib answers the request for `[302, 303]` with the pending messages 401 and 402, which succeed as 5002 and 5003
- **THEN** exactly one request to send again is made, for 302 and 303 in that order and not before the 32 seconds have passed, and the report is `a` sent 5001 without `waited_seconds`, `b` sent 5002 and `c` sent 5003, each with `waited_seconds` 33

#### Scenario: A file that is not sent again stays failed

- **WHEN** a file fails and one of the five cases applies
- **THEN** it is reported `failed` with TDLib's error

##### Example: what happens after a failure

One file, timeout 300 seconds, failure 429 "Too Many Requests: retry after N" with `retry_after` N unless the row says otherwise.

| Failure and what follows | Requests to send again | Report |
| ------------------------ | ---------------------- | ------ |
| code 400 "PEER_ID_INVALID", `retry_after` 0 | 0 | `failed` 400 |
| `retry_after` 32 with `can_retry` false | 0 | `failed` 429 |
| `retry_after` 400 | 0 | `failed` 429, at once |
| `retry_after` 32; TDLib refuses the request | 1 | `failed` 429, `waited_seconds` 33 |
| `retry_after` 32; TDLib answers `null` | 1 | `failed` 429, `waited_seconds` 33 |
| `retry_after` 32; TDLib's answer has no list | 1 | `unconfirmed`, `waited_seconds` 33 |
| `retry_after` 32; then `retry_after` 290 | 1 | `failed` 429 "Too Many Requests: retry after 290", `waited_seconds` 33 |
| `retry_after` 9 each time | 5 | `failed` 429, `waited_seconds` 50 |
| `retry_after` 32 as the message TDLib returned at once, then sent | 1 | `sent`, `waited_seconds` 33 |

#### Scenario: An album is sent again whole or not at all

- **WHEN** a file of an album is held back by the rate limit and another file of the album failed and cannot be sent again
- **THEN** no file of the album is sent again, and each is reported `failed` with its own error, at once

##### Example: one file of the album cannot be sent again

- **GIVEN** an album `a`, `b` with a timeout of 300 seconds, in which `b` fails with 429 "Too Many Requests: retry after 32" and can be sent again
- **WHEN** `a` fails with 400 "Group send failed", or with 429 "Too Many Requests: retry after 400"
- **THEN** no request to send again is made, `a` is reported `failed` with that error and `b` is reported `failed` 429, whichever of the two results came first

##### Example: the other file has no result yet

- **GIVEN** an album `a`, `b` and a later group `c`, with a timeout of 60 seconds; `b` and `c` fail with 429 and wait 10 seconds each, and `a` never gets a result
- **WHEN** the timeout passes
- **THEN** no request to send again was made, `a` is `unconfirmed`, and `b` and `c` are `failed` 429

##### Example: the answer for one file cannot be read

- **GIVEN** an album `a`, `b` in which both files wait 32 seconds and are sent again in one request
- **WHEN** TDLib's answer for `a` cannot be read, and `b` fails again with a wait of 20 seconds
- **THEN** no second request to send again is made, `a` is `unconfirmed` and `b` is `failed` 429 "Too Many Requests: retry after 20"

#### Scenario: The wait counts from the failure

- **WHEN** a file fails while the other groups of the call are still being created, and its wait is over by the time the results are read
- **THEN** it is sent again at once

##### Example: the wait is over before the results are read

- **GIVEN** a file that failed with `retry_after` 32, and results that are first read 40 seconds later, with 10 seconds of the timeout left
- **WHEN** the results are read
- **THEN** the file is sent again at once and reported `sent` with `waited_seconds` 40

#### Scenario: Waiting groups keep their order

- **WHEN** two groups of a call wait and the wait of the later one ends first
- **THEN** the later group is sent again after the earlier one

##### Example: the second group's wait ends first

- **GIVEN** two groups of one file each: the first waits 32 seconds as the failed message 301, the second 20 seconds as 302
- **WHEN** both waits have ended
- **THEN** the requests to send again are for 301 and then for 302, both not before the 32 seconds have passed, and the second file has `waited_seconds` 33

##### Example: the first group has to wait again

- **GIVEN** two groups of one file each that both wait 32 seconds, as the failed messages 301 and 302
- **WHEN** the first is sent again and fails at once with a wait of 20 seconds, as 303
- **THEN** the requests to send again are for 301, then for 303 after its wait, and then for 302

#### Scenario: A result that came in time is reported

- **WHEN** a file succeeds before the timeout while a request to send another file again is under way, and TDLib answers that request after the timeout
- **THEN** the file is reported `sent`

##### Example: a request crosses the timeout

- **GIVEN** two groups of one file each with a timeout of 60 seconds: the first is still being uploaded, the second waits 58 seconds
- **WHEN** both succeed, as 5001 and 5002, during the request to send the second again, which TDLib answers after 61 seconds
- **THEN** the first is `sent` 5001 and the second is `sent` 5002

##### Example: one result comes after the timeout

- **GIVEN** the same two groups and the same request
- **WHEN** the second succeeds during the request and the success of the first is recorded after 61 seconds
- **THEN** the first is `unconfirmed` and the second is `sent` 5002

#### Scenario: Nothing is sent again after the timeout

- **WHEN** the timeout passes while a file waits, for example because the computer slept
- **THEN** the file is reported `failed`, and no request to send it again is made

##### Example: the wait takes longer than planned

- **GIVEN** a file that waits 32 seconds with a timeout of 60 seconds
- **WHEN** the wait returns only after 100 seconds
- **THEN** no request to send again is made and the file is reported `failed` 429 without `waited_seconds`

#### Scenario: Other files are not held up

- **WHEN** one group waits and another group's file has no result
- **THEN** the waiting group is sent again when its wait ends, and the other file is `unconfirmed` at the timeout

##### Example: a slow upload beside a rate-limited file

- **GIVEN** two groups of one file each with a timeout of 60 seconds: the first never gets a result, the second waits 10 seconds and is then sent as 5002
- **WHEN** the call ends
- **THEN** the first file is `unconfirmed`, and the second is `sent` 5002 with `waited_seconds` 11

---
### Requirement: A file is failed only when it was not sent

A file of `send_document` or `send_photo` SHALL be reported `failed` only when it was not sent, in exactly these cases: TDLib refused the request or reported the message failed, TDLib answered `null` to a request to send it again, the request was not made because TDLib has closed the session, or the group of the file was not sent. When a request ends in any other way, for example with an answer that cannot be read, the files it was for SHALL be `unconfirmed`, and a file for which TDLib's answer to an accepted request has no message SHALL be `unconfirmed` too, because it may have been sent. The same SHALL hold for a request to send files again.

When the request for a group is refused and not made again, or its outcome is not known, the groups after it SHALL NOT be sent, and each of their files SHALL be `failed` with code 0 and the message "Not sent: sending stopped at an earlier file of this call.", not with the error of the group before it. A message missing from an accepted answer does not stop the groups after it.

Once a call has been cancelled, no further group SHALL be sent: the files of the next group SHALL be `failed` with code 0 and the message "Not sent: the call was cancelled.", and those of the groups after it with the message above. The files already sent are still waited for. A group whose request was refused and that waits when the call is cancelled SHALL keep TDLib's error.

#### Scenario: A request with an unclear answer

- **WHEN** a request that sends files, or sends them again, ends without TDLib's refusal and without a readable answer for a file
- **THEN** the file SHALL be reported `unconfirmed`, with the note to check the chat before sending again

##### Example: what becomes of an album and the file after it

An album `a`, `b` and then a single file `c`; `a` and `c` succeed as 5001 and 5003 when they are sent.

| How the first request ends | `a` | `b` | `c` | Requests |
| -------------------------- | --- | --- | --- | -------- |
| TDLib's error 400 "MEDIA_EMPTY" | `failed` 400 | `failed` 400 | `failed` 0 "Not sent: sending stopped …" | 1 |
| the session is closed and no request was made | `failed` 0 with that reason | `failed` 0 with that reason | `failed` 0 "Not sent: sending stopped …" | 1 |
| an answer that cannot be read | `unconfirmed` | `unconfirmed` | `failed` 0 "Not sent: sending stopped …" | 1 |
| a message for `a` only | `sent` 5001 | `unconfirmed` | `sent` 5003 | 2 |
| no message | `unconfirmed` | `unconfirmed` | `sent` 5003 | 2 |

##### Example: the request to send again has an unclear answer

- **GIVEN** a file that failed with 429 "Too Many Requests: retry after 32" and is sent again after the wait
- **WHEN** the request ends with an error that is not TDLib's, and, in a second run, is not made because the session is closed
- **THEN** the first run reports `unconfirmed` and the second `failed` 429, both with `waited_seconds` 33 and after one request

#### Scenario: A cancelled call sends no further group

- **WHEN** a call is cancelled while one of its groups is being accepted
- **THEN** that group keeps its result, and the groups after it are not sent and are reported as not sent

##### Example: cancelled at three moments

Three single files `a`, `b`, `c`; `a` succeeds as 5001 when it is sent.

| Cancelled | `a` | `b` | `c` | Requests |
| --------- | --- | --- | --- | -------- |
| before the first request | `failed` 0 "Not sent: the call was cancelled." | `failed` 0 "Not sent: sending stopped …" | the same as `b` | 0 |
| while `a` is accepted | `sent` 5001 | `failed` 0 "Not sent: the call was cancelled." | `failed` 0 "Not sent: sending stopped …" | 1 |
| while `a` is refused with "Too Many Requests: retry after 32" | `failed` 429 | `failed` 0 "Not sent: sending stopped …" | the same as `b` | 1 |

---
### Requirement: A request the rate limit refused is made again

When TDLib refuses a request that sends a group, or that sends files again, with code 429 and a message that gives the wait ("Too Many Requests: retry after N"), the tool SHALL make the same request again after that wait, by the rules of "A file held back by the rate limit is sent again": only when the wait ends before `timeout_seconds` passes, at most 5 times for a file in one call together with the times its message was sent again, and neither after the timeout nor after a cancellation. No group after it SHALL be sent before the request is accepted, so that the files keep their order. When the request is not made again, its files SHALL be `failed` with the code and message of the last refusal. The files SHALL carry `waited_seconds` as if their messages had failed and been sent again.

#### Scenario: A refused request is made again after the wait

- **WHEN** TDLib refuses the request for a group with a wait that ends before the timeout
- **THEN** the request SHALL be made again after the wait, and the next group SHALL be sent only after it

##### Example: what follows a refusal

Two single files `a` and `b`, timeout 300 seconds; both succeed when they are sent.

| Refusals of the request for `a` | Requests for `a` at (s) | `a` | `b` |
| ------------------------------- | ----------------------- | --- | --- |
| 429, retry after 32 | 0, 33 | `sent`, `waited_seconds` 33 | `sent`, requested at 33 |
| 429, retry after 400 | 0 | `failed` 429 | `failed` 0 "Not sent: sending stopped …" |
| 429, retry after 32, then retry after 290 | 0, 33 | `failed` 429 "Too Many Requests: retry after 290", `waited_seconds` 33 | `failed` 0 "Not sent: sending stopped …" |
| 429, retry after 9 each time | 0, 10, 20, 30, 40, 50 | `failed` 429, `waited_seconds` 50 | `failed` 0 "Not sent: sending stopped …" |
| 429 "Too Many Requests" without a time | 0 | `failed` 429 | `failed` 0 "Not sent: sending stopped …" |
| 400 "Wait: retry after 5" | 0 | `failed` 400 | `failed` 0 "Not sent: sending stopped …" |

##### Example: one timeout and one limit for the whole call

| Case | Result |
| ---- | ------ |
| timeout 60; refused with a wait of 32, then accepted, and the upload never gets a result | `unconfirmed` with `waited_seconds` 33, 60 seconds after the first request |
| timeout 300; refused three times with a wait of 9, then the message fails each time with a wait of 9 | sent again at 40 and 50 seconds, then `failed` 429 with `waited_seconds` 50 |
| timeout 60; refused with a wait of 32 that returns only after 100 seconds; another file follows | no second request; `failed` 429 without `waited_seconds`; the other file is not sent |

##### Example: the request to send again is refused

- **GIVEN** a file whose message failed with a wait of 32 seconds, as the failed message 301
- **WHEN** the request to send 301 again is refused with 429 "Too Many Requests: retry after 10", and the next one is accepted and succeeds as 5001
- **THEN** 301 is requested at 33 and at 44 seconds, and the file is `sent` 5001 with `waited_seconds` 44
