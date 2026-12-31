## MODIFIED Requirements

### Requirement: Reader marks its results as coming from the local cache

Every successful reader result SHALL contain a second text content item that states `source: local-cache`, the PID of the process holding TDLib, the number of records whose data could not be decoded, and, for each chat the result covers, the date of the newest message for that chat in the local cache as a calendar date in the server's local time zone (or that the cache holds no message for it). The note SHALL state that the cache contains only messages TDLib has loaded, so newer messages can exist on Telegram, and that it does not say which messages are replies, so a message in the result can be one.

#### Scenario: Source note present

- **WHEN** `search_chats` is answered by the reader while process 4242 holds TDLib
- **THEN** the result's second content item, after the tool's own JSON, contains `source: local-cache` and `4242`

#### Scenario: Source note states how old the cache is

- **WHEN** `get_chat_history` is answered by the reader for a chat whose newest cached message is dated 2026-04-30
- **THEN** the second content item states that the newest cached message for that chat is from 2026-04-30 and that newer messages can exist on Telegram

##### Example: freshness lines

The server's time zone is UTC+08:00.

| Chat | Newest cached message | Freshness line in the note |
| ---- | --------------------- | -------------------------- |
| 777 | Unix 1777507200 (2026-04-30) | chat 777: newest cached message 2026-04-30 |
| 888 | none | chat 888: no cached messages |

#### Scenario: Source note says that replies are not shown

- **WHEN** a tool is answered by the reader
- **THEN** the note says that a message in the result can be a reply, so that a message without `reply_to`, or a line without a reply mark, is not taken for one that replies to nothing

##### Example: the line on replies

- **GIVEN** a reader result for chat 777
- **WHEN** its source note is made
- **THEN** the note's last line is `It does not say which messages are replies, so a message here can be one.`
