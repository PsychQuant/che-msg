## ADDED Requirements

### Requirement: The sync subcommand

The CLI SHALL provide a subcommand `sync` with the subcommands `run`, `install`, `uninstall` and `status`, and no others. `sync run` SHALL run the sync process of the `telegram-sync-process` capability in the foreground until it is ended by SIGTERM or SIGINT; `install`, `uninstall` and `status` manage and show it as that capability defines. None of them SHALL take a credential as an argument.

#### Scenario: Help for sync

- **WHEN** the user runs `telegram-all sync --help`
- **THEN** the help lists the four subcommands

##### Example: arguments of sync

| Arguments | Result |
| --- | --- |
| `sync run` | the sync process runs |
| `sync` | the help text |
| `sync run --api-hash x` | refused as an unknown option |
| `sync start` | refused as an unexpected argument |

## MODIFIED Requirements

### Requirement: CLI executable for personal Telegram operations

The system SHALL provide a `telegram-all` CLI executable that exposes core Telegram personal account operations via ArgumentParser subcommands. The CLI SHALL depend on `TelegramAllLib` and `swift-argument-parser`, and SHALL NOT depend on the MCP SDK.

#### Scenario: CLI displays help

- **WHEN** user runs `telegram-all --help`
- **THEN** the CLI SHALL display available subcommands and usage information

#### Scenario: CLI reads environment variables for authentication

- **WHEN** `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` environment variables are set
- **THEN** the CLI SHALL use them to initialize the TDLib client
- **WHEN** the environment variables are not set
- **THEN** every command that opens TDLib, except `sync run`, SHALL exit with an error message indicating the missing variables; `sync run` takes its API credentials as the `telegram-sync-process` capability defines

##### Example: a command without the variables

- **GIVEN** an environment without `TELEGRAM_API_ID` and `TELEGRAM_API_HASH`
- **WHEN** the user runs `telegram-all me`
- **THEN** it exits with the status 64, and standard error names both variables
