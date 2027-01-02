# Changelog

## [Unreleased]

### Fixed
- The saved messages stay usable after the Mac changes its time zone. Before, every `--exports` tool answered `invalid_journal`, and `--background` answered `source_changed`, until the old time zone was set again ([#227](https://github.com/PsychQuant/che-msg/issues/227)). Saved times are now converted to the Mac's time zone before they are compared with LINE. A running server also notices the change. A text export that LINE has not confirmed yet is still read in the Mac's current time zone.

### Added
- Messages with `displayed_time` also have `displayed_timezone`, the Mac's time zone when LINE displayed that time ([#227](https://github.com/PsychQuant/che-msg/issues/227)).

### Changed
- A `next_cursor` from before a change of time zone answers `source_changed` ([#227](https://github.com/PsychQuant/che-msg/issues/227)).
- Once messages or confirmed exports from two time zones are stored, the file with the additions has `schema` 2. Version 0.13.0 and earlier refuse it as `invalid_journal` ([#227](https://github.com/PsychQuant/che-msg/issues/227)).

## [0.13.0] - 2026-12-31

### Changed
- Reports the shared release version `0.13.0`; the LINE server itself is unchanged.

## [0.12.0] - 2026-12-30

The first signed release. The server ships as `CheLineMCP` with the che-msg release v0.12.0 and shares its version number ([#207](https://github.com/PsychQuant/che-msg/issues/207)). Before, it had to be built from source and reported `0.6.0-dev`.

### Added
- MCP server `CheLineMCP` for LINE on the Mac. It reads LINE chats that were saved as text files, and it sends nothing.
- With `--exports`: `get_chats`, `search_chats`, `get_chat`, `get_chat_history` and `search_messages` read the saved chats.
- With `--exports`: `search_chat_list` finds a chat by a part of its name in LINE's own chat list, without opening it.
- With `--exports`: `download_chat_history` saves the messages LINE has loaded for a chat that is already open. It does not switch chats or scroll, so the result is a part of the history and says so (`complete_history` is false).
- `--exports --read-only` and `--exports <path>` only read saved chats.
- `--background` reads one saved chat together with the updates `line-background` recorded for it.
- With no argument the server offers only `get_local_status`, which says whether LINE's own database can be read on this Mac.
- `--setup` asks for the Accessibility permission that `search_chat_list` and `download_chat_history` need; `--check-accessibility` shows whether it is there.
- `CheLineMCP --version` prints `che-line-mcp X` and exits before the server starts. The release build checks this line before and after signing.

### Distribution
- `CheLineMCP` is a universal binary (arm64 and x86_64) for macOS 15 or later, signed with Developer ID and notarized, with a `.sha256` file. There is no `.mcpb` bundle. See [RELEASING.md](../RELEASING.md).
- `line-capture` and `line-background` are not in the release; build them from source.
