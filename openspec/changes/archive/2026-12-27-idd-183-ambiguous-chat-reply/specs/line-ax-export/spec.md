## MODIFIED Requirements

### Requirement: Switch to one named chat and restore

If an explicitly named chat has no open window, the server SHALL select only a unique matching sidebar control in the background and verify the exact header before capturing. It SHALL keep a verified route back to the original chat and restore it on success or failure unless interrupted by a foreground change, an unexpected panel or manual selection. It SHALL report failure on unconfirmed restoration and disclose potential read receipts. It SHALL NOT synthesize input events, select by position or read message previews to guess a title.

Both rows SHALL be found by their names before the first press. For each press the server SHALL use the row found then, as long as it is still in the list and its title still is, or starts with, the chat's name followed by `, `; otherwise it SHALL stop with `view_changed`, or `restore_unconfirmed` on the way back. It SHALL NOT look for the row by name again, because a new message changes its title.

A row title does not always say where the name ends, so the press can open another chat than the requested one. When the header names a chat whose name the pressed row's title starts with, but not the requested one, the server SHALL capture nothing, SHALL press the original chat's row again and SHALL report `other_chat_opened`; when the header then does not name the original chat, it SHALL report `restore_unconfirmed`. A header that names any other chat is a manual selection.

When the row of the open chat is taken for another chat, because of a member count in its last message, and one other row can have the name of the open chat, the server SHALL go on as with a unique name, and the way back leads to that other chat of the same name. Its header gives the same name, so the server cannot notice this and reports success. The README SHALL say so.

The reply to `chat_ambiguous` SHALL say which name is not unique and which chat to rename in LINE: one of those that can have the requested name, or the open chat when its own name is not unique. The name of the open chat is looked up first. When one row fits both names, the reply SHALL say so, ask the user to check the requested name, and name the open chat as the one to rename. The reply to `other_chat_opened` SHALL say that another chat was opened and may show as read. Neither SHALL contain a chat name.

#### Scenario: Restore the original conversation

- **WHEN** a uniquely named conversation is selected and confirmed
- **THEN** capture runs once and the previously selected conversation is restored even on a capture failure

##### Example: Switch then restore

- **GIVEN** original chat A and an available chat B
- **WHEN** the user requests B
- **THEN** the sequence is select B, verify B, capture B, select A, verify A

##### Example: A message arrives during the capture

| The original chat `小明` was found in a row whose title is now | Another row | The way back |
| ---------------------------------------------------------- | ----------- | ------------ |
| `小明, 好, 昨天` | `小明, 早, 昨天` | the row found before |
| `小明, 晚餐, 3人, 7點, 昨天` | `小明, 早, 昨天` | the row found before |
| `小明, 好, 明天見, 昨天` | `小明, 早, 昨天` | the row found before |
| `小美, 好, 昨天` | `小明, 早, 昨天` | none |
| `小明二, 好, 昨天` | `小明, 早, 昨天` | none |
| no title | `小明, 早, 昨天` | none |

#### Scenario: The pressed row belongs to another name

- **WHEN** the header after the press names another chat that the pressed row can be
- **THEN** the original chat is restored, nothing is captured, and the caller is told that another chat was opened

##### Example: Another reading of the pressed row

- **GIVEN** the open chat A and the row `讀書會, 二, 好, 昨天`, which belongs to the chat `讀書會, 二`
- **WHEN** the user requests `讀書會`
- **THEN** the sequence is press the row, read the header `讀書會, 二` twice, press A, verify A, and the error is `other_chat_opened`

##### Example: What the caller is told

| Reason | `type` | The message mentions |
| ------ | ------ | -------------------- |
| `chat_ambiguous` | `target_unavailable` | renaming (`改名`) |
| `other_chat_opened` | `target_unavailable` | the read receipt (`已讀`) |

#### Scenario: A name is not unique

- **WHEN** more than one row can have the name of the open chat or the requested name, or one row can have both
- **THEN** nothing is pressed, the reason is `chat_ambiguous`, and the message says which of the three it is

##### Example: Which name is refused

| Row titles | Open chat | `chat_title` | Refused |
| ---------- | --------- | ------------ | ------- |
| `小明, 早, 昨天`, `讀書會, 好, 昨天` and `讀書會, 5人, 好, 昨天` | `小明` | `讀書會` | the requested name |
| `小明, 早, 昨天`, `小明, 5人, 好, 昨天` and `讀書會, 好, 昨天` | `小明` | `讀書會` | the name of the open chat |
| `小明, 早, 昨天`, `小明, 好, 昨天`, `讀書會, 好, 昨天` and `讀書會, 早, 昨天` | `小明` | `讀書會` | the name of the open chat |
| `讀書會, 二, 好, 昨天` | `讀書會, 二` | `讀書會` | one row for both |

##### Example: Which chat to rename

| Refused | `reason` | The message says | The message asks to rename |
| ------- | -------- | ---------------- | -------------------------- |
| the requested name | `chat_ambiguous` | `要下載的聊天室名稱不是唯一的` | `把其中一個改名` |
| the name of the open chat | `chat_ambiguous` | `目前開著的聊天室名稱不是唯一的` | `把目前開著的聊天室改名` |
| one row for both | `chat_ambiguous` | `要下載的名稱一字不差` | `把目前開著的聊天室改名` |

#### Scenario: Return to a chat of the same name

- **WHEN** the row of the open chat is taken for another chat and one other row can have the name of the open chat
- **THEN** the server switches, captures, and returns to that other chat of the same name

##### Example: The open chat's row looks like a group

- **GIVEN** the open chat `小明` in the row `小明, 晚餐, 3人, 7點, 昨天`, another chat `小明` in the row `小明, 好, 昨天`, and the row `讀書會, 早, 昨天`
- **WHEN** the user requests `讀書會`
- **THEN** the row for the way back is `小明, 好, 昨天`, and its header `小明` confirms the return; without that second row the request is refused with `chat_window_not_found`

#### Scenario: Respect manual intervention

- **WHEN** the selected conversation changes unexpectedly, the app becomes active or the original chat cannot be confirmed
- **THEN** do not force another selection or report a successful transaction

### Requirement: Read a chat name from LINE 26.7 labels

The name of the open chat SHALL be read from the elements beside the split that holds the message list and the composer. When exactly one `AXGrowArea` is among them, the label SHALL be the first `AXButton` after it that has a title; when that title belongs to a control, one of `撥號`, `其他功能`, `聊天選單`, `聊天室選單`, `Chat menu` and `Chat options`, or there is no such button or more than one `AXGrowArea`, the header SHALL give no name. Without an `AXGrowArea` the label SHALL be the only `AXStaticText` there. The text `AD` SHALL NOT be a name. A name SHALL be the label without a final `, N人`, where N is written with digits and digit-group commas; a `chat_title` SHALL be reduced the same way before it is compared.

The title of a chat list row is `<name>, <last message>, <date>`, or for a group `<name>, N人, <last message>, <date>`, and both the name and the message may hold `, `. A row title SHALL be split at `, `. When a field after the first is a member count with at least two fields after it, the row SHALL be taken for the chat named by the fields before the first such count, and for no other. When that count is part of the last message of a chat with a shorter name, this is wrong: the chat is then not found by its name, and a chat of the same name in another row is not reported as a namesake; that chat is used instead, also as the one to return to. The README SHALL say so. Otherwise a row of three or more fields can be every chat named by its first fields that leaves at least two fields, and a shorter title only the chat equal to it. When a row and its cell both have a title, both SHALL fit.

No row that can be the `chat_title` SHALL be `chat_window_not_found`. More than one SHALL be `chat_ambiguous`: the chats can have the same name. So SHALL be one row for both the requested chat and the open chat the server has to return to. These SHALL be decided before anything is pressed, for both chats. One row is accepted, and the header confirms it after the press.

A fragment stored under the title `AD` SHALL be treated as one without a title, and SHALL NOT be looked at when a capture that has a name matches the stored chat of that name. Otherwise a capture that matches such a fragment and another stored chat SHALL be `ambiguous_overlap`. It SHALL take the title of a capture that is verified against it, also when that capture adds no message.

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
- **THEN** the only row that can have that title is accepted

##### Example: Rows and the title they match

| Row titles | `chat_title` | Result |
| ---------- | ------------ | ------ |
| `讀書會, 明天見, 昨天` and `讀書會二, 好, 昨天` | `讀書會` | the first row |
| `讀書會, 5人, 明天見, 昨天` | `讀書會` | that row |
| `讀書會, 5人, 好, 明天見, 昨天` | `讀書會` | that row |
| `工作, 週會, 12人, 好, 昨天` | `工作, 週會` | that row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 昨天` | `小明` | the second row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 明天見, 昨天` | `小明` | the second row |
| `讀書會, 二, 好, 昨天` | `讀書會` or `讀書會, 二` | that row |
| `讀書會, 明天見, 昨天` and `讀書會, 5人, 好, 昨天` | `讀書會` | `chat_ambiguous` |
| `讀書會, 二, 好, 昨天` and `讀書會, 好, 昨天` | `讀書會` | `chat_ambiguous` |
| a row without a title and `小明, 小華, 3人, 好, 昨天` | `小明` | `chat_window_not_found` |
| `工作, 週會, 12人, 好, 昨天` | `工作` | `chat_window_not_found` |
| `讀書會, 二, 好, 昨天` | `讀書會, 二, 好` | `chat_window_not_found` |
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

##### Example: A capture without a name

- **GIVEN** messages 1 to 20 of one chat, of which 1 to 5 are stored as `AD` and 9 to 13 as `讀書會`
- **WHEN** a capture without a name holds messages 1 to 20
- **THEN** the error is `ambiguous_overlap`, and both chats keep their five messages
