# Changelog

## [Unreleased]

## [0.13.0] - 2026-12-31

### Changed
- Reports the shared release version `0.13.0`; the bot itself is unchanged.

## [0.12.0] - 2026-12-30

### Changed
- Reports the shared release version `0.12.0`; the bot itself is unchanged.

## [0.11.0] - 2026-12-26

### Fixed
- A value JSON cannot hold (NaN, infinity, a type such as `Date`) passed to `TelegramBotAPI` is an error the caller can catch; it used to end the process ([#147](https://github.com/PsychQuant/che-msg/issues/147)). The error names the method and says the request was not sent. No MCP tool or `telegram-bot` command was found that could pass such a value. `TelegramError` has two new cases, `requestNotJSON(method:)` and `answerNotJSON`; a `switch` over it without a `default` needs them.
- `send_location` accepts whole-number coordinates (`25`, `25.0`); it answered `latitude and longitude are required` for them ([#148](https://github.com/PsychQuant/che-msg/issues/148)).

### Added
- MCP 2026-07-28, next to the older versions.

### Changed
- An idle server no longer wakes up. It used to look for input every 10 ms, once for each open client session.
- swift-sdk 1.x through [che-mcp-kit-swift](https://github.com/PsychQuant/che-mcp-kit-swift), and Swift 6 language mode. Building needs Swift 6.2.3.

## [0.10.0] - 2026-12-14

### Changed
- **Behavior change:** the binary runs on macOS 26 or later; the deployment target was macOS 13 ([#91](https://github.com/PsychQuant/che-msg/issues/91)). With a target below macOS 26, Xcode 26 and later link `@rpath/libswiftCompatibilitySpan.dylib` into the binary (swift-collections' `RigidDeque` uses `OutputSpan`); macOS 26 has that library built in, and the release does not ship it. The `v0.8.0` and `v0.9.0` binaries declare macOS 13 but load it, so on macOS 13–15 they most likely do not start unless Xcode 26 or later is installed (not tested on those systems); the stated minimum is now the one the binary has.

### Distribution
- The release build builds and checks all three binaries (`CheTelegramAllMCP`, `CheTelegramBotMCP`, `CheSlackMCP`) before it signs any, so a bad build of one is never sent to Apple. Besides the `--version` of telegram-all and `CheSlackMCP`, it lists each binary's load commands with `otool` and refuses one that needs, at launch, a library without a system library path (a load other than a weak one, of a path not under `/usr/lib/` or `/System/Library/`, with a `..` component, or of a Swift back-deployment library such as `/usr/lib/swift/libswiftCompatibility*`), naming the library, the load command and the architecture; `@rpath/libswiftCompatibilitySpan.dylib`, which the macOS 13 builds loaded, is one ([#91](https://github.com/PsychQuant/che-msg/issues/91)).

## [0.9.0] - 2026-11-01

### Changed
- The README's installation section recommends the plugin, and for a server run on its own reads `TELEGRAM_BOT_TOKEN` from the Keychain at launch (a `claude mcp add … /bin/sh -c` example); it says that a token in the environment is readable by other processes of the same user and that a token in `~/.claude.json` or the Claude Desktop config sits there in plain text ([#97](https://github.com/PsychQuant/che-msg/issues/97)).

### Distribution
- Starting with this release, the binary is signed with a Developer ID and notarized by Apple, and every release asset comes with a `.sha256` file holding its SHA-256 hash ([#40](https://github.com/PsychQuant/che-msg/issues/40)). The releases are built by `make release-signed` ([RELEASING.md](../RELEASING.md)). Releases up to `v0.8.0` stay as they were: ad-hoc signed, without `.sha256` files.
- `Package.resolved` is tracked, and the release build uses exactly the dependency versions it records (`--force-resolved-versions`), so a tag reproduces its binaries' dependencies ([#92](https://github.com/PsychQuant/che-msg/issues/92)). They are the versions the maintainer's checkout has resolved since 2026-04-12 (swift-sdk 0.12.0, swift-argument-parser 1.7.1), so most likely the ones the releases from then to `v0.8.0` were built with; a fresh clone used to resolve newer ones.
- The release build stays tied to the commit it prints until its files are written ([#94](https://github.com/PsychQuant/che-msg/issues/94)): the `.mcpb` bundles are packed from that commit, and `.build/dist/vX/` appears only if HEAD is still that commit and the tree still clean at the end. It also refuses a symlink tracked anywhere in a package and an untracked or ignored file in a package's `Sources` or `Package*.swift`, and runs the signed telegram-all binary once (`--version`).

## [0.8.0] - 2026-10-14

### Changed
- Reports the shared release version `0.8.0`; the bot itself is unchanged (this release adds telegram-all's archive tools).

## [0.7.0] - 2026-10-10

The bot has no sections between `[0.1.0]` and this one: it was published in the repo's shared releases up to `v0.6.0` while still reporting `0.1.0`. From this release on it uses the shared version number.

### Fixed
- The mcpb manifest and the version the MCP server reports said `0.1.0`, although the bot ships in the repo's shared releases (latest `v0.6.0`). Both now say the release version (`0.7.0`); the bot itself is unchanged.

## [0.1.0] - 2026-02-07

### Added
- Initial release
- Bot info: `get_me`
- Messages: `send_message`, `forward_message`, `copy_message`, `edit_message_text`, `delete_message`
- Updates: `get_updates`
- Chat management: `get_chat`, `get_chat_member_count`, `get_chat_member`, `get_chat_administrators`
- Member management: `ban_chat_member`, `unban_chat_member`, `restrict_chat_member`, `promote_chat_member`
- Pin/unpin: `pin_chat_message`, `unpin_chat_message`, `unpin_all_chat_messages`
- Media: `send_photo`, `send_document`, `send_video`, `send_audio`, `send_location`, `send_poll`, `send_sticker`
- Bot commands: `set_my_commands`, `get_my_commands`, `delete_my_commands`
- Chat settings: `set_chat_title`, `set_chat_description`, `leave_chat`
