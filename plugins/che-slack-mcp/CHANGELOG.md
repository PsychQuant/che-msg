# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- README: `list_files` and `save_files`, which need a binary after 0.12.0: where files go, what a second call does, and why `save_files` belongs on the ask rules ([#219](https://github.com/PsychQuant/che-msg/issues/219)).

## [0.3.0] - 2026-12-30

### Changed
- The wrapper installs `CheSlackMCP` 0.12.0, which ships with the che-msg release v0.12.0.
- README: `slack-all` is downloaded from the che-msg release, with its sha256 checked, instead of built; the releases carry it from v0.12.0 on. Building it from source stays as the alternative. The plugin neither installs nor updates it ([#112](https://github.com/PsychQuant/che-msg/issues/112)).
- README: what `CheSlackMCP` 0.11.0 does: the request budget of an archive call and how to continue, `limit` and `oldest` of `get_thread_replies`, the 300-second limit on a wait Slack asks for, `_notice` in the read answers, and the refusal and the warning for an archive in `.claude` or in a git work tree. It also said that the binary runs on macOS 13; 0.11.0 needs macOS 15 ([#163](https://github.com/PsychQuant/che-msg/issues/163)).

## [0.2.0] - 2026-12-26

### Changed
- The wrapper installs `CheSlackMCP` 0.11.0, which does nothing while idle and serves MCP 2026-07-28. It needs macOS 15; on macOS 13 and 14 the wrapper installs 0.10.0, the last version for them.
- **Behavior change:** the download runs in the background. An installed binary starts at once and a new version is used from the next start after its download. With nothing installed, the start answers after 3 seconds that the download is still running, instead of blocking until it ends; reconnect with `/mcp`, or set `CHE_SLACK_MCP_INSTALL_WAIT` ([#107](https://github.com/PsychQuant/che-msg/issues/107)).
- Stopping the wrapper takes effect at once: SIGTERM no longer waits for the transfer. A transfer that was cut off is resumed by the next start, and one process at a time downloads.
- The wrapper downloads the pinned release's asset directly and no longer asks the GitHub API for it.
- The wrapper no longer removes the quarantine flag from what it downloads. `curl` normally sets none; if your `~/bin/CheSlackMCP` has one, remove it as in the README's manual install.
- When `~/bin` cannot be written, the wrapper says so ([#107](https://github.com/PsychQuant/che-msg/issues/107)).
- With nothing to start, the wrapper answers a first request other than `initialize` with "method not found", and says when the plugin's own files are incomplete.
- What earlier wrappers left in `~/bin` when they were killed (`.CheSlackMCP.lock`, `CheSlackMCP.` plus six letters or digits) is removed once it is an hour old.
- README: how the download works, the reasons a start can fail and where to read them, and a manual install that checks the sha256 before moving the file into place.
- README: an import whose index would not fit can also stop after `auth.test`, not only before it, and `slack-all auth remove` takes the team id of a workspace the index does not list ([#153](https://github.com/PsychQuant/che-msg/issues/153)).
- README: what pre-approving the read tools means. Text that anyone in those conversations can write reaches Claude without a prompt, so the ask rules for `send_message` and `archive_conversation_to_markdown` matter most then; the Risks section and the pre-approval table say so, and the Archiving section says to keep `output_dir` out of every `.claude` directory ([#111](https://github.com/PsychQuant/che-msg/issues/111)).

### Fixed
- A session that still runs an older plugin no longer replaces a newer `CheSlackMCP` in `~/bin` with the older one it pins. The wrapper downloads only when the installed version is older than the pin, or its record is missing or not a plain `x.y.z`; before, it downloaded whenever the two differed. Sessions started with plugin 0.1.1 or before keep the old behavior until they are restarted ([#149](https://github.com/PsychQuant/che-msg/issues/149)).

### Security
- The wrapper installs a downloaded `CheSlackMCP` only when its sha256 equals the one the plugin pins for that version (`SHA256_PIN`, `SHA256_PIN_VERSION`). Before, any file the server sent was installed, recorded as the pinned version and started ([#107](https://github.com/PsychQuant/che-msg/issues/107)).

### Internal
- `lib/download.sh` and `lib/startup-error.sh` are byte-identical copies of che-telegram-mcp's; the layout test compares them. `check-versions.sh` requires the wrapper's sha256 pin as it does the Telegram wrappers'.
- `check-versions.sh` reports a wrapper that pins a new `CheSlackMCP` while the plugin version was not raised: the section of the plugin version here must name the pinned version ([#164](https://github.com/PsychQuant/che-msg/issues/164)).

## [0.1.1] - 2026-12-14

### Changed
- The wrapper pins `CheSlackMCP` 0.10.0 (`DESIRED_VERSION`), which ships with the che-msg release v0.10.0 ([#133](https://github.com/PsychQuant/che-msg/issues/133)). The README gives the macOS version the binary needs; this entry first said macOS 26 or later, which is the minimum of the two Telegram binaries only ([#91](https://github.com/PsychQuant/che-msg/issues/91), [#152](https://github.com/PsychQuant/che-msg/issues/152)).

## [0.1.0] - 2026-11-01

The first version, 0.1.0 (`plugin.json` and the `che-msg` marketplace entry already say 0.1.0). The wrapper pins `CheSlackMCP` 0.9.0 (`DESIRED_VERSION`), which ships with the che-msg release v0.9.0 ([#99](https://github.com/PsychQuant/che-msg/issues/99)).

### Added
- MCP server `slack` (`CheSlackMCP`): nine tools — `list_workspaces`, `auth_status`, `list_conversations`, `get_conversation_history`, `get_thread_replies`, `get_user`, `search_messages`, `send_message`, `archive_conversation_to_markdown` — across every imported workspace, chosen with an optional `workspace` argument (team id or domain).
- Wrapper `bin/che-slack-mcp-wrapper.sh`: downloads the asset `CheSlackMCP` of the pinned release only (never `releases/latest`), records it in `~/bin/.CheSlackMCP.version`, keeps the existing binary when an upgrade download fails, never replaces a source build, and treats an HTTP error as a failed download. It reads no Keychain item and exports no variable; with no binary to start it answers `initialize` with a JSON-RPC error linking the README section "When slack does not start". Each start downloads to its own temporary file and installs it under a lock in `~/bin`, recording the version only after the binary is in place, so sessions starting together cannot leave a broken binary.
- README: installing from the `che-msg` marketplace, building `slack-all` from source, both imports (`slack-all auth import`, `slack-all auth import --from-desktop`: only workspaces signed in to the desktop app; click Allow, not Always Allow), `auth status` and `auth remove`, how many workspaces the Keychain index holds (about 28 of typical length) and that `auth remove` frees room, the tool list, a pre-approval table that leaves out `send_message` and `archive_conversation_to_markdown`, ask rules for both and what each permission mode does without them, the archive layout, and the risks: the session token is your signed-in session, Enterprise Grid, request pacing (`SLACK_MCP_MIN_INTERVAL_MS`, `SLACK_MCP_MAX_CONCURRENCY`), Slack's API Terms, and no file downloads. The risks section says plainly that any program running as you can read the stored items back with `security`; `slack-all` is source-only for now (#112); a message already archived keeps its first version.

### Tests
- `tests/che-slack-mcp/test-wrapper.sh` runs the real wrapper in an empty environment against a private HOME with a fake binary, `security` and `curl`: the binary gets the client's stdin, no Slack credential in its environment and the pacing overrides unchanged; `security` is never called; the download, upgrade, kept-binary, source-build and startup-error paths; only the pinned release is asked for.
- `tests/che-slack-mcp/test-plugin-layout.sh` checks what `claude plugin validate` does not: one server named `slack` (the README's rules depend on it), the pin equal to the version the server and `slack-all` report, plugin and marketplace versions, the README's tool table against the tools the server registers, the pre-approval table and permission examples, no skill pre-approving the two tools, the README's required notes, no home path, e-mail address or token-shaped string in the public files, install references (`tests/lib/install_refs.py`), and a wrapper that calls no `security` and exports nothing. `test-plugin-layout-mutations.sh` breaks each of these once and checks the right check fails.
