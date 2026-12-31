# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.7.1] - 2026-12-31

### Changed
- The wrapper installs `CheLineMCP` 0.13.0, which ships with the che-msg release v0.13.0. The server does the same as in 0.12.0.

## [0.7.0] - 2026-12-30

The first version that can be installed from the `che-msg` marketplace without building anything. Before, the plugin was 0.6.0-dev and needed a build of the same version.

### Added
- The wrapper installs `CheLineMCP` 0.12.0 (`DESIRED_VERSION`), which ships with the che-msg release v0.12.0 and needs macOS 15. It downloads into `~/bin` in the background, only the pinned release's asset, and installs it only when its sha256 equals the one the plugin pins (`SHA256_PIN`, `SHA256_PIN_VERSION`); with no sha256 for its version it downloads nothing ([#207](https://github.com/PsychQuant/che-msg/issues/207)).
- An installed `~/bin/CheLineMCP` starts at once; a newer version is used from the next start after its download. One that is newer than the pin is kept, and a binary outside `~/bin` is never replaced.
- With no `~/bin/CheLineMCP` and an older build in another place, for example a 0.6.0-dev in `~/.local/bin`, the wrapper starts that build and downloads the pinned version into `~/bin`, which the next start uses. It asks the build for its version (`--version`, at most 3 seconds); one that does not answer with `x.y.z` counts as older. A build of the pinned or a newer version is used without a download.
- On macOS 14 or earlier the wrapper starts and downloads nothing, and answers with the reason.
- A `~/bin/CheLineMCP` that is a directory is named as the reason; it is not removed.
- With nothing installed, the start answers after 3 seconds that the download is still running; reconnect with `/mcp`, or set `CHE_LINE_MCP_INSTALL_WAIT`.
- When the server cannot be started, the wrapper answers `initialize` with the reason and a link to the README. Before, the reason was only on stderr.
- README: installing from the marketplace, the one-time permission for a downloaded binary (`~/bin/CheLineMCP --setup`, `--check-accessibility`), which binary is started, what to do when LINE does not start, a manual install that checks the sha256, moving from 0.6.0-dev, and updating and uninstalling, with what stays on the Mac.

### Changed
- **Behavior change:** the wrapper looks for `~/bin/CheLineMCP` before a build in the che-msg checkout the plugin lies in. To run your own build when both exist, set `CHE_LINE_MCP_BINARY` to its absolute path.
- The wrapper no longer refuses a binary whose version differs from its own; the version of the one in `~/bin` is read from `~/bin/.CheLineMCP.version`.
- A `CHE_LINE_MCP_BINARY` that cannot be used ends the start with exit status 1 instead of 69.

### Internal
- `lib/download.sh` and `lib/startup-error.sh` are byte-identical copies of che-telegram-mcp's; the layout test compares them.
