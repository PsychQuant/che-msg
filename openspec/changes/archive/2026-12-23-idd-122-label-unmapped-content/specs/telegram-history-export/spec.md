## ADDED Requirements

### Requirement: Labels of messages of type other

In every Markdown file the server writes — the dump of `dump_chat_to_markdown` and the day files of `archive_chat_to_markdown` — the body of a message whose `type` is `other` SHALL be determined by its `content_type` as in this table, and by nothing else:

| `content_type` | Body |
| --- | --- |
| `messageAnimatedEmoji` | its `emoji` alone, without a label, so that it reads like the text message it is in the local cache |
| `messageContact` | `[contact]`, with the detail `contact_name` |
| `messageVenue` | `[venue]`, with the detail `title` and `address`, joined by `, ` |
| `messageDice` | `[dice]`, with the detail `emoji` and `value`, joined by a space |
| `messageCall` | `[call]` |
| `messageStory` | `[story]` |
| `messagePinMessage` | `[pin]` |
| any other constructor name | `[other: <content_type>]` |
| none, or a value that is not an ASCII lower-case letter followed by nothing but ASCII letters and digits | `[other]` |

The table is closed: a new short label needs a change of this requirement. A detail SHALL follow its label after one space. A field that is missing or empty, or a `value` that is not a whole number, SHALL be left out together with its separator, and when no field is left the body SHALL be the label alone; a `messageAnimatedEmoji` without an emoji SHALL be `[other: messageAnimatedEmoji]`, so that no body is empty. A CR, an LF or a CR LF in a contact's name, a venue's title or address, or a dice's emoji SHALL be written as a space, found by Unicode scalar whatever follows it. The two files SHALL write the same body for the same message; the day file's own rule for body lines that look like an anchor or a block header applies on top.

#### Scenario: Unmapped content in Markdown

- **WHEN** a message of type `other` is written to a dump or a day file
- **THEN** its body says what the message is as far as its `content_type` tells

##### Example: the body of each kind

- **GIVEN** messages of type `other` with the fields in this table

| Fields | Body |
| --- | --- |
| `messageAnimatedEmoji`, `emoji` `👍` | `👍` |
| `messageContact`, `contact_name` `Ann Lee` | `[contact] Ann Lee` |
| `messageVenue`, `title` `Cafe`, `address` `1 Main St` | `[venue] Cafe, 1 Main St` |
| `messageDice`, `emoji` `🎲`, `value` 5 | `[dice] 🎲 5` |
| `messageCall`, `duration` 60 | `[call]` |
| `messageStory`, `story_id` 7 | `[story]` |
| `messagePinMessage`, `pinned_message_id` 5242880 | `[pin]` |
| `messageScreenshotTaken` | `[other: messageScreenshotTaken]` |
| no `content_type` | `[other]` |

- **WHEN** each is written to a dump and to a day file
- **THEN** both bodies are the one in the table

#### Scenario: Fields that are missing

- **WHEN** a message of type `other` lacks a field of its detail, as one from the local cache lacks all of them
- **THEN** what is there is written, and no separator is left over

##### Example: missing and empty fields

- **GIVEN** a `messageContact` without a name and one with an empty name, a `messageVenue` with only the title `Cafe` and one with only the address `1 Main St`, a `messageDice` with the emoji `🎲` and no `value`, one with `value` 5 and no emoji, and a `messageAnimatedEmoji` without an emoji
- **WHEN** their bodies are written
- **THEN** they are `[contact]`, `[contact]`, `[venue] Cafe`, `[venue] 1 Main St`, `[dice] 🎲`, `[dice] 5` and `[other: messageAnimatedEmoji]`

#### Scenario: Line break in a detail

- **WHEN** a contact's name or a venue's title or address contains a line break
- **THEN** the body stays on one line

##### Example: a name that would start a block

- **GIVEN** a `messageContact` named `Ann`, an LF, U+0301 and `<!-- msg:9 -->`
- **WHEN** it is written to a day file as message 10
- **THEN** its body is one line, and parsing the day file finds only the block of message 10

#### Scenario: Value that is not a constructor name

- **WHEN** `content_type` holds text that is not shaped like a constructor name
- **THEN** that text is not written

##### Example: a printed payload is not a label

- **GIVEN** a message of type `other` whose `content_type` is `Contact(phoneNumber: "+15550100")`
- **WHEN** its body is written
- **THEN** it is `[other]`

## MODIFIED Requirements

### Requirement: Markdown output format

The Markdown file produced by `dump_chat_to_markdown` SHALL conform to the following structure:

- A level-1 heading with chat identifier, e.g. `# 對話：<chat title> (chat_id=<id>)`.
- A metadata line listing export timestamp, total message count, and active date range.
- A horizontal rule (`---`) separating metadata from content.
- Level-2 headings per calendar day in local timezone, formatted `## YYYY-MM-DD`, in chronological order (oldest day first within the exported range).
- Each message rendered as `**HH:mm <sender>**：` followed by a newline and the message body on the next line(s).
- Outgoing messages MUST use the configured `self_label` value as `<sender>`.
- Non-text message types MUST render as bracketed placeholders: `[photo]`, `[voice]`, `[video]`, `[video_note]`, `[sticker]`, `[document]`, `[location]`, `[animation]`, `[poll]`, `[audio]`; a message of type `other` MUST render as "Labels of messages of type other" defines, and a message whose type is none of these, such as `unknown` from the local cache, as `[other]`. The placeholder MUST be followed by a space and the message's inline detail when it has one, and, for a poll, by its option lines. The detail of a non-text message is determined by its type (for `other`, by "Labels of messages of type other"): for `poll`, the inline detail is the poll's `question` (its own line breaks kept), followed by one line `- <option>` for each non-empty entry of `options`, in order, with line breaks inside an option (a CR, an LF or a CR LF, found by Unicode scalar whatever follows it) written as spaces; for `sticker`, the inline detail is its `emoji`; for `location`, the inline detail is `<latitude>,<longitude>` when both are finite numbers, each written in plain decimal notation with the fewest digits that reproduce TDLib's value exactly (no rounding and no exponent); for any other non-text type, the inline detail is its `caption` (photo, video, voice note, document, animation, audio), with the caption's own line breaks kept. An absent or empty inline detail MUST be treated as none. A dump answered from TDLib's local cache has no captions, no poll, sticker or location details and no details of a message of type `other`, because that reader does not decode them (the `telegram-local-reader` capability omits a field it cannot determine).
- Consecutive messages from the same sender MUST each retain their own timestamp line; the implementation MUST NOT merge them into a single block.

#### Scenario: Text message formatting

- **WHEN** an outgoing text message "會議幾點開始？" is sent at 2026-04-14 14:32 local time
- **AND** `self_label` is `"我"`
- **THEN** the Markdown output contains `**14:32 我**：\n會議幾點開始？` under the `## 2026-04-14` heading

#### Scenario: Photo placeholder

- **WHEN** a message of type `messagePhoto` with no caption (TDLib's caption text is empty) is encountered
- **THEN** the Markdown body for that message is exactly `[photo]`

#### Scenario: Caption kept

- **WHEN** a message of type `messagePhoto` has the caption `menu`
- **THEN** the Markdown body for that message is exactly `[photo] menu`

#### Scenario: Poll with its options

- **WHEN** a poll message asks `Lunch?` with the options `Noodles` and `Rice`
- **THEN** the Markdown body for that message is exactly `[poll] Lunch?\n- Noodles\n- Rice`

#### Scenario: Sticker and location details

- **WHEN** a sticker message has the emoji `😀` and a location message is at latitude 25.0478 and longitude 121.5319
- **THEN** their Markdown bodies are exactly `[sticker] 😀` and `[location] 25.0478,121.5319`

#### Scenario: Coordinate near zero

- **WHEN** a location message is at latitude 0.00001 and longitude -0.5
- **THEN** the Markdown body for that message is exactly `[location] 0.00001,-0.5`

#### Scenario: Poll from the local cache

- **WHEN** `dump_chat_to_markdown` is answered from TDLib's local cache and the chat holds a poll message
- **THEN** the Markdown body for that message is exactly `[poll]`

#### Scenario: Message of type other

- **WHEN** the exported range holds messages of type `other`
- **THEN** each says what it is wherever its `content_type` is known

##### Example: a dump with a contact and a one-emoji message

- **GIVEN** three messages from `Alex` sent at 09:05, 09:06 and 09:07 local time: a `messageContact` for `Ann Lee`, a `messageAnimatedEmoji` with the emoji `👍`, and one of type `unknown`
- **WHEN** they are written as Markdown
- **THEN** the day section holds, in order, `**09:05 Alex**：\n[contact] Ann Lee`, `**09:06 Alex**：\n👍` and `**09:07 Alex**：\n[other]`

#### Scenario: Message of type other from the local cache

- **WHEN** `dump_chat_to_markdown` is answered from TDLib's local cache and the chat holds messages of type `other`
- **THEN** each gets the label its `content_type` gives, without a detail, and `[other]` when the reader gives no `content_type`

##### Example: a cached contact and a cached dice

- **GIVEN** the cache holds a message whose internal content type is 8 (`Contact`) in one chat and one whose internal content type is 41 (`Dice`) in another
- **WHEN** each chat is dumped from the local cache
- **THEN** the bodies are exactly `[contact]` and `[other]`

#### Scenario: Day heading chronological order

- **WHEN** the exported range spans 2026-04-12 through 2026-04-14
- **THEN** day headings appear in the order `## 2026-04-12`, `## 2026-04-13`, `## 2026-04-14`
