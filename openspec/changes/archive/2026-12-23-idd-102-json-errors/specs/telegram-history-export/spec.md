## ADDED Requirements

### Requirement: A dump stops when the messages cannot be read

When the history that a dump asks for is not a JSON list of messages, `dump_chat_to_markdown` SHALL fail with an error that says so, and SHALL NOT write or change the output file. It SHALL NOT report a dump of zero messages. An empty list is a chat without messages in the range, and SHALL still be written.

#### Scenario: History that is not a list of messages

- **WHEN** the history answer is not a JSON list of messages
- **THEN** the dump fails and the output file is not written

##### Example: an object instead of a list

| History answer | Result |
| -------------- | ------ |
| `{}` | the error `The chat history could not be read as a list of messages; nothing was written.`, and no file |
| `[]` | a file, and a summary with `"message_count":0` |
