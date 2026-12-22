## ADDED Requirements

### Requirement: The archive lock ends with the call

When a call to `archive_chat_to_markdown` ends, with a result or with an error, it SHALL hold no lock on the chat from then on, whatever child processes the server started while the call ran. A later call archiving the same chat into the same `output_dir` SHALL NOT be refused as running at the same time as a call that has returned.

#### Scenario: A child process is started while an archive runs

- **WHEN** the server starts a child process while a call archives a chat, and the call ends while the child still has a copy of the descriptor that holds the lock
- **THEN** the lock is dropped, and the next call archiving the same chat is not refused

##### Example: a child still has the lock's descriptor when the call returns

- **GIVEN** a call archiving chat 777, and a child process started during it that keeps its copy of the descriptor
- **WHEN** the call has returned its result and a second call archives chat 777 into the same `output_dir` while the child still runs
- **THEN** the second call succeeds

##### Example: the call ends with an error

- **GIVEN** the same call with a message source that fails on its first page, so it fails under the lock, and the same kind of child process
- **WHEN** the call has ended with that error while the child still runs
- **THEN** the lock on chat 777 in that `output_dir` is free
