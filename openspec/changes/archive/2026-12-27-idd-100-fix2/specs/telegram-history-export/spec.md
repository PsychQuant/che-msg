## MODIFIED Requirements

### Requirement: `get_chat_history` MCP tool supports filtering and auto-pagination

The `get_chat_history` MCP tool SHALL expose ten parameters: `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format`, `utc_offset`, `since_last_read`, `allow_gap`. Only `chat_id` is required; all others are optional. `format` and `utc_offset` select the output format defined by "`get_chat_history` line format"; they SHALL NOT change which messages are returned. `since_last_read` and `allow_gap` are defined by the `telegram-chat-cache` capability; when `since_last_read` is absent or false, the tool SHALL behave as this requirement describes.

When `from_message_id` is 0 (latest) and `max_messages` is not specified, the tool SHALL default `max_messages` to `limit` to trigger bulk pagination, working around TDLib's partial first-page behavior. When `from_message_id` is non-zero, the tool SHALL perform a single TDLib call (backward-compatible manual pagination).

> **History**: Prior to #3/#4, this tool was a thin wrapper with exactly three parameters. The constraint was relaxed to fix the first-page bug (#3) and expose TDLibClient's existing date filtering and pagination capabilities (#4). #100 added `format` and `utc_offset` for a shorter result, and later `since_last_read` for only the messages that are new, with `allow_gap` for a backlog larger than one call reads.

#### Scenario: Schema with ten properties

- **WHEN** an MCP client requests the tool list
- **THEN** the `get_chat_history` tool entry lists `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format`, `utc_offset`, `since_last_read`, `allow_gap` as properties
- **AND** only `chat_id` is required

##### Example: the ten properties

- **GIVEN** the tool list the server defines
- **WHEN** the `get_chat_history` entry is read
- **THEN** its properties are exactly `chat_id`, `limit`, `from_message_id`, `since_date`, `until_date`, `max_messages`, `format`, `utc_offset`, `since_last_read` and `allow_gap`, and its required list is exactly `chat_id`

#### Scenario: Auto-pagination for latest messages

- **WHEN** an MCP client invokes `get_chat_history(chat_id: 123, limit: 50)` (from_message_id defaults to 0)
- **THEN** the server uses bulk pagination (maxMessages=50) to ensure up to 50 messages are returned
- **AND** returns the message JSON array

#### Scenario: Manual pagination unchanged

- **WHEN** an MCP client invokes `get_chat_history(chat_id: 123, limit: 50, from_message_id: 999)`
- **THEN** the server performs one TDLib call
- **AND** returns the raw message JSON array without auto-pagination
