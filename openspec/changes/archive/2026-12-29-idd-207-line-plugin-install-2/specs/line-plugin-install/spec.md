## ADDED Requirements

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
