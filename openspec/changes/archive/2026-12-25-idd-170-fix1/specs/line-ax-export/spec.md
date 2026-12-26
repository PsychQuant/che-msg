## MODIFIED Requirements

### Requirement: Read a chat name from LINE 26.7 labels

The name of the open chat SHALL be read from the elements beside the split that holds the message list and the composer. When exactly one `AXGrowArea` is among them, the label SHALL be the first `AXButton` after it that has a title; when that title belongs to a control, one of `撥號`, `其他功能`, `聊天選單`, `聊天室選單`, `Chat menu` and `Chat options`, or there is no such button or more than one `AXGrowArea`, the header SHALL give no name. Without an `AXGrowArea` the label SHALL be the only `AXStaticText` there. The text `AD` SHALL NOT be a name. A name SHALL be the label without a final `, N人`, where N is written with digits and digit-group commas; a `chat_title` SHALL be reduced the same way before it is compared.

The title of a chat list row is `<name>, <last message>, <date>`, or for a group `<name>, N人, <last message>, <date>`, and both the name and the message may hold `, `. A row title SHALL be split at `, `. The row's name SHALL be the fields before the first field, other than the first of all, that is a member count with at least two fields after it; without such a field, the first of exactly three fields; and the whole title when there are fewer than three. A row with such a name SHALL match only the `chat_title` that is equal to it. Any other row has no certain name: it SHALL count as a possible match for every `chat_title` it is equal to or starts with, followed by `, `. When a row and its cell both have a title, both SHALL match.

No matching row SHALL be `chat_window_not_found`. More than one, or one whose name is not certain, SHALL be `chat_ambiguous`. Both SHALL be decided before anything is pressed, for the requested chat and for the open chat the server has to return to.

A fragment stored under the title `AD` SHALL be treated as one without a title, and SHALL be matched with a capture only when no other stored chat matches it. It SHALL take the title of a capture that is verified against it, also when that capture adds no message.

#### Scenario: Header of a LINE 26.7 window

- **WHEN** the elements beside the message pane are an advertisement label, an `AXGrowArea` and the header's buttons
- **THEN** the name is that of the first titled button after the `AXGrowArea`, without the member count

##### Example: Headers and the name they give

| Elements beside the pane, in order | Name |
| ---------------------------------- | ---- |
| text `AD`, grow area, button without a title, button `讀書會`, button `撥號` | `讀書會` |
| text `AD`, grow area, button `讀書會, 5人`, button `撥號` | `讀書會` |
| text `AD`, grow area, button `工作, 週會, 1,204人` | `工作, 週會` |
| text `AD`, grow area, button `撥號`, button `其他功能` | none |
| text `AD`, button `讀書會` | none |
| text `讀書會` | `讀書會` |

#### Scenario: Find the row of a named chat

- **WHEN** a chat title is compared with the rows of the chat list
- **THEN** only a unique row whose name is certain and equal to that title is accepted

##### Example: Rows and the title they match

| Row titles | `chat_title` | Result |
| ---------- | ------------ | ------ |
| `讀書會, 明天見, 昨天` and `讀書會二, 好, 昨天` | `讀書會` | the first row |
| `讀書會, 5人, 明天見, 昨天` | `讀書會` | that row |
| `工作, 週會, 12人, 好, 昨天` | `工作, 週會` | that row |
| `讀書會, 5人, 好, 明天見, 昨天` | `讀書會` | that row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 昨天` | `小明` | the second row |
| `讀書會, 明天見, 昨天` and `讀書會, 5人, 好, 昨天` | `讀書會` | `chat_ambiguous` |
| `讀書會, 二, 好, 昨天` | `讀書會` or `讀書會, 二` | `chat_ambiguous` |
| a row without a title and `小明, 小華, 好, 昨天` | `小明` | `chat_ambiguous` |
| a row without a title and `小明, 小華, 3人, 好, 昨天` | `小明` | `chat_window_not_found` |
| `工作, 週會, 12人, 好, 昨天` | `工作` | `chat_window_not_found` |
| `讀書會, 明天見, 昨天` | `讀書` | `chat_window_not_found` |
| `小明, 讀書會, 昨天` | `讀書會` | `chat_window_not_found` |
| `讀書會, 預覽` | `讀書會` | `chat_window_not_found` |

#### Scenario: Continue a fragment stored under the advertisement label

- **WHEN** a capture with a readable name overlaps a fragment whose stored title is `AD`
- **THEN** the fragment is continued and takes that name

##### Example: A fragment stored as AD

- **GIVEN** a stored fragment of three messages titled `AD`
- **WHEN** a capture titled `讀書會` holds those three messages and one more
- **THEN** the status is `updated`, one message is added, there is still one chat, and its title is `讀書會`

##### Example: A verified capture without news

- **GIVEN** a stored fragment of three messages titled `AD`
- **WHEN** a capture titled `讀書會` holds the same three messages
- **THEN** the status is `current`, no message is added, and the chat's title is `讀書會`

##### Example: A named chat comes first

- **GIVEN** messages 1 to 20 of one chat, of which 1 to 5 are stored as `AD` and 9 to 13 as `讀書會`
- **WHEN** a capture titled `讀書會` holds messages 1 to 20
- **THEN** messages 14 to 20 are added to `讀書會`, and the fragment `AD` stays as it was

### Requirement: Switch to one named chat and restore

If an explicitly named chat has no open window, the server SHALL select only a unique matching sidebar control in the background and verify the exact header before capturing. It SHALL keep a verified route back to the original chat and restore it on success or failure unless interrupted by a foreground change, an unexpected panel or manual selection. It SHALL report failure on unconfirmed restoration and disclose potential read receipts. It SHALL NOT synthesize input events, select by position or read message previews to guess a title.

#### Scenario: Restore the original conversation

- **WHEN** a uniquely named conversation is selected and confirmed
- **THEN** capture runs once and the previously selected conversation is restored even on a capture failure

##### Example: Switch then restore

- **GIVEN** original chat A and an available chat B
- **WHEN** the user requests B
- **THEN** the sequence is select B, verify B, capture B, select A, verify A

#### Scenario: Respect manual intervention

- **WHEN** the selected conversation changes unexpectedly, the app becomes active or the original chat cannot be confirmed
- **THEN** do not force another selection or report a successful transaction
