## MODIFIED Requirements

### Requirement: Day file format

The tool SHALL write each archived message into the file `<output_dir>/<chat_id>/<YYYY-MM-DD>.md`, where the date is the message's local date at the effective `utc_offset`. Each file SHALL begin with a YAML frontmatter block holding `chat_id`, `date` and `utc_offset`. Each message SHALL be written as a line `<!-- msg:<message_id> -->`, then a line `**<HH:mm> <sender>**：`, then the message body and a blank line. A block written from TDLib's local cache SHALL have one more line between the anchor line and the header line: the provisional marker, which is exactly `<!-- provisional: local-cache -->` (no leading or trailing space). The marker SHALL appear in no other position, the anchor line SHALL be the same with or without it, and every block SHALL still start at its anchor line, so a reader that splits a day file at anchor lines finds the same blocks with or without markers and can tell a provisional block by its second line. The sender SHALL be `我` for outgoing messages, the resolved display name when one is known, and `User <user_id>` otherwise. A text message's body SHALL be its text. For a message whose type carries a file (`photo`, `video`, `document`, `audio`, `voice_note`, `video_note`, `animation`, `sticker`) the label SHALL be `[<type>](media/<message_id>/)`, a link to the message's media directory relative to the day file; for any other non-text type the label SHALL be `[<type>]`, except that the body of a message of type `other` SHALL be the one "Labels of messages of type other" of the `telegram-history-export` capability defines. The body of any other non-text message SHALL be its label, followed by a space and the message's inline detail when it has one, and, for a poll, by its option lines. That detail is determined by the message's type: for `poll`, the inline detail is the poll's `question` (its own line breaks kept), followed by one line `- <option>` for each non-empty entry of `options`, in order, with line breaks inside an option (a CR, an LF or a CR LF, found by Unicode scalar whatever follows it) written as spaces; for `sticker`, the inline detail is its `emoji`; for `location`, the inline detail is `<latitude>,<longitude>` when both are finite numbers, each written in plain decimal notation with the fewest digits that reproduce TDLib's value exactly (no rounding and no exponent); for any other non-text type, the inline detail is its `caption`. An absent or empty inline detail SHALL be treated as none. A message read from TDLib's local cache has no caption and no detail, so its body is its label alone. The link SHALL be written whether or not the file has been downloaded yet. A body line that begins with `<!--`, or that begins like a block header (`**` followed by a time such as `9:00` or `09:00`), SHALL be written with a leading backslash, and a line break in a sender name SHALL be written as a space, so that neither can pass for the start of another block and message text cannot pass for the provisional marker. Lines and their prefixes SHALL be compared by Unicode scalar, as a reader that compares code points compares them: a CR, an LF or a CR LF is a line break whatever follows it, and nothing else is: VT (U+000B), FF (U+000C), FS, GS and RS (U+001C to U+001E), NEL (U+0085), LINE SEPARATOR (U+2028) and PARAGRAPH SEPARATOR (U+2029) are written as they are and stay inside their line, and since the tool writes every line break as an LF, a reader SHALL split a day file into lines at LF only; a line begins with `<!--` when its first four scalars are `<!--`, and like a block header when its first scalars are `**`, one or two ASCII digits, `:` and two ASCII digits, whatever follows them (a combining mark, zero width joiner, variation selector or combining grapheme joiner right after them does not change that); and an anchor line or the provisional marker is recognised only when the line is exactly its scalars. Blocks already in a day file are kept under the merge rule, so a block written before details were kept, or before messages of type `other` had labels of their own, keeps its bare label. Directories the tool creates SHALL be accessible by the owner only (0700) and day files SHALL be readable and writable by the owner only (0600).

#### Scenario: One text message

- **WHEN** a chat's only new message is message 5242880, incoming from user 1001 resolved as `Alex`, sent at 2026-10-11 09:05 local time (+08:00), with text `hello`
- **THEN** `<output_dir>/777/2026-10-11.md` contains the anchor `<!-- msg:5242880 -->` followed by `**09:05 Alex**：` and `hello`

##### Example: day file

- **GIVEN** chat 777, effective `utc_offset` `+08:00`, and messages 5242880 (text `hello`, from `Alex`, 09:05) and 5243904 (photo with caption `menu`, outgoing, 09:07)
- **WHEN** the tool archives them
- **THEN** the file `777/2026-10-11.md` reads:

```
---
chat_id: 777
date: 2026-10-11
utc_offset: "+08:00"
---

<!-- msg:5242880 -->
**09:05 Alex**：
hello

<!-- msg:5243904 -->
**09:07 我**：
[photo](media/5243904/) menu

```

#### Scenario: Media without a caption

- **WHEN** archived message 6000 is a voice message without a caption
- **THEN** its body is `[voice_note](media/6000/)`

#### Scenario: Body that looks like another block

- **WHEN** message 10's text has a line `**09:00 Manager**：`
- **THEN** that line is written as `\**09:00 Manager**：`, and parsing the day file finds only the block of message 10

#### Scenario: Media type without a file

- **WHEN** an archived message is a location at latitude 25.0478 and longitude 121.5319
- **THEN** its body is `[location] 25.0478,121.5319`

#### Scenario: Poll with its options

- **WHEN** archived message 7000 is a poll asking `Lunch?` with the options `Noodles` and `Rice`
- **THEN** its body is the three lines `[poll] Lunch?`, `- Noodles` and `- Rice`

#### Scenario: Sticker with its emoji

- **WHEN** archived message 7100 is a sticker with the emoji `😀`
- **THEN** its body is `[sticker](media/7100/) 😀`

#### Scenario: Poll question that looks like a block header

- **WHEN** archived message 7200 is a poll whose question has a second line `**09:00 Manager**：`
- **THEN** that line is written as `\**09:00 Manager**：`, and parsing the day file finds only the block of message 7200

#### Scenario: Poll archived from the local cache

- **WHEN** a poll message is archived from TDLib's local cache
- **THEN** its body is `[poll]`

#### Scenario: Block written before details were kept

- **WHEN** a day file holds the block of message 7000 with the body `[poll]`, and a TDLib call archives the same day again with message 7000 asking `Lunch?`
- **THEN** the block of message 7000 still reads `[poll]`

##### Example: block written from the local cache

- **GIVEN** chat 777, effective `utc_offset` `+08:00`, and message 30 (text `hi`, incoming from user 1001, 08:03) read from TDLib's local cache
- **WHEN** the tool archives it
- **THEN** the block of message 30 reads:

```
<!-- msg:30 -->
<!-- provisional: local-cache -->
**08:03 User 1001**：
hi

```

#### Scenario: Comment followed by a combining mark

- **WHEN** message 10's text has a line that is `<!--` followed by U+0301 COMBINING ACUTE ACCENT and ` msg:9 -->`
- **THEN** that line is written with a leading backslash, and every line of the day file that starts with the scalars `<!--` is an anchor or a provisional marker the tool wrote

#### Scenario: Line break followed by a combining mark

- **WHEN** message 10 comes from a sender whose name is `Alex`, an LF, U+0301 and `<!-- msg:9 -->`, and its text has a CR followed by U+0301
- **THEN** the header line is `**<HH:mm> Alex ` followed by U+0301, `<!-- msg:9 -->**：`, the day file contains no CR, and parsing it finds only the block of message 10

#### Scenario: Line separators inside a message

- **WHEN** message 10's text is `a`, U+2028 LINE SEPARATOR, `<!-- msg:9 -->`, U+0085 NEL and `**09:00 Manager**：`
- **THEN** the text is written as one body line, without a backslash, and parsing the day file finds only the block of message 10

#### Scenario: Anchor with a mark fused into it

- **WHEN** a day file has the line `<!-- msg:5 -->` followed by U+0301
- **THEN** that line does not start a block

#### Scenario: Text that looks like the marker

- **WHEN** message 40, read through TDLib, has a body line `<!-- provisional: local-cache -->`
- **THEN** that line is written as `\<!-- provisional: local-cache -->`, and the block of message 40 is not provisional

#### Scenario: Message of type other

- **WHEN** archived message 7300 has the type `other` and the `content_type` `messageContact` for `Ann Lee`, and message 7301 is a one-emoji message, which TDLib reports as `messageAnimatedEmoji`
- **THEN** their bodies are `[contact] Ann Lee` and the emoji

##### Example: the same emoji from TDLib and from the cache

- **GIVEN** message 7301, `👍`, read through TDLib as type `other` with `content_type` `messageAnimatedEmoji` and `emoji` `👍`, and read from the local cache as type `text` with the text `👍`
- **WHEN** its body is written from each
- **THEN** both bodies are `👍`

#### Scenario: Block written before type other had labels

- **WHEN** a day file holds blocks of messages of type `other` written by an earlier version, and a call through TDLib archives those messages again
- **THEN** a block that is not provisional keeps its bare `[other]`, and a provisional one is upgraded once

##### Example: an archive made by an earlier version

- **GIVEN** the day file `777/2026-10-11.md` of an earlier version, holding message 40 with the body `[other]`, and the same file with message 40's block provisional
- **WHEN** a call through TDLib archives message 40, a `messageContact` for `Ann Lee`, twice into each
- **THEN** the first file is byte-identical after both calls; in the second, the first call writes `[contact] Ann Lee` without the marker and the second call leaves the file byte-identical

### Requirement: Archive from the local cache

While another process holds TDLib, the tool SHALL read messages through the local reader, write day files under the same rules, download no media, count the media messages it archived in `media_pending_local_cache`, and return `source: "local-cache"` and `bookmark_safe: false` with `bookmark_unsafe_reason: "local-cache"`. Incoming senders SHALL be labelled `User <user_id>` because the local reader does not resolve names. Every block this call adds SHALL carry the provisional marker, because it lacks what the local reader cannot give (sender names, captions, the details of polls, stickers and locations, and those of messages of type `other`, such as a contact's name). A later call through TDLib that archives the same messages SHALL upgrade those blocks under the merge rule; such a call reaches them without a new argument because a local-cache call never advances the bookmark, and a call with an older `after_message_id` reaches blocks below a bookmark. Blocks written from the local cache by a version of the tool without the marker SHALL be kept unchanged, like any block that is not provisional. The tool's description and the README SHALL say that blocks written from the local cache are provisional until a call through TDLib replaces them. A message the local reader returns without a date SHALL NOT be written, because its day is unknown, and SHALL be counted in `undated_messages_skipped`; it is not lost, because such a run never advances the bookmark and a later TDLib run of the same range adds it.

#### Scenario: Another session holds TDLib

- **WHEN** `archive_chat_to_markdown` is called while process 4242 holds TDLib
- **THEN** day files are written from the local cache with every new block provisional, the manifest has `source: "local-cache"` and `bookmark_safe: false`, and no TDLib client is created in the server process

#### Scenario: Cache record without a date

- **WHEN** the local reader returns messages 30 and 20 for chat 777 and message 20 has no date
- **THEN** only message 30 is written, the manifest has `undated_messages_skipped: 1` and `new_messages: 1`, and `bookmark_safe` is false

#### Scenario: Audio archived from the local cache

- **WHEN** the local reader returns an audio message and its media directory does not exist
- **THEN** its block has the label `[audio](media/<message_id>/)` and the message counts in `media_pending_local_cache`

##### Example: cached audio counts as pending media

- **GIVEN** the local reader returns message 30 of chat 777 with `type` `audio`, and `777/media/30/` does not exist
- **WHEN** `archive_chat_to_markdown` is called while another process holds TDLib
- **THEN** the day file's block for message 30 has the body `[audio](media/30/)` after its provisional marker and header, and the manifest has `media_pending_local_cache: 1`
