# slack-plugin-install Specification

## Purpose

How the che-slack-mcp plugin's wrapper installs the released `CheSlackMCP` binary in `~/bin` and starts it, and what the release tooling requires of the plugin. It exists so that nothing is run that is not the binary the release build produced, and so that a slow, killed or concurrent download never blocks a start.

### Fixtures

The Examples run the wrapper with a private HOME and a fake `curl`. "The asset" is the file that `curl` serves for `releases/download/v<DESIRED_VERSION>/CheSlackMCP`; "the pin" is the wrapper's `SHA256_PIN` together with `SHA256_PIN_VERSION`. "The staging directory" is `~/bin/.che-slack-mcp-download`.

## Requirements

### Requirement: Only an asset that matches the pinned sha256 is installed

The wrapper SHALL carry, next to `DESIRED_VERSION`, the sha256 of that version's release asset (`SHA256_PIN`) and the version it was taken from (`SHA256_PIN_VERSION`). It SHALL download only `releases/download/v<DESIRED_VERSION>/CheSlackMCP`, SHALL NOT ask the GitHub API or `releases/latest`, and SHALL install the file only when its sha256 equals the pin. A file that does not match SHALL be removed, and an installed binary and its version record SHALL stay unchanged. Without a pin of 64 lowercase hex digits for `DESIRED_VERSION` it SHALL download nothing.

#### Scenario: The asset matches the pin

- **WHEN** no binary is installed and the asset's sha256 equals the pin
- **THEN** the asset is installed, its version is recorded, and it is started

##### Example: a matching asset

- **GIVEN** an empty `~/bin` and a pin equal to the asset's sha256
- **WHEN** the wrapper starts
- **THEN** `~/bin/CheSlackMCP` is byte-identical to the asset, `~/bin/.CheSlackMCP.version` holds `DESIRED_VERSION`, and the only URL requested is the asset's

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

---
### Requirement: A download never holds up or blocks a start

The download SHALL run in a process of its own, outside the wrapper's process group, with its files in the staging directory. When a binary is installed the wrapper SHALL start it at once. When none is, the wrapper SHALL wait 3 seconds for the download, or the whole number of seconds up to 600 in `CHE_SLACK_MCP_INSTALL_WAIT`, and then answer the client that the download goes on. A download that was killed SHALL NOT keep a later start from downloading, and at most one process at a time SHALL write the file.

#### Scenario: An older binary is installed

- **WHEN** the installed version is older than `DESIRED_VERSION`
- **THEN** the installed binary starts without waiting, and the new one is used from the next start after its download

##### Example: the older binary starts during an 8-second download

- **GIVEN** version 0.0.1 installed and an asset that takes 8 seconds
- **WHEN** the wrapper starts
- **THEN** the 0.0.1 binary is running within 5 seconds, and after the download `~/bin/CheSlackMCP` is the asset and the record holds `DESIRED_VERSION`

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

- **GIVEN** an empty `~/bin`, an asset that takes 8 seconds and `CHE_SLACK_MCP_INSTALL_WAIT=20`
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
### Requirement: Leftovers of earlier wrappers are removed only when they are safe to remove

Plugin versions up to 0.1.1 kept an install lock directory `~/bin/.CheSlackMCP.lock` (renamed to `.CheSlackMCP.lock.stale.<pid>` while it was taken over) and downloaded to `~/bin/CheSlackMCP.` plus six letters or digits. The wrapper SHALL remove such a lock when it is a real directory not changed for an hour, and such a file when it is a regular file of the user, of mode 600, not changed for an hour. It SHALL remove nothing else, SHALL NOT follow symbolic links, and SHALL start whether or not a removal succeeds. A binary and version record written by those versions SHALL be used as they are.

#### Scenario: Old and recent leftovers

- **WHEN** the wrapper starts and finds leftovers in `~/bin`
- **THEN** it removes the old ones and keeps recent ones, which a session still running the earlier wrapper may be using

##### Example: two hours old, one minute old, and a user's own file

- **GIVEN** a lock directory with a `pid` file and a mode-600 file `CheSlackMCP.Ab12Cd`, both two hours old; and in another HOME the same two, one minute old, next to a two-hour-old executable `CheSlackMCP.backup`
- **WHEN** the wrapper starts in each HOME
- **THEN** the first HOME has neither left, the second still has all three, and both starts run the installed binary

#### Scenario: An installation made by an earlier wrapper

- **WHEN** the version record written by an earlier wrapper holds `DESIRED_VERSION`
- **THEN** the binary is started and nothing is downloaded

##### Example: a record written by plugin 0.1.1

- **GIVEN** an installed binary and a version record written as `echo <DESIRED_VERSION>` writes it
- **WHEN** the wrapper starts
- **THEN** that binary is started and `curl` is never called

---
### Requirement: The wrapper answers the first request when it does not start the server

When the wrapper stops before starting the server it SHALL answer an `initialize` request with error -32000 for that request's id, with `data.docsUrl` pointing at the README section "When slack does not start", and any other request with -32601 for its id. When `lib/download.sh` or `lib/startup-error.sh` cannot be read it SHALL say that the plugin is incomplete.

#### Scenario: The first request is not initialize

- **WHEN** nothing can be started and the first request is for another method
- **THEN** the wrapper answers "method not found" for that request

##### Example: server/discover first

- **GIVEN** an empty `~/bin` and no usable pin
- **WHEN** the first line on stdin is a `server/discover` request with id 8
- **THEN** the only line on stdout is error -32601 with id 8, and the wrapper exits 1

#### Scenario: The plugin is incomplete

- **WHEN** a file of `lib/` is missing
- **THEN** the wrapper says so and starts nothing

##### Example: lib/download.sh is missing

- **GIVEN** a copy of the plugin without `lib/download.sh` and an installed binary
- **WHEN** the wrapper reads an `initialize` request with id 7
- **THEN** it answers id 7 with error -32000 whose message contains "incomplete", exits 1, and starts nothing

---
### Requirement: Both plugins carry the same download library

`lib/download.sh` and `lib/startup-error.sh` of che-slack-mcp SHALL be regular files byte-identical to those of che-telegram-mcp, because a plugin is installed on its own and cannot read another plugin's files. The names that differ SHALL follow from `DOWNLOAD_PLUGIN`, which each wrapper sets before it sources the library.

#### Scenario: One copy is changed

- **WHEN** a file of one copy differs from the other
- **THEN** the plugin's layout test fails and names the file

##### Example: one line added to the Slack copy

- **GIVEN** a copy of the repository in which `plugins/che-slack-mcp/lib/download.sh` has one more line
- **WHEN** `tests/che-slack-mcp/test-plugin-layout.sh` runs
- **THEN** it fails naming `lib/download.sh`

---
### Requirement: Release checks cover the Slack plugin's pin

`scripts/release/check-versions.sh` SHALL require of the che-slack-mcp wrapper what it requires of the two che-telegram-mcp wrappers: `DESIRED_VERSION` and `SHA256_PIN_VERSION` equal to the binary version, a `SHA256_PIN` of 64 lowercase hex digits, and equality with `.build/dist/v<version>/CheSlackMCP.sha256` when that file exists, which `--require-sha256` requires. It SHALL also require that the plugin's CHANGELOG has a section for the plugin version in `plugin.json` and that the section names the binary version, because installed users get a new pin only with a new plugin version. With `--before-build` it SHALL check the versions in the che-slack-mcp sources and CHANGELOG and not the plugin's pins or its CHANGELOG section, because the sha256 exists only after the build.

#### Scenario: The Slack wrapper has no pin

- **WHEN** the che-slack-mcp wrapper's pin is empty
- **THEN** the check fails

##### Example: the Slack pin is empty

- **GIVEN** a repository whose versions all agree and whose che-slack-mcp wrapper has an empty pin
- **WHEN** `check-versions.sh --no-tag-check` runs
- **THEN** it exits 1 with exactly one problem, which names that wrapper and says `SHA256_PIN` is not set

#### Scenario: Before the build

- **WHEN** the sources are bumped and the Slack plugin still pins the previous version
- **THEN** `--before-build` passes and the full check fails

##### Example: the plugin still pins the previous version

- **GIVEN** the binary's places bumped to a new version and the che-slack-mcp wrapper and README unchanged
- **WHEN** `check-versions.sh --before-build` runs
- **THEN** it exits 0

#### Scenario: A new pin without a new plugin version

- **WHEN** the che-slack-mcp wrapper pins the new binary version and the section of the plugin's version does not name it
- **THEN** the check fails and says to raise the plugin version

##### Example: the pin moved and the plugin version did not

- **GIVEN** every place bumped to a new binary version and pinned, the che-telegram-mcp plugin raised, and the che-slack-mcp plugin version unchanged
- **WHEN** `check-versions.sh --require-sha256` runs
- **THEN** it exits 1 with exactly one problem, which names `plugins/che-slack-mcp/CHANGELOG.md` and the section of the unchanged plugin version, also when only `[Unreleased]` names the new binary version

##### Example: a plugin-only version

| che-slack-mcp plugin version | Its CHANGELOG section | Outcome |
| --- | --- | --- |
| unchanged since the last release | names the pinned binary version | passes |
| raised, same pin | none | one problem: no section for that version |
| raised, same pin | names the pinned binary version | passes |

---
### Requirement: An installed binary at least as new as the pin is kept

The wrapper SHALL compare the version recorded in `~/bin/.CheSlackMCP.version` with `DESIRED_VERSION` as versions, not as text. When `~/bin/CheSlackMCP` is installed and its recorded version is `DESIRED_VERSION` or newer, the wrapper SHALL start it and SHALL NOT start a download. When the record is older, missing, or not a plain `x.y.z` after the whitespace around it is removed, the wrapper SHALL download `DESIRED_VERSION`. Right before a download is moved into place the record SHALL be read again, and a binary at least as new SHALL be kept.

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

##### Example: no record, an empty one, and three that are not x.y.z

- **GIVEN** an installed binary and, in turn, no record, an empty record, `latest`, a version with a leading `v`, and a version on each of two lines
- **WHEN** the wrapper starts
- **THEN** stderr says that the version record is missing or not x.y.z, and after the download `~/bin/CheSlackMCP` is the asset and the record holds `DESIRED_VERSION`

#### Scenario: A newer version is installed during a download

- **WHEN** a newer version is installed while the download of `DESIRED_VERSION` runs
- **THEN** the download installs nothing

##### Example: installed by hand during a 4-second download

- **GIVEN** version 0.0.1 installed and an asset that takes 4 seconds
- **WHEN** a newer binary and its record are put in `~/bin` during the transfer
- **THEN** after the download has ended both are unchanged

---
### Requirement: An unwritable install directory is named as the reason

When `~/bin` is not a directory the user can write to, or cannot be created, the wrapper SHALL download nothing and SHALL say that it cannot write to `~/bin`: in the answer to `initialize` when no binary is installed, and on stderr when one is. It SHALL NOT advise removing the staging directory for this reason. An installed binary SHALL be started as usual.

#### Scenario: ~/bin cannot be written and nothing is installed

- **WHEN** no binary is installed and `~/bin` cannot be written
- **THEN** the wrapper answers `initialize` with the reason and exits 1

##### Example: read-only, a file, or impossible to create

- **GIVEN** no binary, a usable pin and, in turn, a `~/bin` of mode 555, the same with a staging directory in it, a regular file `~/bin`, and no `~/bin` in a HOME of mode 555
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
### Requirement: The wait variable is read in every locale

The name of the variable that sets the wait for a first download (`CHE_SLACK_MCP_INSTALL_WAIT`) SHALL NOT depend on the locale the wrapper runs in.

#### Scenario: The locale does not sort as ASCII

- **WHEN** the wrapper runs in a locale whose collation order is not ASCII's
- **THEN** it waits as long as the variable says

##### Example: a 5-second download under en_US.ISO8859-1

- **GIVEN** an empty `~/bin`, an asset that takes 5 seconds, `LC_ALL=en_US.ISO8859-1` and `CHE_SLACK_MCP_INSTALL_WAIT=30`
- **WHEN** the wrapper starts
- **THEN** it waits for the download and starts the asset
