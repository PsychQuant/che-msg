## ADDED Requirements

### Requirement: Find a chat in the LINE chat list by part of its name

The default private export mode SHALL expose the read-only tool `search_chat_list`, with a required `query` and an optional `limit` whose default is 20. The tool SHALL read the titles of the rows in the chat list of the only LINE window that shows one beside an open chat. It SHALL NOT press, select, scroll or focus anything, SHALL NOT read the message pane, and SHALL NOT ask LINE to be in the background. Other modes SHALL NOT list it.

The titles of a row SHALL be its own and that of its only child, which SHALL be an `AXCell` or, as in LINE 26.7, an `AXButton`. A row of any other shape SHALL have no title. The download SHALL find and press rows by the same rule.

A row SHALL give the name before the first `, ` of its title when the title has three or more fields separated by `, `, and the whole title otherwise. Anything after it may be the last message, also when a member count follows, so it SHALL NOT be compared or returned. When the titles of a row give different names, or an empty one, the row SHALL count as unreadable.

A name SHALL match when it contains the query. Case, full and half width, and white space SHALL NOT matter. No part of the last message or the date SHALL be compared or returned.

The result SHALL list the matching names in the order of the chat list, up to `limit`, each with `unique`, whether exactly one row with a title can be that `chat_title` by the rule of "Read a chat name from LINE 26.7 labels", and `whole_name`, which SHALL be false when more than the message and the date follow the name and the first of them is not a member count: the name may then go on, and the download has to confirm it in the header. It SHALL give the number of matches, of rows, and of rows without a readable name. `partial` SHALL be true when a row was unreadable, a match was left out, or the name of any row may go on. When nothing matches, `status` SHALL be `not_found` and the result SHALL NOT be an error; when a row was unreadable or its name may go on, a `message` SHALL say how many of each there are, that the chat may still exist, and that opening only that chat in LINE and downloading without a name works. When LINE has no chat list with 1 to 2048 rows, or finding and reading it takes more than 10 seconds, the error SHALL be `chat_list_unavailable`.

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
- **WHEN** the query is `小晴`, and `小晴🌻` is then looked up for a download
- **THEN** the search returns `小晴🌻`, and the download finds that button

##### Example: Two chats with one name

- **GIVEN** the row titles `讀書會, 好, 昨天`, `讀書會, 5人, 好, 昨天` and `讀書會二, 好, 昨天`
- **WHEN** the query is `讀書會`
- **THEN** the names are `讀書會`, `讀書會` and `讀書會二`, and only `讀書會二` is `unique`

##### Example: A message never passes for a name

| Row title | `小晴` finds | `unique` | `whole_name` | `4321` finds |
| --------- | ------------ | -------- | ------------ | ------------ |
| `小晴, 會議密碼 4321, 5人, 請保密, 昨天` | `小晴` | false | false | none |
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

- **GIVEN** an open LINE whose chat list holds `小晴🌻`
- **WHEN** `search_chat_list` is called with `小晴`
- **THEN** the returned title is accepted as the `chat_title` of `download_chat_history`, and the message of `chat_window_not_found` names `search_chat_list`

## MODIFIED Requirements

### Requirement: Keep exports independent from native access

The export server SHALL expose five read-only queries over designated exports without AX, network or native-store access. Only the default private export mode SHALL also expose the separate download_chat_history action and the read-only search_chat_list, which reads the LINE chat list. Other modes SHALL NOT read exports as a fallback.

#### Scenario: Discover and query exports

- **WHEN** an export session with an explicit source lists tools and searches one configured chat
- **THEN** only five read-only tools are listed and the result identifies the export source

##### Example: Search by text

- **GIVEN** an exported message containing 集合
- **WHEN** search_messages is called with 集合
- **THEN** get_chat_history contains the same message ID

### Requirement: Register the local che-msg plugin

The che-msg marketplace SHALL provide a che-line-mcp entry that starts a local stdio export server without initiating a download, granting permission or installing software.

#### Scenario: Discover tools through the plugin

- **WHEN** the local plugin starts with a built executable
- **THEN** the client discovers the same five read queries, the chat list search and one download action as --exports
