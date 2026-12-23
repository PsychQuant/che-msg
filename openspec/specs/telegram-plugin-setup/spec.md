# telegram-plugin-setup Specification

## Purpose

TBD - created by archiving change 'idd-169-switch-off-a-server'. Update Purpose after archive.

## Requirements

### Requirement: The advice for switching one server off names a way that works

The che-telegram-mcp plugin brings two MCP servers, `telegram-all` and `telegram-bot`. Its README, the message of its SessionStart hook and its `telegram-messaging` skill SHALL tell a user of only one of them to switch the other off in one of two ways: with `deniedMcpServers` in the user's `~/.claude/settings.json`, for every project, or in the `/mcp` panel, for the current project. Each `deniedMcpServers` example SHALL give the server's full name, `plugin:<plugin name>:<server name>`, because Claude Code ignores the short name. None of them SHALL recommend `disabledMcpjsonServers`, which has no effect on the servers of a plugin. The README's steps for using only the bot SHALL set `deniedMcpServers` before the plugin is installed, so that `telegram-all` never starts and its binary is not downloaded.

#### Scenario: Advice for switching a server off

- **WHEN** a user reads how to switch off one of the two servers
- **THEN** the example names that server in full, as the plugin defines it

##### Example: names that the plugin defines

| Place | Name |
| ----- | ---- |
| README, personal account only | `plugin:che-telegram-mcp:telegram-bot` |
| README, bot only | `plugin:che-telegram-mcp:telegram-all` |
| SessionStart message | `plugin:che-telegram-mcp:telegram-bot` |

#### Scenario: Bot only

- **WHEN** a user follows the README's steps for using only the bot
- **THEN** `telegram-all` is denied before the plugin is installed

No executable check: that Claude Code does not start a denied server was tried by hand on Claude Code 2.1.357 and is not a property of this repository; the order of the steps is checked by the test.
