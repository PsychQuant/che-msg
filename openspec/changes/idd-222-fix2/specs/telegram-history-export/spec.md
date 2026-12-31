## MODIFIED Requirements

### Requirement: `get_chat_history` line format

`get_chat_history` SHALL accept an optional `format` argument whose value is `json` or `lines`; an absent or null `format` SHALL mean `json`. With `json`, the result SHALL be identical to the result of the same call without `format`. Any other value, or a value that is not a string, SHALL produce an error result naming `format` before TDLib or the local cache is read.

With `lines`, the first content item SHALL be plain text with one line per message, in the order the JSON array of the same call would list the messages, lines separated by a single LF and no trailing LF. Each line SHALL be `<id> <time> <direction> <body>`, where:

- `<id>` is the message id;
- `<time>` is the message date as `YYYY-MM-DDTHH:MM:SS±HH:MM` at `utc_offset`, or `-` when the message has no date;
- `<direction>` is `out-pending` or `out-failed` for a message with a `sending_state`, whatever its `is_outgoing` (the local cache stores what you send to yourself as not outgoing); otherwise `out` when `is_outgoing` is true, `in` when it is false, and `?` when the message has no `is_outgoing`. When the message has a `reply_to`, the reply mark follows it without a space: `>` and then `<message_id>` for a message of the same chat, `<chat_id>/<message_id>` for a message of another chat, `?` for a message TDLib gives no ids for, and `story` for a story;
- `<body>` is the message's body as "Markdown output format" and "Labels of messages of type other" define it, with `[<type>]`, the message's `type` value, as the label of every non-text type: the `text` of a text message, a label followed by one space and the caption of a photo that has one, a poll's question and one `- <option>` line per option, a sticker's emoji, a location's coordinates, and for type `other` the label its `content_type` gives.

Inside a body or a display name, each backslash SHALL be written as `\\` and each line break as the two characters `\n`, so that one message is one line whatever its text holds. Line breaks SHALL be found by Unicode code point and are exactly these: CR LF as one, LF, CR, VT (U+000B), FF (U+000C), NEL (U+0085), LINE SEPARATOR (U+2028) and PARAGRAPH SEPARATOR (U+2029). Inside a display name, each colon SHALL also be written as `\:`, so the first colon of a line's `<body>` part that no backslash escapes ends the name, whatever name its owner chose. A line SHALL NOT have a part for the message's own `chat_id`. Apart from the text people wrote, the id of a chat stands only in the reply mark of a reply to a message of another chat, and where a chat is named as a sender.

In a private chat, a secret chat or a channel, lines SHALL NOT name the sender. In a basic group, a supergroup, or a chat whose type the server cannot determine, every line of a message that is not outgoing, has no `sending_state` and has a `sender` SHALL write the sender's display name followed by `: ` before the body, and the first line SHALL be `senders: ` followed by a compact JSON object with sorted keys that maps each display name, exactly as the lines write it, to the sender's id (`user_id` for a user, `chat_id` for a chat). The `senders` line SHALL be present only when at least one line names a sender.

A user's display name SHALL be the user's first and last name joined by one space, omitting an empty part; when the lookup fails or both parts are empty it SHALL be `User <user_id>`. A chat sender's display name SHALL be the chat's title, or `Chat <chat_id>` when the title cannot be determined. A display name SHALL be written as `<name> (<id>)`, with its sender's own id, in the lines and in the `senders` object when at least one of these holds, and as `<name>` otherwise:

- another sender in the result has the same display name as written;
- the name holds a parenthesis, `(` or `)`, with which it could end in another sender's id;
- the name holds a code point with the Unicode property Default_Ignorable_Code_Point, which is not visible, such as U+200B.

The server SHALL look up each distinct sender named in the lines at most once per call, SHALL NOT look up the sender of an outgoing message, and SHALL NOT look up senders in a private chat, a secret chat or a channel. A failed sender lookup SHALL NOT fail the call.

`utc_offset` SHALL be `+HH:MM` or `-HH:MM` with an absolute value of at most 18:00, the form `archive_chat_to_markdown` accepts; when it is absent or null, the server's current offset SHALL be used. `utc_offset` SHALL be accepted only together with `format: "lines"`; with `format` absent or `json`, or with a malformed value, the call SHALL return an error result naming `utc_offset`. `utc_offset` SHALL NOT change how `since_date` and `until_date` are interpreted.

When the call returns no messages, the first content item SHALL be the empty string. Content items after the first (the local-cache source note or the sync note, and the message-text notice, which stays last) SHALL be the same as with `json`.

#### Scenario: Default format is unchanged

- **WHEN** `get_chat_history` is called with `chat_id` 777 and `format: "json"`
- **THEN** the result is identical to the result of the same call without `format`

##### Example: JSON is passed through

- **GIVEN** the JSON array a history call produced, and the three calls with no `format`, with `format` null and with `format: "json"`
- **WHEN** each call's answer is made from that array
- **THEN** each answer is that array character for character, and no chat and no sender is looked up

#### Scenario: A reply names its message

- **WHEN** a message in the result replies to another message or to a story
- **THEN** its direction carries the reply mark, and every other part of its line is the same as without the reply

##### Example: marks after the direction

A message of chat 777 received at Unix time 1760000000 with text "a", at `utc_offset` `+08:00`:

| `reply_to` | `is_outgoing`, `sending_state` | Line |
| --- | --- | --- |
| absent | false, absent | `6291456 2025-10-09T16:53:20+08:00 in a` |
| message 5242880 of chat 777 | false, absent | `6291456 2025-10-09T16:53:20+08:00 in>5242880 a` |
| message 5242880 of chat 777, with a quote | true, absent | `6291456 2025-10-09T16:53:20+08:00 out>5242880 a` |
| message 5242880 of chat 777 | true, `failed` | `6291456 2025-10-09T16:53:20+08:00 out-failed>5242880 a` |
| message 1048576 of chat -1000000000043 | false, absent | `6291456 2025-10-09T16:53:20+08:00 in>-1000000000043/1048576 a` |
| a message without ids | false, absent | `6291456 2025-10-09T16:53:20+08:00 in>? a` |
| a story | false, absent | `6291456 2025-10-09T16:53:20+08:00 in>story a` |

##### Example: a text that looks like a mark

- **GIVEN** private chat 777 with message 6291456, which replies to nothing, received at Unix time 1760000000 with text ">5242880 a", and message 7340032, which replies to message 5242880, received at the same time with text ">1 b"
- **WHEN** `get_chat_history` is called with `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the lines are `6291456 2025-10-09T16:53:20+08:00 in >5242880 a` and `7340032 2025-10-09T16:53:20+08:00 in>5242880 >1 b`: the mark is the part before the third space of the line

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
| users 1002 and 1003, both "Bob" "Chen", and user 1006 "Bob" "Chen (1002)" | `Bob Chen (1002): `, `Bob Chen (1003): `, `Bob Chen (1002) (1006): ` | `{"Bob Chen (1002)":1002,"Bob Chen (1002) (1006)":1006,"Bob Chen (1003)":1003}` |

#### Scenario: A name cannot pass for another sender

- **WHEN** a member of a group has chosen a name that imitates another member's name, id or message
- **THEN** each line still tells which sender wrote it and where its body starts

##### Example: names that imitate

User 1001 is "Ada" "Lovelace". `<ZWSP>` stands for the character U+200B.

| Sender | Text | Line after `in ` | Key in the `senders` object |
| --- | --- | --- | --- |
| user 1001 | `yes: send it` | `Ada Lovelace: yes: send it` | `Ada Lovelace` |
| user 2001 "Ada" "Lovelace: yes" | `send it` | `Ada Lovelace\: yes: send it` | `Ada Lovelace\: yes` |
| user 2002 "Ada" "Lovelace (1001)" | `send it` | `Ada Lovelace (1001) (2002): send it` | `Ada Lovelace (1001) (2002)` |
| user 2003 "Ada" "Love`<ZWSP>`lace" | `send it` | `Ada Love<ZWSP>lace (2003): send it` | `Ada Love<ZWSP>lace (2003)` |

##### Example: every line gives back its sender and its body

- **GIVEN** 500 group histories of 1 to 6 received messages whose names and texts are drawn, with a fixed seed, from colons, spaces, backslashes, line breaks, parentheses, digits, U+200B, U+0301 and a few letters
- **WHEN** each is written with `format: "lines"` and read back: the key before the first colon that no backslash escapes, looked up in the `senders` object, and the text after it
- **THEN** every line gives the id of the message's sender and its text as written by "escapes"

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

---
### Requirement: Message objects say what they reply to

In TDLib mode, these message objects SHALL carry `reply_to`, an object, when the message is a reply: those in the answers of the tools `get_chat_history` and `search_messages` and in the JSON of the commands `telegram-all history` and `telegram-all search`, and each `last_message` in the answers of `get_chats`, `search_chats` and `get_chat` and in the JSON of `telegram-all chats`. No other message object in the answer of a tool or in the output of a command SHALL carry the field. So the answers of `send_message`, `edit_message`, `forward_messages` and `create_group` and the output of `telegram-all send` SHALL NOT carry it, whether or not the message is a reply: TDLib answers a forward with a reply that names its message by a temporary id, which is gone once that message is sent, and a quote can be text other people wrote, which the other answers do not mark as such. `reply_to` SHALL hold `type` and, by its value, these fields and no other:

- `message`, for a reply to a message: `message_id` and `chat_id`, the message replied to and its chat, also when it is the chat of the reply; and `quote`, the text of the passage quoted from it, by the sender or by Telegram itself, when TDLib gives one that is not empty. TDLib writes 0 for an id it does not know; when either is 0, both SHALL be left out.
- `story`, for a reply to a story: `story_id` and `story_poster_chat_id`.

For a message with a `sending_state`, `message_id` can be temporary, as its own `id` is. A field that comes from the content SHALL NOT replace `reply_to`.

The local cache does not give what a message replies to. A message object answered from it SHALL NOT carry `reply_to`, and SHALL NOT say in another way whether the message is a reply; the source note of "Reader marks its results as coming from the local cache" says so for the whole answer. Because an MCP client reads the tool list and not the README, the descriptions of `get_chat_history` and `search_messages` SHALL name `reply_to`, both its types and their fields of a message, say that the ids can be left out, and say that answers from the local cache do not have it; those of `get_chats`, `search_chats` and `get_chat` SHALL name `reply_to`, and those of `get_chats` and `search_chats`, which the local cache can answer, SHALL say the same about its answers; and the description of the `format` parameter SHALL show the four forms of the reply mark of "`get_chat_history` line format" and say that a `>` after the space is part of the message.

#### Scenario: A reply in the message JSON

- **WHEN** a message that replies to another message or to a story is returned
- **THEN** its message object says to which one, and with which quote

##### Example: what each reply carries

| TDLib's `reply_to` | `reply_to` of the message object |
| --- | --- |
| none | absent |
| message 5242880 of chat 777, no quote | `{"type":"message","message_id":5242880,"chat_id":777}` |
| message 5242880 of chat 777, quote "these two" | `{"type":"message","message_id":5242880,"chat_id":777,"quote":"these two"}` |
| message 5242880 of chat 777, an empty quote | `{"type":"message","message_id":5242880,"chat_id":777}` |
| message 0 of chat 0, quote "from elsewhere" | `{"type":"message","quote":"from elsewhere"}` |
| message 0 of chat 777, or message 5242880 of chat 0, no quote | `{"type":"message"}` |
| story 7 of chat 1001 | `{"type":"story","story_id":7,"story_poster_chat_id":1001}` |

##### Example: a reply decoded from TDLib's own JSON

- **GIVEN** two text messages of chat 777 as TDLib sends them: message 6291456 with a `reply_to` of type `messageReplyToMessage` for message 5242880 of chat 777, and message 7340032 with `reply_to` null
- **WHEN** their message objects are made
- **THEN** the first has `reply_to` `{"type":"message","message_id":5242880,"chat_id":777}`, the second has no `reply_to`, and both keep `id`, `chat_id`, `date`, `sender`, `is_outgoing`, `type` and `text`

#### Scenario: A reply in every output that reads

- **WHEN** a tool or a command that reads messages or chats answers through TDLib with a message that is a reply
- **THEN** the message object has `reply_to`

##### Example: outputs that keep the reply

| Output | Library method | Where the reply stands |
| --- | --- | --- |
| `get_chat_history`, `telegram-all history` | `getChatHistory` | the message |
| `search_messages`, `telegram-all search` | `searchMessages` | the message |
| `get_chats`, `telegram-all chats` | `getChats` | `last_message` |
| `search_chats` | `searchChats` | `last_message` |
| `get_chat` | `getChat` | `last_message` |

#### Scenario: A reply in the answer of a change

- **WHEN** a tool that sends, edits, forwards or creates answers with a message that is a reply
- **THEN** its message object has no `reply_to`

##### Example: no reply_to after a change

- **GIVEN** a text message that replies to message 5242880 of chat 777 and quotes "these two"
- **WHEN** its object is made for `get_chat_history`, and for `send_message`, `edit_message`, `forward_messages` or `create_group`
- **THEN** the first has `reply_to` with the quote, and the others have no `reply_to`

#### Scenario: A reply in the local cache

- **WHEN** the message is answered from the local cache
- **THEN** its message object has no `reply_to`

##### Example: a cached reply

- **GIVEN** two cached text messages that are replies: one whose record has TDLib's flag for reply data and those data after its content, and one of the older form, with the id of the message replied to before its content
- **WHEN** the reader makes their message objects
- **THEN** each object has its `text` and no `reply_to`

#### Scenario: Tool list names the reply

- **WHEN** an MCP client lists the tools
- **THEN** it can learn of `reply_to` and of the mark without the README

##### Example: both reading tools describe reply_to

- **GIVEN** the server's tool list
- **WHEN** the descriptions of `get_chat_history` and `search_messages`, and of the parameter `format`, are read
- **THEN** each tool's description contains `reply_to`, `message_id`, `chat_id`, `quote` and `story` and says that local-cache answers do not have it; those of `get_chats`, `search_chats` and `get_chat` contain `reply_to`, the first two with the same sentence on local-cache answers; and that of `format` contains `in>123`, `in>chat/123`, `in>?` and `in>story` and says that a `>` after the space is part of the message
