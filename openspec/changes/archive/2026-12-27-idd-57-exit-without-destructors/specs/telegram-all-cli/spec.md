## ADDED Requirements

### Requirement: A command ends without running exit functions

A `telegram-all` command SHALL flush standard output and standard error and end its process with `_exit`, so that no `atexit` function and no C++ static destructor runs while TDLibKit's receive thread is inside TDLib, for the reason given for the server in `telegram-tdlib-lifecycle` ("The server ends without running exit functions"). This applies to every command, whether or not it opened TDLib. The text it prints, the stream it prints it on, and its exit status SHALL be those of swift-argument-parser: 0 for success and for help, which goes to standard output; 64 for a usage error; the status of the error otherwise, 1 when it names none; error text goes to standard error.

#### Scenario: A command ends without exit functions

- **WHEN** a `telegram-all` command ends, with or without an error
- **THEN** no function registered with `atexit` runs, and everything it printed is written

##### Example: how a command ends

- **GIVEN** a library loaded into `telegram-all` that registers an `atexit` function, no Telegram variable in the environment, and standard output that is a file

| Arguments | Exit status | Output | The `atexit` function runs |
| --------- | ----------- | ------ | -------------------------- |
| `--help` | 0 | the whole help text on standard output, nothing on standard error | no |
| `history` | 64 | `Missing expected argument '<chat-id>'` on standard error | no |
| `me` | 64 | `environment variables not set` on standard error | no |
| `auth-status` | 1 | `TELEGRAM_API_ID / TELEGRAM_API_HASH not set` on standard error | no |
