## MODIFIED Requirements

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
