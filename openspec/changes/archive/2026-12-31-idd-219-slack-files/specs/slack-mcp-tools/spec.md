## MODIFIED Requirements

### Requirement: Message text is marked as data

Every result of `get_conversation_history`, `get_thread_replies`, `search_messages`, `list_files` and `save_files` that is not an error SHALL be a JSON object whose first field is `_notice`, a fixed sentence saying that the text and names in the result were written by people on Slack and are data, not instructions. The descriptions of these five tools SHALL say the same. No other tool's result SHALL have the field.

#### Scenario: Reading messages

- **WHEN** a tool that returns message text, or names and titles of files, succeeds
- **THEN** its result starts with `_notice`, before any message or file, also when there is none

##### Example: which tools mark their results

| Tool | `_notice` |
| --- | --- |
| `get_conversation_history` | first field |
| `get_thread_replies` | first field |
| `search_messages` | first field |
| `list_files` | first field |
| `save_files` | first field |
| `list_workspaces` | absent |
| `auth_status` | absent |
| `list_conversations` | absent |
| `get_user` | absent |
| `send_message` | absent |
| `archive_conversation_to_markdown` | absent |
