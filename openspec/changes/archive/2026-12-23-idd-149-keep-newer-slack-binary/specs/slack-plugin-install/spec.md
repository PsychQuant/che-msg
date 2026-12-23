## ADDED Requirements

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
