## ADDED Requirements

### Requirement: A build outside the install directory is started and never replaced

With no chosen binary, the wrapper SHALL start the first executable file of this closed list: `~/bin/CheLineMCP`; `che-line-mcp/.build/release/CheLineMCP` of the repository the plugin lies in, only when that repository has a `.claude-plugin/marketplace.json`; `/usr/local/bin/CheLineMCP`; `~/.local/bin/CheLineMCP`; `~/Developer/che-msg/che-line-mcp/.build/release/CheLineMCP`. It SHALL replace only the one in `~/bin`.

When it starts one of the others, it SHALL first ask it for its version with `--version`, for at most 3 seconds and without the client's stdin. When the answer is `che-line-mcp x.y.z` with `DESIRED_VERSION` or a newer version, it SHALL download nothing. With any other answer, `0.6.0-dev` and none at all included, the build counts as older: the wrapper SHALL start it, download `DESIRED_VERSION` into `~/bin` in the background, and say both on stderr, so that the next start after the download uses `~/bin/CheLineMCP`. Without a usable pin it SHALL download nothing and say so on stderr.

#### Scenario: Only a build outside ~/bin exists

- **WHEN** `~/bin` has no binary and another place of the list has one of the pinned version
- **THEN** that one is started and stays unchanged

##### Example: four places

- **GIVEN** an empty `~/bin`, a usable pin and a build that reports `DESIRED_VERSION`, in turn, in `~/.local/bin`, in `~/Developer/che-msg/che-line-mcp/.build/release`, in the checkout the plugin lies in and in `/usr/local/bin`
- **WHEN** the wrapper starts
- **THEN** each start runs that build and leaves it unchanged, stderr is empty, `~/bin` stays empty, and `curl` is never called

#### Scenario: Builds in several places

- **WHEN** more than one place of the list has a build
- **THEN** the first in the list's order is started

##### Example: all four, then one fewer each time

- **GIVEN** an empty `~/bin` and a build in each of the four other places
- **WHEN** the wrapper starts four times, and the build it started is deleted each time
- **THEN** it starts the checkout's, `/usr/local/bin`'s, `~/.local/bin`'s and `~/Developer`'s, in this order

#### Scenario: The plugin lies in something other than the repository

- **WHEN** the directory two levels above the plugin has no `.claude-plugin/marketplace.json`
- **THEN** a build in it is not used

##### Example: no marketplace.json

- **GIVEN** an empty `~/bin`, no pin, and a build at `che-line-mcp/.build/release/CheLineMCP` two levels above the plugin, without a `.claude-plugin/marketplace.json` there
- **WHEN** the wrapper reads an `initialize` request with id 6
- **THEN** it answers id 6 with error -32000, exits 1, and starts nothing

#### Scenario: A build outside ~/bin is older than the pin

- **WHEN** the build that is started does not report `DESIRED_VERSION` or a newer version
- **THEN** it is started once more, and the next start uses the pinned version from `~/bin`

##### Example: 0.6.0-dev in ~/.local/bin, and four more answers

- **GIVEN** an empty `~/bin`, a usable pin and a build in `~/.local/bin` that, in turn, answers `--version` with `che-line-mcp 0.6.0-dev`, with `che-line-mcp 0.0.1`, with an empty line, with a newer version without the server's name, and not at all
- **WHEN** the wrapper starts, and starts again after the download has ended
- **THEN** the first start runs the build within 6 seconds, names it on stderr and leaves it unchanged, `~/bin/CheLineMCP` is then the asset with `DESIRED_VERSION` in its record, and the second start runs the asset with stderr empty

#### Scenario: A build outside ~/bin is as new as the pin

- **WHEN** the build reports `DESIRED_VERSION` or a newer version
- **THEN** it is started and nothing is downloaded

##### Example: the pinned version and a newer one

- **GIVEN** an empty `~/bin`, a usable pin and a build in `~/.local/bin` that reports, in turn, `DESIRED_VERSION` and the next major version
- **WHEN** the wrapper starts
- **THEN** each start runs the build, stderr is empty, `~/bin` stays empty, and `curl` is never called

#### Scenario: A build outside ~/bin is older and there is no pin

- **WHEN** the build is older and the pin is empty
- **THEN** it is started, and only stderr says that nothing is downloaded

##### Example: 0.6.0-dev without a pin

- **GIVEN** an empty `~/bin`, no pin and a build in `~/.local/bin` that reports `che-line-mcp 0.6.0-dev`
- **WHEN** the wrapper starts
- **THEN** the build is started, stderr says that the plugin has no sha256 for `DESIRED_VERSION`, `~/bin` stays empty, and `curl` is never called

---
### Requirement: Nothing is started on a macOS older than 15

Every `CheLineMCP` needs macOS 15, and no older release exists. When `sw_vers -productVersion` reports a major version below 15, the wrapper SHALL start no binary, a chosen one included, and download nothing. It SHALL exit 1 and say on stderr and in its answer to `initialize` that CheLineMCP needs macOS 15 or later and which major version the Mac has. A version that cannot be read SHALL NOT stop a start.

#### Scenario: macOS is older than 15

- **WHEN** the Mac runs macOS 14 or earlier
- **THEN** the wrapper gives the reason, and starts and downloads nothing

##### Example: macOS 14.6 and four kinds of binary

- **GIVEN** macOS 14.6.1, a usable pin and, in turn, no binary, one in `~/bin`, one named by `CHE_LINE_MCP_BINARY`, and one in the plugin's `server/`
- **WHEN** the wrapper reads an `initialize` request with id "old"
- **THEN** each start answers id "old" with error -32000 whose message says that CheLineMCP needs macOS 15 or later and this Mac has macOS 14, exits 1, starts nothing, and never calls `curl`

---
### Requirement: Something other than a file in the binary's place is named as the reason

When a download is due and `~/bin/CheLineMCP` exists but is not a file, or is a link to something that is not a file, the wrapper SHALL download nothing, SHALL NOT remove it, and SHALL say that `~/bin/CheLineMCP` is not a file: in its answer to `initialize`, with exit status 1, when there is no other binary to start, and on stderr when there is one, which it starts.

#### Scenario: ~/bin/CheLineMCP is not a file

- **WHEN** `~/bin/CheLineMCP` is a directory and no other binary exists
- **THEN** the wrapper gives that as the reason and exits 1

##### Example: a directory with a current record

- **GIVEN** a usable pin, `DESIRED_VERSION` in `~/bin/.CheLineMCP.version` and, in turn, a directory and a link to a directory at `~/bin/CheLineMCP`
- **WHEN** the wrapper reads an `initialize` request with id 14
- **THEN** each start answers id 14 with error -32000 whose message says that `~/bin/CheLineMCP` is not a file, exits 1, leaves it in place, and never calls `curl`

## MODIFIED Requirements

### Requirement: A chosen binary wins and nothing is downloaded

On macOS 15 or later, when `CHE_LINE_MCP_BINARY` is set and not empty, the wrapper SHALL start that file and no other. When it is not set and `server/CheLineMCP` inside the plugin is an executable file, the wrapper SHALL start that one. In both cases it SHALL download nothing and SHALL NOT read `lib/`. When `CHE_LINE_MCP_BINARY` is not the absolute path of an executable file, the wrapper SHALL start nothing, name the variable in its answer to `initialize`, and write the value to stderr.

#### Scenario: The user names a binary

- **WHEN** `CHE_LINE_MCP_BINARY` is the absolute path of an executable file
- **THEN** that file is started, whatever else is installed

##### Example: a packaged binary and an older one in ~/bin

- **GIVEN** a plugin with `server/CheLineMCP`, version 0.0.1 in `~/bin`, a usable pin, and `CHE_LINE_MCP_BINARY` naming a third binary whose path has a space
- **WHEN** the wrapper starts
- **THEN** the third binary is started, stderr is empty, and `curl` is never called

#### Scenario: The named binary cannot be used

- **WHEN** `CHE_LINE_MCP_BINARY` does not name an executable file by an absolute path
- **THEN** the wrapper says so and starts nothing

##### Example: four values

- **GIVEN** version 0.0.1 in `~/bin`, a usable pin and, in turn, a missing file, a file that is not executable, a directory, and a relative path to an executable
- **WHEN** the wrapper reads an `initialize` request with id "two"
- **THEN** each start answers id "two" with error -32000 whose message names `CHE_LINE_MCP_BINARY`, exits 1, writes the value to stderr, starts nothing, and never calls `curl`

#### Scenario: The plugin carries its own binary

- **WHEN** `server/CheLineMCP` inside the plugin is an executable file and `CHE_LINE_MCP_BINARY` is not set
- **THEN** it is started and nothing is downloaded

##### Example: the local package with an older binary in ~/bin

- **GIVEN** a plugin with `server/CheLineMCP`, version 0.0.1 in `~/bin` and a usable pin
- **WHEN** the wrapper starts
- **THEN** the plugin's binary is started, stderr is empty, and `curl` is never called

---
### Requirement: The wrapper answers the first request when it does not start the server

When the wrapper stops before starting the server, for a reason other than an argument it was given, it SHALL exit 1 and answer an `initialize` request with error -32000 for that request's id, with `data.docsUrl` pointing at the README section 「LINE 沒有啟動時」, and any other request with -32601 for its id. When `lib/download.sh` or `lib/startup-error.sh` is needed and cannot be read it SHALL say that the plugin is incomplete; without `lib/startup-error.sh` the answer has the id null. The request is read with `jq` 1.7 or later, `/usr/bin/jq` first and then the one on `PATH`; with neither, the wrapper SHALL give the error -32000 with the id null, whatever the request was, and the reason is on stderr as always.

#### Scenario: The first request is not initialize

- **WHEN** nothing can be started and the first request is for another method
- **THEN** the wrapper answers "method not found" for that request

##### Example: server/discover first

- **GIVEN** an empty `~/bin` and no usable pin
- **WHEN** the first line on stdin is a `server/discover` request with id 8
- **THEN** the only line on stdout is error -32601 with id 8, and the wrapper exits 1

#### Scenario: The plugin is incomplete

- **WHEN** a file of `lib/` is missing and no binary was chosen
- **THEN** the wrapper says so and starts nothing

##### Example: lib/download.sh is missing

- **GIVEN** a copy of the plugin without `lib/download.sh` and an installed binary
- **WHEN** the wrapper reads an `initialize` request with id 7
- **THEN** it answers id 7 with error -32000 whose message contains "incomplete", exits 1, and starts nothing

#### Scenario: There is no jq 1.7 or later

- **WHEN** nothing can be started and the Mac has no `jq` or an older one
- **THEN** the error has the id null

##### Example: jq 1.6 only

- **GIVEN** an empty `~/bin`, no usable pin, no `/usr/bin/jq` and a `jq` on `PATH` that reports `jq-1.6`
- **WHEN** the wrapper reads an `initialize` request with id 15
- **THEN** it answers with error -32000 and the id null, the message says that the plugin has no sha256 for `DESIRED_VERSION`, and it exits 1

## REMOVED Requirements

### Requirement: Binaries outside the install directory are used as they are

**Reason**: 舊的執行檔會一直被使用，使用者不會知道有新版。

**Migration**: 由「A build outside the install directory is started and never replaced」取代。
