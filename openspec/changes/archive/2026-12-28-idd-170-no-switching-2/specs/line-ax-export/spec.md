## MODIFIED Requirements

### Requirement: Address an open LINE window by title

The download action SHALL accept an optional `chat_title`, the exact name of a chat that is open in LINE now, in the main window or in a window of its own. Names SHALL be read and compared by the rule of "Read a chat name from LINE 26.7 labels". Without a title the server SHALL use the only open chat. It SHALL refuse ambiguity, changed windows and unsupported targets without falling back to another chat. It SHALL NOT log window titles or query previews.

A name can itself end like a member count, so a `chat_title` SHALL be reduced at most once. An open chat whose name is the whole `chat_title` SHALL be used first. When the `chat_title` ends with a member count, a chat with the name before that count SHALL be used if no chat has the whole one; beside one that has it, a second chat with the shorter name and a member count in its header SHALL make the request ambiguous. All of this SHALL be decided from one reading of each open header.

The messages SHALL be read from the chat whose name was read before them. After the read, and again right before the file is written, the server SHALL check that the window still shows this chat, or report `view_changed`, and for a request with a title that no second open window fits it, or report `chat_ambiguous`. It SHALL save nothing then.

The server SHALL NOT open or select another chat. In LINE 26.7 a press on a row of the chat list brings LINE to the front, and the chat may then show as read. The executable of the server SHALL NOT be able to perform an accessibility action, and the plain save of the command line SHALL read the open chat with the same code.

When no open chat has the requested name, also when LINE has answered that it has no window at all, the server SHALL read and save nothing and SHALL report `chat_window_not_found`. The message SHALL ask the user to open the chat in LINE, to go back to the app they came from and to call again; it SHALL say that the tool does not switch by itself, because that brings LINE to the front and can show messages as read, and that `search_chat_list` finds the exact name. When more than one open window has the name, the reason SHALL be `chat_ambiguous`, and the message SHALL ask to leave only the wanted one open. When none has it, but the name of an open chat cannot be read or cannot be a `chat_title`, the reason SHALL be `chat_title_unavailable`, and the message SHALL ask to open only the wanted chat and to download without a name. A list of windows that cannot be read SHALL stay `window_unconfirmed`, and so SHALL an empty one without a title. No message SHALL contain a chat name.

#### Scenario: Choose a window in the background

- **WHEN** a caller explicitly names an open chat
- **THEN** only that exact window is eligible and the foreground application remains unchanged

##### Example: Two open windows

- **GIVEN** open chat windows 讀書會 and 讀書會二
- **WHEN** chat_title is 讀書會
- **THEN** the first window alone is selected

#### Scenario: Reject ambiguous or changed windows

- **WHEN** the title is blank, not that of an open chat, that of several open windows, or changes during the capture
- **THEN** the request stops without using another chat, and nothing is saved

##### Example: Open chats and the answer

| Open chats | `chat_title` | Result |
| ---------- | ------------ | ------ |
| none | `讀書會` | `chat_window_not_found` |
| `小明` | `讀書會` | `chat_window_not_found` |
| `小明` and `讀書會二` | `讀書會` | `chat_window_not_found` |
| `讀書會` and `讀書會` | `讀書會` | `chat_ambiguous` |
| one whose name cannot be read | `讀書會` | `chat_title_unavailable` |
| `小明` and one whose name cannot be read | `讀書會` | `chat_title_unavailable` |
| one whose name cannot be read and `讀書會` | `讀書會, 5人` | the chat `讀書會` |

##### Example: A name that ends like a member count

| Headers of the open chats | `chat_title` | Result |
| ------------------------- | ------------ | ------ |
| `研究` and `研究, 5人, 8人` | `研究, 5人` | the second |
| `研究` and `研究, 5人, 8人` | `研究, 5人, 8人` | the second |
| `研究` and `研究, 5人, 8人` | `研究` | the first |
| `研究, 5人` and `小明` | `研究, 5人` | the first |
| `小明` and `研究, 6人` | `研究, 5人` | the second |
| `研究, 5人` and `研究, 5人, 8人` | `研究, 5人` | `chat_ambiguous` |
| `研究, 6人` and `研究, 5人, 8人` | `研究, 5人` | `chat_ambiguous` |

##### Example: LINE without a window

| The list of windows | `chat_title` | Error |
| ------------------- | ------------ | ----- |
| read, and empty | `讀書會` | `chat_window_not_found` |
| read, and empty | none | `window_unconfirmed` |
| not readable | `讀書會` or none | `window_unconfirmed` |

##### Example: What the caller is told

| Reason | `type` | The message mentions |
| ------ | ------ | -------------------- |
| `chat_window_not_found` | `target_unavailable` | `沒有開著`, `打開`, `回到原本的 App`, `不會自行切換`, `前景`, `已讀`, `search_chat_list` |
| `chat_ambiguous` | `target_unavailable` | `兩個以上開著`, `只留要下載的那一個` |
| `chat_title_unavailable` | `target_unavailable` | `有開著的聊天室讀不到名稱`, `不指定名稱` |

##### Example: A change during the capture

| Event while the open chat `小明` is read | Error | Saved |
| ---------------------------------------- | ----- | ----- |
| the user opens `讀書會` | `view_changed` | nothing |
| LINE comes to the front | `line_activated` | nothing |
| the messages have a gap | `history_gap` | nothing |
| the messages come from the chat `讀書會` | `view_changed` | nothing |
| the user opens `讀書會` after the read, or right before the file is written | `view_changed` | nothing |
| a second window with the header `小明, 5人` opens after the read, or right before the file is written, and `chat_title` is `小明` | `chat_ambiguous` | nothing |

#### Scenario: A chat that is not open

- **WHEN** the requested chat is only in the chat list, or not in LINE at all
- **THEN** the server performs no action in LINE and tells the user to open the chat

##### Example: Nothing is read or saved

- **GIVEN** the open chat `小明` and an empty library
- **WHEN** `chat_title` is `讀書會`
- **THEN** the error is `chat_window_not_found`, no message is read, and the library stays empty

##### Example: No action is possible

- **GIVEN** the built executable `CheLineMCP`
- **WHEN** its imported symbols are listed
- **THEN** `AXUIElementPerformAction` is not among them

##### Example: What the tools say about themselves

- **GIVEN** the tools of the default private export mode
- **WHEN** a client reads their descriptions
- **THEN** that of `download_chat_history` says `不會自行切換聊天室` and does not mention a return to another chat, and that of `search_chat_list` says that the user opens the chat in LINE first (`先在 LINE 裡打開`)

### Requirement: Read a chat name from LINE 26.7 labels

The name of the open chat SHALL be read from the elements beside the split that holds the message list and the composer. When exactly one `AXGrowArea` is among them, the label SHALL be the first `AXButton` after it that has a title; when that title belongs to a control, one of `撥號`, `其他功能`, `聊天選單`, `聊天室選單`, `Chat menu` and `Chat options`, or there is no such button or more than one `AXGrowArea`, the header SHALL give no name. Without an `AXGrowArea` the label SHALL be the only `AXStaticText` there. The text `AD` SHALL NOT be a name. A name SHALL be the label without a final `, N人`, where N is written with digits and digit-group commas; "Address an open LINE window by title" says when a `chat_title` is reduced the same way.

The title of a chat list row is `<name>, <last message>, <date>`, or for a group `<name>, N人, <last message>, <date>`, and both the name and the message may hold `, `. A row title SHALL be split at `, `. When a field after the first is a member count with at least two fields after it, the row SHALL be taken for the chat named by the fields before the first such count, and for no other. When that count is part of the last message of a chat with a shorter name, this is wrong: that row is then not reported as a namesake of another row with the shorter name. The README SHALL say so. Otherwise a row of three or more fields can be every chat named by its first fields that leaves at least two fields, and a shorter title only the chat equal to it, or to it without a final member count. When a row and its cell both have a title, both SHALL fit.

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

#### Scenario: Compare a name with the rows of the chat list

- **WHEN** a name is compared with the rows of the chat list
- **THEN** exactly the rows that can have that name count

##### Example: Rows and the names they can have

| Row titles | Name | Rows that can have it |
| ---------- | ---- | --------------------- |
| `讀書會, 明天見, 昨天` and `讀書會二, 好, 昨天` | `讀書會` | the first row |
| `讀書會, 5人, 明天見, 昨天` | `讀書會` | that row |
| `讀書會, 5人, 好, 明天見, 昨天` | `讀書會` | that row |
| `工作, 週會, 12人, 好, 昨天` | `工作, 週會` | that row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 昨天` | `小明` | the second row |
| `小明, 小華, 3人, 好, 昨天` and `小明, 好, 明天見, 昨天` | `小明` | the second row |
| `讀書會, 二, 好, 昨天` | `讀書會` or `讀書會, 二` | that row |
| `讀書會, 明天見, 昨天` and `讀書會, 5人, 好, 昨天` | `讀書會` | both rows |
| `讀書會, 二, 好, 昨天` and `讀書會, 好, 昨天` | `讀書會` | both rows |
| a row without a title and `小明, 小華, 3人, 好, 昨天` | `小明` | none |
| `工作, 週會, 12人, 好, 昨天` | `工作` | none |
| `讀書會, 二, 好, 昨天` | `讀書會, 二, 好` | none |
| `讀書會, 明天見, 昨天` | `讀書` | none |
| `小明, 讀書會, 昨天` | `讀書會` | none |
| `讀書會, 預覽` | `讀書會` | none |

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

### Requirement: Find a chat in the LINE chat list by part of its name

The default private export mode SHALL expose the read-only tool `search_chat_list`, with a required `query` and an optional `limit` whose default is 20. The tool SHALL read the titles of the rows in the chat list of the only LINE window that shows one beside an open chat. It SHALL NOT press, select, scroll or focus anything, SHALL NOT read the message pane, and SHALL NOT ask LINE to be in the background. Other modes SHALL NOT list it.

The titles of a row SHALL be its own and that of its only child, which SHALL be an `AXCell` or, as in LINE 26.7, an `AXButton`. A row of any other shape SHALL have no title.

LINE 26.7 replaces the button of a row while the row goes on listing the old one. When the only child no longer gives a role, the server SHALL ask the row itself which element is at the row's centre and use that one, provided that its parent is that same row. A row that LINE reports as removed SHALL be left out of every count. A row that does not answer in time SHALL count as unreadable. When only removed rows are left, the error SHALL be `chat_list_unavailable`.

A row SHALL give the name before the first `, ` of its title when the title has three or more fields separated by `, `, and the whole title otherwise. Anything after it may be the last message, also when a member count follows, so it SHALL NOT be compared or returned. When the titles of a row give different names, or an empty one, the row SHALL count as unreadable.

A name SHALL match when it contains the query. Case, full and half width, and white space SHALL NOT matter. No part of the last message or the date SHALL be compared or returned.

The result SHALL list the matching names in the order of the chat list, up to `limit`, each with `unique`, which SHALL mean only that no other row of the list can have this name by the rule of "Read a chat name from LINE 26.7 labels", without a final member count of the name, and `whole_name`, which SHALL be false when more than the message and the date follow the name and the first of them is not a member count: the name may then go on, so it need not be the whole `chat_title`. A row without any title SHALL NOT count for `unique`; one whose titles give different names SHALL count when each of them can have the name. It SHALL give the number of matches, of rows, and of rows without a readable name. `partial` SHALL be true when a row was unreadable, a match was left out, or the name of any row may go on. When nothing matches, `status` SHALL be `not_found` and the result SHALL NOT be an error; when a row was unreadable or its name may go on, a `message` SHALL say how many of each there are, that the chat may still exist, and that opening only that chat in LINE and downloading without a name works. When LINE has no chat list with 1 to 2048 rows, or finding and reading it takes more than 10 seconds, the error SHALL be `chat_list_unavailable`. The description of the tool SHALL say that the user opens a chat in LINE before it is downloaded, and SHALL NOT promise that a result lets the download open it.

#### Scenario: Search the rows of the chat list

- **WHEN** `search_chat_list` compares a query with the rows of the chat list
- **THEN** it returns the names that contain the query

##### Example: Queries and the names they find

- **GIVEN** the row titles `小晴🌻, 明天見, 昨天`, `Study Group, 5人, 小晴到了, 昨天`, `工作, 週會, 12人, 好, 昨天` and `讀書會, 小晴, 你好, 昨天`

| `query` | Names |
| ------- | ----- |
| `小晴` | `小晴🌻` |
| `study` | `Study Group` |
| `ＳＴＵＤＹgroup` | `Study Group` |
| `工作` | `工作` |
| `週會` | none |
| `你好` | none |
| `昨天` | none |

##### Example: Rows that cannot be read are counted

- **GIVEN** the row title `讀書會, 好, 昨天`, a row whose title cannot be read and a row without a cell
- **WHEN** the query is `小晴`
- **THEN** `status` is `not_found`, `row_count` is 3, `unreadable_row_count` is 2, `partial` is true, and `message` names the 2 rows

##### Example: Rows as LINE 26.7 builds them

- **GIVEN** an `AXRow` whose only child is an `AXButton` titled `小晴🌻, 好, 昨天`
- **WHEN** the query is `小晴`
- **THEN** the search returns `小晴🌻` with no unreadable row

##### Example: LINE has replaced the button of a row

- **GIVEN** a row whose only child no longer gives a role, and which has a button titled `小晴🌻, 好, 昨天` at its centre
- **WHEN** the query is `小晴`
- **THEN** the search returns `小晴🌻` with no unreadable row

##### Example: Rows that LINE has removed

- **GIVEN** the row title `讀書會, 好, 昨天` between two rows that LINE reports as removed
- **WHEN** the query is `小晴`
- **THEN** `row_count` is 1, `unreadable_row_count` is 0 and `partial` is false

##### Example: Two chats with one name

- **GIVEN** the row titles `讀書會, 好, 昨天`, `讀書會, 5人, 好, 昨天` and `讀書會二, 好, 昨天`
- **WHEN** the query is `讀書會`
- **THEN** the names are `讀書會`, `讀書會` and `讀書會二`, and only `讀書會二` is `unique`

##### Example: Only other rows make a name not unique

| Row titles | `unique` of each `小晴` found |
| ---------- | ----------------------------- |
| `小晴, 晚餐, 3人, 7點, 昨天` | true |
| `小晴, 晚餐, 3人, 7點, 昨天` and `小晴, 好, 昨天` | false, true |
| `小晴, 5人` and `小晴, 5人` | false, false |
| `小晴, 5人` and `小晴, 好, 昨天` | false, false |

##### Example: Unreadable rows and a name's uniqueness

| The row beside `讀書會, 二` | `unreadable_row_count` | `unique` of `讀書會, 二` |
| --------------------------- | ---------------------- | ------------------------ |
| its own title is `讀書會, 二, 好, 昨天`, that of its cell `讀書會, 二` | 1 | false |
| no title | 1 | true |

##### Example: A message never passes for a name

| Row title | `小晴` finds | `unique` | `whole_name` | `4321` finds |
| --------- | ------------ | -------- | ------------ | ------------ |
| `小晴, 會議密碼 4321, 5人, 請保密, 昨天` | `小晴` | true | false | none |
| `小晴, 會議密碼 4321, 請保密, 昨天` | `小晴` | true | false | none |
| `小晴, 會議密碼 4321, 昨天` | `小晴` | true | true | none |
| `小晴, 5人, 會議密碼 4321, 昨天` | `小晴` | true | true | none |

##### Example: More matches than the limit

- **GIVEN** the row titles `讀書會一, 好, 昨天`, `讀書會二, 好, 昨天` and `讀書會三, 好, 昨天`
- **WHEN** the query is `讀書會` and the limit is 2
- **THEN** two names are returned, `match_count` is 3 and `partial` is true

#### Scenario: Offer the search only where a download is possible

- **WHEN** a client lists the tools of each export mode
- **THEN** only the default private export mode has `search_chat_list`, marked read-only

##### Example: A caller that has only part of the name

- **GIVEN** a LINE in which the user has opened the chat `小晴🌻`
- **WHEN** `search_chat_list` is called with `小晴`
- **THEN** the returned title is accepted as the `chat_title` of `download_chat_history`, and the message of `chat_window_not_found` names `search_chat_list`
