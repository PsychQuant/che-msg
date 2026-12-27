## ADDED Requirements

### Requirement: An archive leaves out messages that were not sent

`archive_chat_to_markdown` SHALL NOT write a message in range that carries `sending_state`, as "Messages that were not sent are marked" of the `telegram-history-export` capability defines it: one that is still being sent (`pending`) or whose sending failed (`failed`). It SHALL download no media for such a message, SHALL count it in `unsent_messages_skipped` and in no other count, and SHALL NOT give its id as `newest_message_id`. The same holds for an archive from the local cache, which stores failed messages but none that is still being sent. A block that an earlier version of the tool wrote for such a message SHALL be kept, like any other block. The tool's description SHALL say that such messages are left out.

#### Scenario: Failed file in the archived range

- **WHEN** the range holds messages that had not reached Telegram
- **THEN** only the messages Telegram has are written, and the newest of them is `newest_message_id`

##### Example: what a run leaves out

- **GIVEN** bookmark 9000, and TDLib synced

| Messages above the bookmark | Written | `unsent_messages_skipped` | `newest_message_id` | `bookmark_safe` | `bookmark_unsafe_reason` |
| --- | --- | --- | --- | --- | --- |
| 9100 | 9100 | absent | 9100 | true | — |
| 9100, 9200 failed, 9300 | 9100, 9300 | 1 | 9300 | true | — |
| 9200 failed | none | 1 | null | true | — |
| 9100, 9200 pending | 9100 | 1 | 9100 | false | pending-message |
| 9100, 9200 pending, 9300 | 9100, 9300 | 1 | 9300 | false | pending-message |
| 9100, 9200 failed, 9300 pending | 9100 | 2 | 9100 | false | pending-message |

#### Scenario: Failed message in the local cache

- **WHEN** another process holds TDLib and the cache stores a message as failed
- **THEN** the archive from the local cache leaves it out and counts it

##### Example: a cached failed message is not archived

- **GIVEN** a chat whose cache holds message 5242880, which was sent, and message 6291456, stored as failed
- **WHEN** the chat is archived from the local cache
- **THEN** only 5242880 is written, and the manifest has `new_messages: 1`, `unsent_messages_skipped: 1`, `newest_message_id: 5242880` and `bookmark_unsafe_reason: "local-cache"`

## MODIFIED Requirements

### Requirement: Content-free manifest

A successful call SHALL return a single JSON object with the fields `files` (paths, relative to `output_dir`, of the day files this call added messages to or upgraded blocks in), `new_messages`, `media_messages` (the number of new messages whose type carries a file), `upgraded_messages` (the number of provisional blocks this call replaced; upgraded messages are not counted in `new_messages` or `media_messages`), `newest_message_id` (the largest message id archived in this call, or null), `newest_message_file` (the path, relative to `output_dir`, of the day file holding that message whether or not this call wrote it; null exactly when `newest_message_id` is null), `source` (`tdlib` or `local-cache`), `complete` and `bookmark_safe`. When `complete` is false the object SHALL include `stopped_reason`, and when `bookmark_safe` is false it SHALL include `bookmark_unsafe_reason`. The object SHALL also include `media_downloaded` (the number of media files saved by this call), `media_skipped` (a list of `{"message_id","size"}` for files over `max_media_bytes`), `media_failed_ids` (message ids whose download failed, each listed once, without ids whose retry succeeded in the same call and without ids listed in `media_gone_ids`), `media_pending_local_cache` (the number of media messages that could not be downloaded because the source is the local cache), `undated_messages_skipped` (the number of messages in range that were not written because the source gave them no date), `unsent_messages_skipped` (the number of messages in range left out because they had not reached Telegram) only when it is not zero, and, when `retry_media_message_ids` was given with at least one id and the source is `tdlib`, `media_retried_ids` and `media_gone_ids` (listed ids whose message no longer exists, as defined by the media retry rule). The result SHALL NOT contain message text, captions, file names or sender names.

#### Scenario: Manifest after a first run

- **WHEN** a first run archives 120 messages over 3 days, 4 of them photos, with TDLib synced
- **THEN** the result is `{"files":["777/2026-10-09.md","777/2026-10-10.md","777/2026-10-11.md"],"newest_message_file":"777/2026-10-11.md","new_messages":120,"media_messages":4,"upgraded_messages":0,"media_downloaded":4,"media_skipped":[],"media_failed_ids":[],"media_pending_local_cache":0,"undated_messages_skipped":0,"newest_message_id":<id>,"source":"tdlib","complete":true,"bookmark_safe":true}`

#### Scenario: Manifest after unsent messages were left out

- **WHEN** a run leaves out messages that had not reached Telegram
- **THEN** the manifest says how many

##### Example: the count is there only when it is not zero

| Messages in range that had not reached Telegram | `unsent_messages_skipped` |
| --- | --- |
| none | absent |
| one failed | 1 |
| one failed, one still being sent | 2 |

---
### Requirement: Bookmark safety

`bookmark_safe` SHALL be true only when all of the following hold: paging reached the bound (the `after_message_id`, the start of `since_date`, or the beginning of the chat history); the source is `tdlib`; TDLib reported `connectionStateReady` at the end of the call; and no message the call left out was still being sent. Otherwise it SHALL be false with `bookmark_unsafe_reason` set to the first that applies of `incomplete`, `local-cache`, `not-synced` and `pending-message`.

A message that is still being sent has a temporary id, which changes once it is sent. Telegram gives the new id when it accepts the message, which can be before it accepted messages the call has already archived, so the new id can be below `newest_message_id`, and a bookmark there would hide the message from every later run. With the old bookmark, the next run reads the range again and finds the message under its new id. A message whose sending failed SHALL NOT make the bookmark unsafe: sending it again creates a new message, which Telegram accepts after the call and gives an id above every message the call archived.

#### Scenario: TDLib not synced

- **WHEN** the call completes paging while TDLib reports `connectionStateUpdating`
- **THEN** `bookmark_safe` is false and `bookmark_unsafe_reason` is `not-synced`

##### Example: bookmark safety table

| Paging reached the bound | Source | Connection state at end | Left out while being sent | `bookmark_safe` | `bookmark_unsafe_reason` |
| --- | --- | --- | --- | --- | --- |
| yes | tdlib | connectionStateReady | no | true | — |
| yes | tdlib | connectionStateReady | yes | false | pending-message |
| no | tdlib | connectionStateReady | either | false | incomplete |
| yes | tdlib | connectionStateUpdating | either | false | not-synced |
| yes | local-cache | — | either | false | local-cache |

#### Scenario: Message still being sent

- **WHEN** a run left out a message that was still being sent, and the message is sent before the next run
- **THEN** the next run, with the bookmark the first one kept, archives it under its new id

##### Example: a file sent between two runs

- **GIVEN** bookmark 9000 and the messages 9100, 9150 (still being sent) and 9300
- **WHEN** a run archives chat 777, message 9150 is sent and becomes 9250, and a second run uses bookmark 9000 again
- **THEN** the first run archives 9100 and 9300 with `newest_message_id` 9300 and `bookmark_safe` false, and the second adds 9250 with `bookmark_safe` true
- **AND** the day file holds 9100, 9250 and 9300, and never held 9150

---
### Requirement: archive-telegram end-of-run check and report

After all calls, the skill SHALL check, for each manifest, for the files in `files` together with `newest_message_file`, that each exists and its leading frontmatter `chat_id` equals the chat's id, and that when `newest_message_id` is not null the line `<!-- msg:<newest_message_id> -->` is present in `newest_message_file` — using searches that report only which files match, never the matching text; a failed check SHALL be reported for that chat and SHALL keep its bookmark unchanged. The skill SHALL report per chat the label or `chat_id`, the new message count, the media count, the number of blocks written earlier from the local cache that this call upgraded (`upgraded_messages`, when it is greater than zero), the media downloaded, skipped (with sizes), failed, and no longer retried because the message no longer exists (the length of `media_gone_ids`, when the manifest has it), the number of messages skipped for lack of a date (`undated_messages_skipped`, when it is greater than zero), the number of messages left out because they had not reached Telegram (`unsent_messages_skipped`, when the manifest has it), whether the bookmark advanced and why not, and any stop reason. When a manifest's `warning` names a git work tree, the skill SHALL report that work tree for the chat, saying that whether git ignores its files there was not checked and that they could be committed, unless the skill's own check before the run found `output_dir` inside that same work tree and git ignoring files under it; only then SHALL it leave the warning out. When the source was `local-cache`, the report SHALL say that the blocks written are provisional and a later run through TDLib replaces them. The report SHALL NOT quote message text, captions or sender names.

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

#### Scenario: Report after a message that was still being sent

- **WHEN** a chat's call returns `unsent_messages_skipped: 1` and `bookmark_unsafe_reason: "pending-message"`
- **THEN** the report for that chat says one message was not written because it had not reached Telegram, that the bookmark did not advance, and to run again once the message is sent or has failed
