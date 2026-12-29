# line-plugin-install Specification

## Purpose

How the che-line-mcp plugin's wrapper chooses the `CheLineMCP` binary, installs the released one in `~/bin` and starts it. It exists so that a plugin installed from the marketplace works without a build, that no downloaded file runs that is not the binary the release build produced, and that a slow, killed or concurrent download never blocks a start.

### Fixtures

The Examples run the wrapper with a private HOME and a fake `curl`. "The asset" is the file that `curl` serves for `releases/download/v<DESIRED_VERSION>/CheLineMCP`; "the pin" is the wrapper's `SHA256_PIN` together with `SHA256_PIN_VERSION`. "The staging directory" is `~/bin/.che-line-mcp-download`. "The answer" to a request is the JSON-RPC line on stdout.

## Requirements

### Requirement: The server is started with exports only

The wrapper SHALL start the server with `--exports` as its only argument, and with the client's stdin, stdout and environment unchanged. It SHALL refuse every argument it is given: it exits 64, says so on stderr, writes nothing to stdout and starts nothing. It SHALL NOT open LINE and SHALL NOT ask for a macOS permission; the user asks for it by running `CheLineMCP --setup`.

#### Scenario: Arguments are given

- **WHEN** the wrapper is started with an argument
- **THEN** it exits 64 and starts nothing

##### Example: --setup

- **GIVEN** an installed binary and, in turn, the arguments `--setup`, `--exports` and an empty string
- **WHEN** the wrapper starts
- **THEN** each start exits 64, stdout is empty, stderr says that the wrapper takes no arguments, and no binary is started

---
### Requirement: A chosen binary wins and nothing is downloaded

When `CHE_LINE_MCP_BINARY` is set and not empty, the wrapper SHALL start that file and no other. When it is not set and `server/CheLineMCP` inside the plugin is an executable file, the wrapper SHALL start that one. In both cases it SHALL download nothing and SHALL NOT read `lib/`. When `CHE_LINE_MCP_BINARY` is not the absolute path of an executable file, the wrapper SHALL start nothing, name the variable in its answer to `initialize`, and write the value to stderr.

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
### Requirement: Binaries outside the install directory are used as they are

With no chosen binary, the wrapper SHALL start the first executable file of this closed list: `~/bin/CheLineMCP`; `che-line-mcp/.build/release/CheLineMCP` of the repository the plugin lies in, only when that repository has a `.claude-plugin/marketplace.json`; `/usr/local/bin/CheLineMCP`; `~/.local/bin/CheLineMCP`; `~/Developer/che-msg/che-line-mcp/.build/release/CheLineMCP`. It SHALL replace only the one in `~/bin`. When it starts one of the others it SHALL download nothing.

#### Scenario: Only a build outside ~/bin exists

- **WHEN** `~/bin` has no binary and another place of the list has one
- **THEN** that one is started and stays unchanged

##### Example: three places

- **GIVEN** an empty `~/bin`, a usable pin and a build, in turn, in `~/.local/bin`, in `~/Developer/che-msg/che-line-mcp/.build/release` and in the checkout the plugin lies in
- **WHEN** the wrapper starts
- **THEN** each start runs that build and leaves it unchanged, `~/bin` stays empty, and `curl` is never called

---
### Requirement: Only an asset that matches the pinned sha256 is installed

The wrapper SHALL carry, next to `DESIRED_VERSION`, the sha256 of that version's release asset (`SHA256_PIN`) and the version it was taken from (`SHA256_PIN_VERSION`). It SHALL download only `releases/download/v<DESIRED_VERSION>/CheLineMCP`, SHALL NOT ask the GitHub API or `releases/latest`, and SHALL install the file only when its sha256 equals the pin. A file that does not match SHALL be removed, and an installed binary and its version record SHALL stay unchanged. Without a pin of 64 lowercase hex digits for `DESIRED_VERSION` it SHALL download nothing and SHALL say so; both pin values are empty until a release carries the asset.

#### Scenario: The asset matches the pin

- **WHEN** no binary is installed and the asset's sha256 equals the pin
- **THEN** the asset is installed, its version is recorded, and it is started

##### Example: a matching asset

- **GIVEN** an empty `~/bin` and a pin equal to the asset's sha256
- **WHEN** the wrapper starts
- **THEN** `~/bin/CheLineMCP` is byte-identical to the asset, `~/bin/.CheLineMCP.version` holds `DESIRED_VERSION`, and the only URL requested is the asset's

#### Scenario: The asset does not match the pin

- **WHEN** the downloaded file's sha256 differs from the pin
- **THEN** it is removed and not installed

##### Example: other bytes and nothing installed

- **GIVEN** an empty `~/bin` and an asset with one line more than the pinned file
- **WHEN** the wrapper starts and reads an `initialize` request with id 31
- **THEN** it answers id 31 with error -32000 whose message says the file does not match its sha256, exits 1, and leaves no binary, no version record and no partial file

##### Example: other bytes and an older binary installed

- **GIVEN** version 0.0.1 installed and an asset with one line more than the pinned file
- **WHEN** the wrapper starts
- **THEN** the 0.0.1 binary is started, and it and its version record are unchanged after the download has ended

#### Scenario: No usable pin

- **WHEN** the pin is empty, is for another version, or is not 64 lowercase hex digits
- **THEN** nothing is requested from the network

##### Example: three unusable pins

- **GIVEN** an empty `~/bin` and, in turn, no pin, a pin for 0.0.1, and a pin of 63 hex digits
- **WHEN** the wrapper starts
- **THEN** each start exits 1 with a message that names the missing or malformed sha256, `curl` is never called, and nothing is installed

##### Example: no pin and an older binary installed

- **GIVEN** version 0.0.1 installed and no pin
- **WHEN** the wrapper starts
- **THEN** the 0.0.1 binary is started, stderr says that the plugin has no sha256 for `DESIRED_VERSION`, and `curl` is never called

---
### Requirement: A download never holds up or blocks a start

The download SHALL run in a process of its own, outside the wrapper's process group, with its files in the staging directory. When a binary is installed the wrapper SHALL start it at once. When none is, the wrapper SHALL wait 3 seconds for the download, or the whole number of seconds up to 600 in `CHE_LINE_MCP_INSTALL_WAIT`, and then answer the client that the download goes on. A download that was killed SHALL NOT keep a later start from downloading, and at most one process at a time SHALL write the file.

#### Scenario: An older binary is installed

- **WHEN** the installed version is older than `DESIRED_VERSION`
- **THEN** the installed binary starts without waiting, and the new one is used from the next start after its download

##### Example: the older binary starts during an 8-second download

- **GIVEN** version 0.0.1 installed and an asset that takes 8 seconds
- **WHEN** the wrapper starts
- **THEN** the 0.0.1 binary is running within 5 seconds, and after the download `~/bin/CheLineMCP` is the asset and the record holds `DESIRED_VERSION`

#### Scenario: Nothing is installed and the download is slow

- **WHEN** the wait ends before the download does
- **THEN** the wrapper answers `initialize` with an error that says the download goes on in the background, and exits

##### Example: a first start during an 8-second download

- **GIVEN** an empty `~/bin` and an asset that takes 8 seconds
- **WHEN** the wrapper starts and its process group is then sent SIGTERM
- **THEN** the answer arrives within 5 seconds, and the download still completes and installs the asset

#### Scenario: The wrapper is terminated while it waits

- **WHEN** the wrapper receives SIGTERM while a first download runs
- **THEN** it exits without waiting for the transfer

##### Example: SIGTERM during a 20-second wait

- **GIVEN** an empty `~/bin`, an asset that takes 8 seconds and `CHE_LINE_MCP_INSTALL_WAIT=20`
- **WHEN** the wrapper is sent SIGTERM after the transfer has begun
- **THEN** it has exited within 2 seconds

#### Scenario: A download is killed

- **WHEN** the download process and its `curl` are killed with SIGKILL
- **THEN** the next start downloads and installs the asset

##### Example: SIGKILL during a transfer

- **GIVEN** an empty `~/bin` and a download killed with SIGKILL during its transfer
- **WHEN** the wrapper starts again
- **THEN** the asset is installed and started, and `~/bin` holds no temporary file outside the staging directory

#### Scenario: Two starts at once

- **WHEN** two wrappers start together with nothing installed
- **THEN** one downloads, and both start the same complete binary

##### Example: two starts and one download

- **GIVEN** an empty `~/bin` and an asset that takes 2 seconds
- **WHEN** two wrappers start at the same time, each allowed to wait 30 seconds
- **THEN** both start a binary byte-identical to the asset, and the asset was requested once

---
### Requirement: An installed binary at least as new as the pin is kept

The wrapper SHALL compare the version recorded in `~/bin/.CheLineMCP.version` with `DESIRED_VERSION` as versions, not as text. When `~/bin/CheLineMCP` is installed and its recorded version is `DESIRED_VERSION` or newer, the wrapper SHALL start it and SHALL NOT start a download. When the record is older, missing, or not a plain `x.y.z` after the whitespace around it is removed, the wrapper SHALL download `DESIRED_VERSION`. Right before a download is moved into place the record SHALL be read again, and a binary at least as new SHALL be kept.

#### Scenario: An installed binary of the pinned version

- **WHEN** the version record holds `DESIRED_VERSION`
- **THEN** the installed binary is started and nothing is downloaded

##### Example: started without a download

- **GIVEN** an installed binary whose record holds `DESIRED_VERSION`
- **WHEN** the wrapper starts
- **THEN** that binary is started with `--exports` as its only argument, it reads the client's stdin, stderr is empty, and `curl` is never called

#### Scenario: The installed version is newer than the pin

- **WHEN** a session whose plugin pins an older version starts
- **THEN** the newer binary is started and stays installed

##### Example: a record one major version ahead

- **GIVEN** an installed binary whose record holds the next major version after `DESIRED_VERSION`
- **WHEN** the wrapper starts
- **THEN** that binary is started, stderr is empty, there is no staging directory, `curl` is never called, and the binary and its record are unchanged

#### Scenario: The version record cannot be read as a version

- **WHEN** the record of an installed binary is missing or is not `x.y.z`
- **THEN** the installed binary is started and `DESIRED_VERSION` is downloaded

##### Example: no record, an empty one, and four that are not x.y.z

- **GIVEN** an installed binary and, in turn, no record, an empty record, `latest`, a version with a leading `v`, `0.6.0-dev`, and a version on each of two lines
- **WHEN** the wrapper starts
- **THEN** stderr says that the version record is missing or not x.y.z, and after the download `~/bin/CheLineMCP` is the asset and the record holds `DESIRED_VERSION`

#### Scenario: A newer version is installed during a download

- **WHEN** a newer version is installed while the download of `DESIRED_VERSION` runs
- **THEN** the download installs nothing

##### Example: installed by hand during a 4-second download

- **GIVEN** version 0.0.1 installed and an asset that takes 4 seconds
- **WHEN** a newer binary and its record are put in `~/bin` during the transfer
- **THEN** after the download has ended both are unchanged

---
### Requirement: The wrapper answers the first request when it does not start the server

When the wrapper stops before starting the server, for a reason other than an argument it was given, it SHALL exit 1 and answer an `initialize` request with error -32000 for that request's id, with `data.docsUrl` pointing at the README section 「LINE 沒有啟動時」, and any other request with -32601 for its id. When `lib/download.sh` or `lib/startup-error.sh` is needed and cannot be read it SHALL say that the plugin is incomplete; without `lib/startup-error.sh` the answer has the id null.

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

---
### Requirement: An unwritable install directory is named as the reason

When `~/bin` is not a directory the user can write to, or cannot be created, the wrapper SHALL download nothing and SHALL say that it cannot write to `~/bin`: in the answer to `initialize` when no binary is installed, and on stderr when one is. It SHALL NOT advise removing the staging directory for this reason. An installed binary SHALL be started as usual.

#### Scenario: ~/bin cannot be written and nothing is installed

- **WHEN** no binary is installed and `~/bin` cannot be written
- **THEN** the wrapper answers `initialize` with the reason and exits 1

##### Example: read-only, or a file

- **GIVEN** no binary, a usable pin and, in turn, a `~/bin` of mode 555 and a regular file `~/bin`
- **WHEN** the wrapper reads an `initialize` request with id 12
- **THEN** each start answers id 12 with error -32000 whose message says it cannot write to `~/bin`, exits 1, does not mention the staging directory, and never calls `curl`

#### Scenario: ~/bin cannot be written and an older binary is installed

- **WHEN** the installed version is older than `DESIRED_VERSION` and `~/bin` cannot be written
- **THEN** the installed binary is started, and stderr says why it is not upgraded

##### Example: version 0.0.1 in a read-only ~/bin

- **GIVEN** version 0.0.1 installed in a `~/bin` of mode 555
- **WHEN** the wrapper starts
- **THEN** the 0.0.1 binary is started, stderr says the wrapper cannot write to `~/bin`, and `curl` is never called

---
### Requirement: The plugin carries the shared download library

`lib/download.sh` and `lib/startup-error.sh` of che-line-mcp SHALL be regular files byte-identical to those of che-telegram-mcp, because a plugin is installed on its own and cannot read another plugin's files. The names that differ SHALL follow from `DOWNLOAD_PLUGIN`, which the wrapper sets to `che-line-mcp` before it sources the library.

#### Scenario: One copy is changed

- **WHEN** a file of one copy differs from the other
- **THEN** the plugin's layout test fails and names the file

##### Example: one line added to the LINE copy

- **GIVEN** a copy of the repository in which `plugins/che-line-mcp/lib/download.sh` has one more line
- **WHEN** `tests/che-line-mcp/test-plugin-layout.sh` runs
- **THEN** it fails naming `lib/download.sh`

---
### Requirement: Release checks cover the LINE plugin's pin

`scripts/release/check-versions.sh` SHALL require of the che-line-mcp wrapper what it requires of the che-slack-mcp wrapper: `DESIRED_VERSION` and `SHA256_PIN_VERSION` equal to the binary version, a `SHA256_PIN` of 64 lowercase hex digits, and equality with `.build/dist/v<version>/CheLineMCP.sha256` when that file exists, which `--require-sha256` requires. It SHALL require the binary version in the download URL and the version record line of the plugin's README. It SHALL also require that `plugin.json` and the marketplace entry name the same plugin version, and that the plugin's CHANGELOG has a section for it that names the binary version, because installed users get a new pin only with a new plugin version. With `--before-build` it SHALL check the versions in the che-line-mcp sources and CHANGELOG and that the plugin version agrees, and not the plugin's pins, its README or its CHANGELOG section, because the sha256 exists only after the build.

#### Scenario: The LINE wrapper has no pin

- **WHEN** the che-line-mcp wrapper's pin is empty
- **THEN** the check fails

##### Example: the LINE pin is empty

- **GIVEN** a repository whose versions all agree, in which only the che-line-mcp wrapper has an empty pin
- **WHEN** `check-versions.sh --no-tag-check` runs
- **THEN** it exits 1 with exactly one problem, which names that wrapper and says `SHA256_PIN` is not set

#### Scenario: Before the build

- **WHEN** the sources are bumped and the LINE plugin still pins the previous version
- **THEN** `--before-build` passes and the full check fails

##### Example: the plugin still pins the previous version

- **GIVEN** the binary's places bumped to a new version and the che-line-mcp wrapper and README unchanged
- **WHEN** `check-versions.sh --before-build` runs
- **THEN** it exits 0

#### Scenario: A new pin without a new plugin version

- **WHEN** the che-line-mcp wrapper pins the new binary version and the section of the plugin's version does not name it
- **THEN** the check fails and says to raise the plugin version

##### Example: the pin moved and the plugin version did not

- **GIVEN** every other place bumped to a new binary version and pinned, and the che-line-mcp plugin version and CHANGELOG unchanged
- **WHEN** `check-versions.sh --require-sha256` runs
- **THEN** it exits 1 with exactly one problem, which names `plugins/che-line-mcp/CHANGELOG.md` and the section of the unchanged plugin version, also when only `[Unreleased]` names the new binary version
