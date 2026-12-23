## MODIFIED Requirements

### Requirement: `get_chat_history` MCP tool supports filtering and auto-pagination

The `get_chat_history` MCP tool SHALL expose eight parameters: `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format`, `utc_offset`. Only `chat_id` is required; all others are optional. `format` and `utc_offset` select the output format defined by "`get_chat_history` line format"; they SHALL NOT change which messages are returned.

When `from_message_id` is 0 (latest) and `max_messages` is not specified, the tool SHALL default `max_messages` to `limit` to trigger bulk pagination, working around TDLib's partial first-page behavior. When `from_message_id` is non-zero, the tool SHALL perform a single TDLib call (backward-compatible manual pagination).

> **History**: Prior to #3/#4, this tool was a thin wrapper with exactly three parameters. The constraint was relaxed to fix the first-page bug (#3) and expose TDLibClient's existing date filtering and pagination capabilities (#4). #100 added `format` and `utc_offset` for a shorter result.

#### Scenario: Schema with eight properties

- **WHEN** an MCP client requests the tool list
- **THEN** the `get_chat_history` tool entry lists `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format`, `utc_offset` as properties
- **AND** only `chat_id` is required

##### Example: the eight properties

- **GIVEN** the tool list the server defines
- **WHEN** the `get_chat_history` entry is read
- **THEN** its properties are exactly `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format` and `utc_offset`, and its required list is exactly `chat_id`

#### Scenario: Auto-pagination for latest messages

- **WHEN** an MCP client invokes `get_chat_history(chat_id: 123, limit: 50)` (from_message_id defaults to 0)
- **THEN** the server uses bulk pagination (maxMessages=50) to ensure up to 50 messages are returned
- **AND** returns the message JSON array

#### Scenario: Manual pagination unchanged

- **WHEN** an MCP client invokes `get_chat_history(chat_id: 123, limit: 50, from_message_id: 999)`
- **THEN** the server performs one TDLib call
- **AND** returns the raw message JSON array without auto-pagination

## ADDED Requirements

### Requirement: `get_chat_history` line format

`get_chat_history` SHALL accept an optional `format` argument whose value is `json` or `lines`; an absent or null `format` SHALL mean `json`. With `json`, the result SHALL be identical to the result of the same call without `format`. Any other value, or a value that is not a string, SHALL produce an error result naming `format` before TDLib or the local cache is read.

With `lines`, the first content item SHALL be plain text with one line per message, in the order the JSON array of the same call would list the messages, lines separated by a single LF and no trailing LF. Each line SHALL be `<id> <time> <direction> <body>`, where:

- `<id>` is the message id;
- `<time>` is the message date as `YYYY-MM-DDTHH:MM:SS±HH:MM` at `utc_offset`, or `-` when the message has no date;
- `<direction>` is `out` when `is_outgoing` is true, `in` when it is false, and `?` when the message has no `is_outgoing`;
- `<body>` is the message's body as "Markdown output format" and "Labels of messages of type other" define it, with `[<type>]`, the message's `type` value, as the label of every non-text type: the `text` of a text message, a label followed by one space and the caption of a photo that has one, a poll's question and one `- <option>` line per option, a sticker's emoji, a location's coordinates, and for type `other` the label its `content_type` gives.

Inside a body or a display name, each backslash SHALL be written as `\\` and each line break as the two characters `\n`, so that one message is one line whatever its text holds. Line breaks SHALL be found by Unicode code point and are exactly these: CR LF as one, LF, CR, VT (U+000B), FF (U+000C), NEL (U+0085), LINE SEPARATOR (U+2028) and PARAGRAPH SEPARATOR (U+2029). The lines SHALL NOT contain `chat_id`.

In a private chat, a secret chat or a channel, lines SHALL NOT name the sender. In a basic group, a supergroup, or a chat whose type the server cannot determine, every line whose direction is not `out` and whose message has a `sender` SHALL write the sender's display name followed by `: ` before the body, and the first line SHALL be `senders: ` followed by a compact JSON object with sorted keys that maps each display name, exactly as the lines write it, to the sender's id (`user_id` for a user, `chat_id` for a chat). The `senders` line SHALL be present only when at least one line names a sender.

A user's display name SHALL be the user's first and last name joined by one space, omitting an empty part; when the lookup fails or both parts are empty it SHALL be `User <user_id>`. A chat sender's display name SHALL be the chat's title, or `Chat <chat_id>` when the title cannot be determined. When two different senders in one result have the same display name as written, each SHALL be written as `<name> (<id>)` in the lines and in the `senders` object; when that again equals another sender's name, those equal names SHALL each get their own ` (<id>)` once more, until all differ. The server SHALL look up each distinct sender named in the lines at most once per call, SHALL NOT look up the sender of an outgoing message, and SHALL NOT look up senders in a private chat, a secret chat or a channel. A failed sender lookup SHALL NOT fail the call.

`utc_offset` SHALL be `+HH:MM` or `-HH:MM` with an absolute value of at most 18:00, the form `archive_chat_to_markdown` accepts; when it is absent or null, the server's current offset SHALL be used. `utc_offset` SHALL be accepted only together with `format: "lines"`; with `format` absent or `json`, or with a malformed value, the call SHALL return an error result naming `utc_offset`. `utc_offset` SHALL NOT change how `since_date` and `until_date` are interpreted.

When the call returns no messages, the first content item SHALL be the empty string. Content items after the first (the local-cache source note or the sync note, and the message-text notice, which stays last) SHALL be the same as with `json`.

#### Scenario: Default format is unchanged

- **WHEN** `get_chat_history` is called with `chat_id` 777 and `format: "json"`
- **THEN** the result is identical to the result of the same call without `format`

##### Example: JSON is passed through

- **GIVEN** the JSON array a history call produced, and the three calls with no `format`, with `format` null and with `format: "json"`
- **WHEN** each call's answer is made from that array
- **THEN** each answer is that array character for character, and no chat and no sender is looked up

#### Scenario: Private chat as lines

- **WHEN** `get_chat_history` is called for a private chat with `format: "lines"`
- **THEN** each message is one line with its id, its time at `utc_offset`, `in` or `out` and its body, and no line contains the chat id or a sender

##### Example: three messages in private chat 777

- **GIVEN** chat 777 is private and holds, newest first: message 7340032 sent by the account at Unix time 1760172800 with text "see you" LF "bye"; message 6291456 received at 1760086400, a photo with caption "lunch"; message 5242880 received at 1760000000 with text "hello"
- **WHEN** `get_chat_history` is called with `chat_id` 777, `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the first content item is the three lines `7340032 2025-10-11T16:53:20+08:00 out see you\nbye`, `6291456 2025-10-10T16:53:20+08:00 in [photo] lunch` and `5242880 2025-10-09T16:53:20+08:00 in hello`, in that order

#### Scenario: Group chat as lines

- **WHEN** `get_chat_history` is called for a basic group or a supergroup with `format: "lines"`
- **THEN** the first line maps each named sender to its id, and each received message names its sender

##### Example: basic group -42

- **GIVEN** basic group -42 holds, newest first: message 3145728 sent by the account at Unix time 1760000200 with text "ok"; message 2097152 from user 1002 (first name "Bob", last name "Chen") at 1760000100 with text "bye"; message 1048576 from user 1001 (first name "Ada", last name "Lovelace") at 1760000000 with text "hello there"
- **WHEN** `get_chat_history` is called with `chat_id` -42, `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the first content item is the four lines `senders: {"Ada Lovelace":1001,"Bob Chen":1002}`, `3145728 2025-10-09T16:56:40+08:00 out ok`, `2097152 2025-10-09T16:55:00+08:00 in Bob Chen: bye` and `1048576 2025-10-09T16:53:20+08:00 in Ada Lovelace: hello there`

##### Example: display names

| Senders in the result | Line prefix | `senders` object |
| --- | --- | --- |
| user 1001 "Ada" "Lovelace" | `Ada Lovelace: ` | `{"Ada Lovelace":1001}` |
| user 1004 with both names empty | `User 1004: ` | `{"User 1004":1004}` |
| user 1005 whose lookup fails | `User 1005: ` | `{"User 1005":1005}` |
| chat -1000000000043 titled "Daily News" | `Daily News: ` | `{"Daily News":-1000000000043}` |
| users 1002 and 1003, both "Bob" "Chen" | `Bob Chen (1002): `, `Bob Chen (1003): ` | `{"Bob Chen (1002)":1002,"Bob Chen (1003)":1003}` |
| users 1002 and 1003, both "Bob" "Chen", and user 1006 "Bob" "Chen (1002)" | `Bob Chen (1002) (1002): `, `Bob Chen (1003): `, `Bob Chen (1002) (1006): ` | `{"Bob Chen (1002) (1002)":1002,"Bob Chen (1002) (1006)":1006,"Bob Chen (1003)":1003}` |

#### Scenario: Senders are looked up once, and only where lines name them

- **WHEN** `get_chat_history` is called with `format: "lines"` in TDLib mode
- **THEN** each sender a line names is looked up once, and no other user or chat is looked up apart from the chat itself

##### Example: lookups by chat type

| Chat type | Messages, newest first | Users looked up | Chats looked up |
| --- | --- | --- | --- |
| private | received from 1001; sent by the account, 1000 | none | the chat |
| secret | received from 1001 | none | the chat |
| channel | received from chat -1000000000043 | none | the chat |
| basic group | sent by 1000; received from 1001, 1002, 1001 | 1001 and 1002, once each | the chat |
| supergroup | received from chat -1000000000043 twice, then from the chat itself | none | the chat and -1000000000043, once each |

#### Scenario: A message cannot start a line of its own

- **WHEN** a message's text or a sender's name holds a line break or a backslash
- **THEN** the message is still one line, and the break and the backslash can be told apart

##### Example: escapes

| Text | Body |
| --- | --- |
| `a` LF `b` | `a\nb` |
| `a` CR LF `b` | `a\nb` |
| `a` CR `b` | `a\nb` |
| `a` U+2028 `b` | `a\nb` |
| `a` U+0085 `b` | `a\nb` |
| `a` LF U+0301 `b` | `a\n` U+0301 `b` |
| `a\nb` (a backslash and an n) | `a\\nb` |

#### Scenario: Bodies of messages that are not text

- **WHEN** a message in the result is not a text message
- **THEN** its body is its label and the same detail that the archive's day files give it

##### Example: labels in lines

| Message | Body |
| --- | --- |
| `photo` without a caption | `[photo]` |
| `voice_note` with caption "memo" | `[voice_note] memo` |
| `sticker` with emoji 👍 | `[sticker] 👍` |
| `poll` "Lunch?" with options "Yes" and "No" | `[poll] Lunch?\n- Yes\n- No` |
| `location` 25.04, 121.61 | `[location] 25.04,121.61` |
| `other` with `content_type` `messageContact` and `contact_name` "Ann Lee" | `[contact] Ann Lee` |
| `other` with `content_type` `messageScreenshotTaken` | `[other: messageScreenshotTaken]` |

#### Scenario: Messages without a date or direction

- **WHEN** a message in the result has no `date` and no `is_outgoing` (a record the local cache cannot fully decode)
- **THEN** its line has `-` as the time and `?` as the direction, and its body is `[unknown]`

##### Example: an undecodable record

- **GIVEN** private chat 777 whose history is message 5242880 of type `unknown` with neither `date`, `sender` nor `is_outgoing`
- **WHEN** `get_chat_history` is called with `format: "lines"`
- **THEN** the first content item is `5242880 - ? [unknown]`

#### Scenario: Offset given without the line format

- **WHEN** `get_chat_history` is called with `chat_id` 777 and `utc_offset: "+08:00"` and no `format`
- **THEN** the result is an error naming `utc_offset` and no messages are read

##### Example: format and utc_offset values

| `format` | `utc_offset` | Result |
| --- | --- | --- |
| absent, null or `json` | absent or null | JSON |
| `lines` | absent or null | lines at the server's offset |
| `lines` | `+08:00` | lines at 8 hours east |
| `lines` | `-18:00` | lines at 18 hours west |
| `csv`, `Lines`, the empty string or the number 1 | absent | an error naming `format` |
| absent or `json` | `+08:00` | an error naming `utc_offset` |
| `lines` | `+8`, `+18:01`, `0800` or the number 8 | an error naming `utc_offset` |

#### Scenario: Invalid format value

- **WHEN** `get_chat_history` is called with `chat_id` 777 and `format: "csv"`
- **THEN** the result is an error naming `format` and no messages are read

#### Scenario: Empty history as lines

- **WHEN** `get_chat_history` with `format: "lines"` finds no messages
- **THEN** the first content item is the empty string

##### Example: no messages

- **GIVEN** a basic group whose history call returned the array `[]`
- **WHEN** the answer is made with `format: "lines"`
- **THEN** it is the empty string, and no chat and no sender is looked up
