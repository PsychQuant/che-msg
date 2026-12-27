## ADDED Requirements

### Requirement: A cancelled archive writes no further file

When the task that runs an archive is cancelled, as the sync process does before it gives up TDLib, the archive SHALL write no further day file and save no further media file, and SHALL end with an error instead of a manifest. Files it has written stay, each complete.

#### Scenario: An archive that is cancelled

- **WHEN** an archive is cancelled while it waits for TDLib, and TDLib answers all the same
- **THEN** what TDLib answered is not written

##### Example: cancelled before a day file and before a media file

| Cancelled while it waits for | Day files | Media files | Result |
| --- | --- | --- | --- |
| the first page, which has a photo | none | none | an error |
| the photo of that page | the one of that day | none | an error |

## MODIFIED Requirements

### Requirement: archive-telegram skill configuration and index

The plugin `che-telegram-mcp` SHALL provide a skill `archive-telegram`. It SHALL read `.claude/.telegram/config.yaml` in the current workspace with the fields `chats` (a list of entries with a required `chat_id` and an optional `label`), `output_dir`, an optional `since` date, and an optional `max_media_mb` passed to the tool as `max_media_bytes` (megabytes × 1048576). When the file is missing or has no `chats`, the skill SHALL stop and show a configuration template without calling any tool. `output_dir` SHALL be a workspace-relative or absolute path: when it is empty after trimming surrounding whitespace, contains a `..` path component, or starts with `~` (which the skill SHALL NOT expand), the skill SHALL stop without calling any tool and name `output_dir` and the rule. The skill SHALL keep `.claude/.telegram/state/archives/<slug>/index.json`, where `<slug>` is derived from `output_dir`, holding per chat `last_message_id`, the `utc_offset` used, `pending_media` (message ids whose media download failed), and a summary of the last run; it SHALL write the index by writing a temporary file and renaming it. For each listed chat the skill SHALL call `archive_chat_to_markdown` with `after_message_id` set to that chat's `last_message_id` when one exists and `since_date` set to `since` otherwise, with the recorded `utc_offset`, and with `retry_media_message_ids` set to that chat's `pending_media`. After the call it SHALL set `pending_media` to the call's `media_failed_ids`, so that ids the call listed in `media_gone_ids` are not retried again; when the manifest's `source` is `local-cache`, it SHALL leave `pending_media` as it is, because no download was tried. The skill SHALL record a chat's `utc_offset` in the index before calling the tool for that chat, and when the tool refuses the offset naming a recorded `+HH:MM`/`-HH:MM` value, SHALL store that value and call once more with it. It SHALL derive `<slug>` without passing configuration values through a shell, SHALL single-quote every path it puts into a shell command, and SHALL stop without calling the archive tool when the index records a different `output_dir` than the configuration, or when `output_dir` lies inside a git repository (the repository of its nearest existing parent directory) that does not ignore files under it. When `auth_status` answers from the state file of the sync process, the skill SHALL go on when `state` is `ready` and `running` is true, and SHALL otherwise stop and tell the user what `next_step` says. When a call then returns a manifest with `source` `local-cache` that the user did not ask for, whether or not the result has a line that says why the sync process did not run it, or the error `sync_process_unavailable`, the skill SHALL archive no further chat in that run and SHALL report the reason. When `auth_status` reports `tdlib_in_use`, the skill SHALL stop and tell the user to run it again later, unless the user explicitly asks to archive from the local cache.

#### Scenario: Missing configuration

- **WHEN** `/archive-telegram` runs in a workspace without `.claude/.telegram/config.yaml`
- **THEN** the skill shows a configuration template and calls no tool

#### Scenario: Another session holds TDLib when the skill runs

- **WHEN** `/archive-telegram` runs while another process holds TDLib and the user has not asked for a cache archive
- **THEN** the skill reports that TDLib is in use, suggests running again later, and calls no archive tool

#### Scenario: The sync process holds TDLib when the skill runs

- **WHEN** `/archive-telegram` runs while the sync process holds TDLib and is synced
- **THEN** the skill archives as it does when no other process holds TDLib, and the bookmark can advance

No executable check: the skill is a text that an agent follows; the tests of the tools it calls cover the answers.

#### Scenario: Bookmark advances only when safe

- **WHEN** a chat's call returns `bookmark_safe: false` with `newest_message_id` 9100 and the index holds `last_message_id` 9000
- **THEN** the index still holds 9000 for that chat after the run

#### Scenario: Output directory under the home shorthand

- **WHEN** the configuration has `output_dir: ~/archives/telegram`
- **THEN** the skill stops, names `output_dir`, asks for an absolute or workspace-relative path, and calls no tool

#### Scenario: Gone media leaves the pending list

- **WHEN** the index holds `pending_media` `[7100, 7300]` for a chat and the call returns `media_gone_ids` `[7100]` and `media_failed_ids` `[7300]`
- **THEN** the index holds `pending_media` `[7300]` for that chat after the run

#### Scenario: An unasked cache archive during a run

- **WHEN** a chat's call returns a manifest with `source` `local-cache` that the user did not ask for
- **THEN** the skill archives no further chat in that run and keeps the chat's `pending_media`

##### Example: with and without the line of the sync process

The configuration lists two chats, and the index holds `pending_media` `[7100]` for the first.

| Result of the first chat | The second chat | `pending_media` of the first afterwards |
| --- | --- | --- |
| from the local cache, with the line `The sync process did not run this` | not archived | `[7100]` |
| from the local cache, without such a line, because another session took TDLib | not archived | `[7100]` |
