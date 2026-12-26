## MODIFIED Requirements

### Requirement: CLI send attaches files

`telegram-all send` SHALL accept a repeatable `--file <path>` option. With one or more `--file`, the command SHALL send those files from the user's own account under the rules of the `telegram-file-sending` capability (path checks, groups of at most ten, caption on the first file, waiting for results) and print the same JSON report as the MCP tools; the text argument SHALL become optional and, when given, SHALL be the caption. `--photo` SHALL send the files as `send_photo` does; without it they SHALL be sent as `send_document` does. `--no-compress` SHALL be accepted only with `--photo` and SHALL send the images as files. `--timeout <seconds>` SHALL set the wait, 1 to 1800; when it is omitted the wait SHALL be 300 seconds with `--file` and 60 seconds without. Without `--file`, the text argument SHALL stay required and the command SHALL send a text message and wait for its send result as `send_message` does: it SHALL print the message JSON with `status` when the message is sent or unconfirmed, and SHALL exit with a non-zero status and TDLib's error when the send fails or the message is deleted before it is sent. After an unconfirmed result the command SHALL say on standard error that it has exited, that the message may not have been sent, and that the chat is to be checked before sending again; standard output SHALL hold only the message JSON. When standard error cannot be written, the command SHALL lose only that notice: it SHALL NOT end by an exception or a signal for it, and its exit status SHALL be the one it has when the notice is written, because the message was accepted.

#### Scenario: Send two files with a caption

- **WHEN** user runs `telegram-all send <chat_id> "報告" --file /tmp/a.pdf --file /tmp/b.pdf`
- **THEN** the CLI SHALL send both files as documents with "報告" on the first, and print the per-file JSON report

##### Example: send parses repeated file options

| Arguments | Parsed |
| --------- | ------ |
| `42 報告 --file /tmp/a.pdf --file /tmp/b.pdf` | chat 42, caption "報告", files `[/tmp/a.pdf, /tmp/b.pdf]`, as documents |
| `42 --file /tmp/p.png --photo --no-compress` | chat 42, no caption, files `[/tmp/p.png]`, as photos, compress false |
| `42 hello` | chat 42, text "hello", no files (text message) |

#### Scenario: Text is required without files

- **WHEN** user runs `telegram-all send <chat_id>` with neither text nor `--file`
- **THEN** the CLI SHALL fail with a usage error and send nothing

##### Example: send without text or files is a usage error

| Arguments | Result |
| --------- | ------ |
| `42` | usage error, nothing sent |
| `42 --file /tmp/a.pdf --no-compress` | usage error (`--no-compress` needs `--photo`), nothing sent |

#### Scenario: The wait depends on whether files are sent

- **WHEN** user runs `telegram-all send` without `--timeout`
- **THEN** the CLI SHALL wait at most 60 seconds for a text message and at most 300 seconds for files

##### Example: send resolves the default timeout

| Arguments | Wait |
| --------- | ---- |
| `42 hello` | 60 |
| `42 --file /tmp/a.pdf` | 300 |
| `42 hello --timeout 5` | 5 |
| `42 --file /tmp/a.pdf --timeout 900` | 900 |

#### Scenario: The notice of an unconfirmed message cannot be written

- **WHEN** a text message is unconfirmed and standard error cannot be written
- **THEN** the CLI SHALL end as it does when the notice is written, without the notice

##### Example: send keeps its exit status when standard error cannot be written

| Standard error | Result |
| -------------- | ------ |
| open for writing | the notice is written |
| open for reading only (`2</dev/null`) | no notice, no exception |
| a pipe whose reader has closed it | no notice, no exception, no signal |
