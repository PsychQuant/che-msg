## ADDED Requirements

### Requirement: CLI send attaches files

`telegram-all send` SHALL accept a repeatable `--file <path>` option. With one or more `--file`, the command SHALL send those files from the user's own account under the rules of the `telegram-file-sending` capability (path checks, groups of at most ten, caption on the first file, waiting for results) and print the same JSON report as the MCP tools; the text argument SHALL become optional and, when given, SHALL be the caption. `--photo` SHALL send the files as `send_photo` does; without it they SHALL be sent as `send_document` does. `--no-compress` SHALL be accepted only with `--photo` and SHALL send the images as files. `--timeout <seconds>` SHALL set the wait, 1 to 1800, default 300. Without `--file`, the text argument SHALL stay required and the command SHALL send a text message as before.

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
