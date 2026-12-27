## ADDED Requirements

### Requirement: The server ends without running exit functions

After its MCP connection has ended and TDLib is closed, or could not be closed in the time allowed ("TDLib closes after an idle period and releases the lock"), the server SHALL flush standard output and standard error and end its process with `_exit`, so that no `atexit` function and no C++ static destructor runs. The receive thread of TDLibKit calls `td_receive` until the process is gone, also after TDLib has closed, and can be inside TDLib when an ordinary `exit` destroys the static objects it uses. The exit status SHALL be 0 when the connection ended, and 1 when the server could not start or its connection failed to open. Every answer the server sent SHALL be on standard output, whole. This does not apply to `--version`, `--help` and an unknown flag, which never open TDLib, nor to a process ended by a signal.

This race was inferred from a crash report of version 0.5.0 and from the source of TDLibKit. It was not reproduced, and how often it happened was not measured.

#### Scenario: The server ends without exit functions

- **WHEN** the server ends because its input ended or because its connection could not be opened
- **THEN** no function registered with `atexit` runs, and the exit status and the output are those of the table

##### Example: how the server ends

- **GIVEN** a library loaded into the server that registers an `atexit` function

| Standard input | Exit status | Output | The `atexit` function runs |
| -------------- | ----------- | ------ | -------------------------- |
| `initialize` (id 1), `notifications/initialized` and `tools/list` (id 2), then the end | 0 | the answers 1 and 2, whole, on standard output | no |
| closed before the server starts | 1 | a line with `Error: ` on standard error | no |
