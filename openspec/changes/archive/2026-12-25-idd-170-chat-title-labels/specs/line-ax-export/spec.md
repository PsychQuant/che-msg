## ADDED Requirements

### Requirement: Read a chat name from LINE 26.7 labels

The name of the open chat SHALL be read from the elements beside the split that holds the message list and the composer. When exactly one `AXGrowArea` is among them, the label SHALL be the first `AXButton` after it that has a title; when that title belongs to a control, one of `撥號`, `其他功能`, `聊天選單`, `聊天室選單`, `Chat menu` and `Chat options`, or there is no such button or more than one `AXGrowArea`, the header SHALL give no name. Without an `AXGrowArea` the label SHALL be the only `AXStaticText` there. The text `AD` SHALL NOT be a name. A name SHALL be the label without a final `, N人`, where N is written with digits and digit-group commas; a `chat_title` SHALL be reduced the same way before it is compared.

A chat list row SHALL match a title only when every title its row and cell have is equal to that title, or starts with that title followed by `, ` and at least two more fields separated by `, `, as in `<name>, <last message>, <date>` and `<name>, N人, <last message>, <date>`. The comparison SHALL be exact and SHALL start at the first character; no other part of a row SHALL be compared. No matching row SHALL be `chat_window_not_found` and more than one SHALL be `chat_ambiguous`, both before anything is pressed.

A fragment stored under the title `AD` SHALL be treated as one without a title when a new capture is matched, and SHALL take the title of a capture that continues it.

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
- **THEN** only a unique row whose title starts with the complete name is accepted

##### Example: Rows and the title they match

| Row titles | `chat_title` | Result |
| ---------- | ------------ | ------ |
| `讀書會, 明天見, 昨天` and `讀書會二, 好, 昨天` | `讀書會` | the first row |
| `讀書會, 5人, 明天見, 昨天` | `讀書會` | that row |
| `工作, 週會, 12人, 好, 昨天` | `工作, 週會` | that row |
| `讀書會, 明天見, 昨天` and `讀書會, 5人, 好, 昨天` | `讀書會` | `chat_ambiguous` |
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

## MODIFIED Requirements

### Requirement: Switch to one named chat and restore

If an explicitly named chat has no open window, the server SHALL select only a unique matching sidebar control in the background and verify the exact header before capturing. It SHALL keep a verified route back to the original chat and restore it on success or failure unless interrupted by a foreground change, an unexpected panel or manual selection. It SHALL report failure on unconfirmed restoration and disclose potential read receipts. It SHALL NOT synthesize input events, select by position or read message previews to guess a title.

A row title does not say where the name ends, so a name can also be read as the start of a longer name. When the header confirms, twice in a row, a chat that is neither the original nor the requested one, and the title of the pressed row can be read as that chat's name followed by its other fields, the server SHALL treat it as the result of its own press: it SHALL capture nothing, restore the original chat and report `chat_ambiguous`. Any other header SHALL be treated as a manual selection, without another press.

#### Scenario: Restore the original conversation

- **WHEN** a uniquely named conversation is selected and confirmed
- **THEN** capture runs once and the previously selected conversation is restored even on a capture failure

##### Example: Switch then restore

- **GIVEN** original chat A and an available chat B
- **WHEN** the user requests B
- **THEN** the sequence is select B, verify B, capture B, select A, verify A

#### Scenario: The pressed row belongs to a longer name

- **WHEN** the requested name is the start of the name of the only matching row
- **THEN** nothing is captured, the original chat is restored and the result is `chat_ambiguous`

##### Example: Another reading of the pressed row

- **GIVEN** original chat `A` and one row `讀書會, 二, 好, 昨天`, which belongs to the chat `讀書會, 二`
- **WHEN** the user requests `讀書會`
- **THEN** the row is pressed, the header shows `讀書會, 二`, nothing is captured, `A` is selected again, and the result is `chat_ambiguous`

#### Scenario: Respect manual intervention

- **WHEN** the selected conversation changes unexpectedly, the app becomes active or the original chat cannot be confirmed
- **THEN** do not force another selection or report a successful transaction
