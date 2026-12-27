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

### Requirement: The release carries the command-line tool

A release of the binaries SHALL carry `telegram-all` next to the MCP servers: a universal binary, signed and notarized under the same rules as they are, and a file `telegram-all.sha256` with its SHA-256. It SHALL come from the same build of the package as `CheTelegramAllMCP`, so that both have the same TDLib. A build whose `telegram-all` does not start SHALL be refused before anything is signed, and again after it is signed. `telegram-all` SHALL be in no `.mcpb` bundle.

#### Scenario: The files of a release

- **WHEN** a release is built
- **THEN** the release directory holds `telegram-all` and its SHA-256 file

##### Example: the twelve files

- **GIVEN** a commit with the four binaries of three packages, two of which have an `mcpb` directory
- **WHEN** the release is built in full
- **THEN** its directory holds exactly the binaries `CheTelegramAllMCP`, `telegram-all`, `CheTelegramBotMCP` and `CheSlackMCP`, the bundles `che-telegram-all-mcp.mcpb` and `che-telegram-bot-mcp.mcpb`, and a `.sha256` file for each of the six, and four notarizations were asked for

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
