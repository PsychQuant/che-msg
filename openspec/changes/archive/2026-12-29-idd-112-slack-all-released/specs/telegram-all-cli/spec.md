## MODIFIED Requirements

### Requirement: The release carries the command-line tool

A release of the binaries SHALL carry `telegram-all` next to the MCP servers: a universal binary, signed and notarized under the same rules as they are, and a file `telegram-all.sha256` with its SHA-256. It SHALL come from the same build of the package as `CheTelegramAllMCP`, so that both have the same TDLib. A build whose `telegram-all` does not start SHALL be refused before anything is signed, and again after it is signed. `telegram-all` SHALL be in no `.mcpb` bundle.

#### Scenario: The files of a release

- **WHEN** a release is built
- **THEN** the release directory holds `telegram-all` and its SHA-256 file

##### Example: every file of the release

- **GIVEN** a commit with the released packages, only some of which have an `mcpb` directory
- **WHEN** the release is built in full
- **THEN** its directory holds exactly every released binary, `telegram-all` among them, a `.mcpb` bundle for each package that has an `mcpb` directory, and a `.sha256` file for each of these, and one notarization was asked for per binary
