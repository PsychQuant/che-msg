## MODIFIED Requirements

### Requirement: archive-telegram end-of-run check and report

After all calls, the skill SHALL check, for each manifest, for the files in `files` together with `newest_message_file`, that each exists and its leading frontmatter `chat_id` equals the chat's id, and that when `newest_message_id` is not null the line `<!-- msg:<newest_message_id> -->` is present in `newest_message_file` — using searches that report only which files match, never the matching text; a failed check SHALL be reported for that chat and SHALL keep its bookmark unchanged. The skill SHALL report per chat the label or `chat_id`, the new message count, the media count, the number of blocks written earlier from the local cache that this call upgraded (`upgraded_messages`, when it is greater than zero), the media downloaded, skipped (with sizes), failed, and no longer retried because the message no longer exists (the length of `media_gone_ids`, when the manifest has it), the number of messages skipped for lack of a date (`undated_messages_skipped`, when it is greater than zero), whether the bookmark advanced and why not, and any stop reason. When a manifest's `warning` names a git work tree, the skill SHALL report that work tree for the chat, saying that whether git ignores its files there was not checked and that they could be committed, unless the skill's own check before the run found `output_dir` inside that same work tree and git ignoring files under it; only then SHALL it leave the warning out. When the source was `local-cache`, the report SHALL say that the blocks written are provisional and a later run through TDLib replaces them. The report SHALL NOT quote message text, captions or sender names.

#### Scenario: Report after a rate-limited chat

- **WHEN** one listed chat stops with `stopped_reason: "flood_wait"` and `retry_after_seconds: 420`
- **THEN** the report states that chat's bookmark did not advance, names the 420-second wait, and suggests re-running later

#### Scenario: Re-run after an unsafe run

- **WHEN** a chat's previous run wrote messages up to 9100 but did not move the bookmark, and this run reads the same range with nothing new, returning `files: []`, `newest_message_id` 9100 and `newest_message_file` `777/2026-10-11.md`
- **THEN** the check finds the anchor of 9100 in `777/2026-10-11.md` and, with `bookmark_safe: true`, the bookmark moves to 9100

#### Scenario: Listed file missing

- **WHEN** a manifest lists `777/2026-10-11.md` but the file does not exist after the run
- **THEN** the report names the missing file for chat 777 and that chat's bookmark is not advanced

#### Scenario: Report names media that is gone

- **WHEN** a chat's call returns `media_gone_ids` `[7100]`
- **THEN** the report for that chat says one media item is no longer retried because its message no longer exists

#### Scenario: Report after an upgrade

- **WHEN** a chat's call through TDLib returns `upgraded_messages: 12` and `new_messages: 0`
- **THEN** the report for that chat says 12 blocks written earlier from the local cache were replaced, and the files in `files` pass the end-of-run check like any other written file

#### Scenario: Archive in a work tree the git check did not cover

- **WHEN** a manifest's `warning` names a work tree other than the one the skill's git check found around `output_dir`, or the check found none
- **THEN** the report for that chat names the work tree and says that its files could be committed there, and the end-of-run check and the bookmark follow the same rules as without the warning

##### Example: which git warnings are reported

- **GIVEN** chat 777 and `out` as `output_dir`, with the layouts below
- **WHEN** `/archive-telegram` runs and the tool writes `out/777/2026-10-11.md`
- **THEN** the warning names the work tree below, and is reported exactly where git would commit that file

| Layout | The git check finds | The warning names | Reported |
| --- | --- | --- | --- |
| `out` in no repository, `out/777` a link to `project/notes`, `project` a repository without an ignore rule | no repository | `project` | yes |
| `out` in no repository, `out/777` a repository | no repository | `out/777` | yes |
| `out` ignored by the repository it is in, `out/777` a repository | the outer repository | `out/777` | yes |
| `out` ignored by the repository it is in | that repository | that repository | no |
