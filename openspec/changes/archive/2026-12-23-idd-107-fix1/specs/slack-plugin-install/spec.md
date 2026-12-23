## ADDED Requirements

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

### Requirement: The wait variable is read in every locale

The name of the variable that sets the wait for a first download (`CHE_SLACK_MCP_INSTALL_WAIT`) SHALL NOT depend on the locale the wrapper runs in.

#### Scenario: The locale does not sort as ASCII

- **WHEN** the wrapper runs in a locale whose collation order is not ASCII's
- **THEN** it waits as long as the variable says

##### Example: a 5-second download under en_US.ISO8859-1

- **GIVEN** an empty `~/bin`, an asset that takes 5 seconds, `LC_ALL=en_US.ISO8859-1` and `CHE_SLACK_MCP_INSTALL_WAIT=30`
- **WHEN** the wrapper starts
- **THEN** it waits for the download and starts the asset
