## ADDED Requirements

### Requirement: A dump leaves out messages that were not sent

A Markdown dump, whether from `dump_chat_to_markdown`, in TDLib mode or from the local cache, or from `telegram-all history --dump-markdown`, SHALL NOT write a message that carries `sending_state` as "Messages that were not sent are marked" defines it. The metadata line of the file, `message_count` and `senders` SHALL be those of the messages written. A message that is left out SHALL still count toward `max_messages`, which limits the messages read. The description of `dump_chat_to_markdown` SHALL say that such messages are left out.

#### Scenario: Unsent messages in the dumped range

- **WHEN** the dumped range holds a message that is still being sent and one whose sending failed
- **THEN** the file holds neither of them

##### Example: what a dump leaves out

- **GIVEN** message 9100, which was sent, 9200, still being sent, and 9201, which failed
- **WHEN** the chat is dumped
- **THEN** the file holds the text of 9100 alone, its metadata line says `訊息數：1`, and the summary has `message_count` 1 and `unsent_messages_skipped` 2

#### Scenario: Failed message in a dump from the local cache

- **WHEN** another process holds TDLib and the cache stores a message as failed
- **THEN** the dump from the local cache leaves it out and counts it

##### Example: a cached failed message

- **GIVEN** a chat whose cache holds one message that was sent and one stored as failed
- **WHEN** the chat is dumped from the local cache
- **THEN** the file holds only the sent one, and the summary has `message_count` 1 and `unsent_messages_skipped` 1

## MODIFIED Requirements

### Requirement: `dump_chat_to_markdown` MCP tool

The `che-telegram-all-mcp` server SHALL register a new MCP tool named `dump_chat_to_markdown`. The tool schema MUST declare the following parameters:

- `chat_id` (integer, required): the Telegram chat identifier.
- `output_path` (string, required): absolute filesystem path where the Markdown file SHALL be written.
- `max_messages` (integer, optional): upper bound on messages to fetch.
- `since_date` (string, optional): ISO date `YYYY-MM-DD`, lower bound inclusive.
- `until_date` (string, optional): ISO date `YYYY-MM-DD`, upper bound inclusive.
- `self_label` (string, optional): label to use for outgoing messages; default `"我"`.

The tool SHALL NOT return the Markdown content in the response body. The response body SHALL be a JSON object containing `path`, `message_count`, `date_range`, and `senders` fields, plus an optional `warning` field and, when messages were left out because they had not reached Telegram, their number in `unsent_messages_skipped`.

#### Scenario: Successful dump

- **WHEN** an MCP client invokes `dump_chat_to_markdown(chat_id: 123456789, output_path: "/tmp/chat.md", max_messages: 1000, since_date: "2026-04-01")`
- **THEN** the server writes a Markdown file to `/tmp/chat.md`
- **AND** returns a JSON object with `path: "/tmp/chat.md"`, numeric `message_count`, a `date_range` object, and a `senders` array

#### Scenario: Missing required parameter

- **WHEN** an MCP client invokes `dump_chat_to_markdown(chat_id: 123)` without `output_path`
- **THEN** the server returns an error result indicating that `output_path` is required
- **AND** no file is created

#### Scenario: Dump summary after unsent messages were left out

- **WHEN** a dump leaves out messages that had not reached Telegram
- **THEN** the JSON object says how many, and `message_count` counts only the messages written

##### Example: the count in the summary

| Messages in the dumped range | `message_count` | `unsent_messages_skipped` |
| ---------------------------- | --------------- | ------------------------- |
| one sent | 1 | absent |
| one sent, one failed | 1 | 1 |
| one sent, one failed, one still being sent | 1 | 2 |
