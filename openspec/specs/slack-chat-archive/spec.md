# slack-chat-archive Specification

## Purpose

The `archive_conversation_to_markdown` tool, which writes a Slack conversation into one markdown file per local day in the same layout as the `telegram-chat-archive` capability. It exists so that Slack and Telegram archives can be read and processed the same way, while covering what is specific to Slack: message timestamps as identifiers, thread replies and file attachments.

## Requirements

### Requirement: Slack archive tool parameters

The server SHALL expose an MCP tool `archive_conversation_to_markdown` with the workspace selection of the `slack-mcp-tools` capability, a required string `conversation_id`, a required string `output_dir`, an optional string `after_ts`, an optional string `since_date` in the form `YYYY-MM-DD`, an optional string `utc_offset` in the form `+HH:MM` or `-HH:MM` and at most 18:00 either way, and an optional integer `thread_lookback_days` from 0 to 365 with default 30. `output_dir` SHALL be an absolute path, and SHALL be refused, before Slack is called and before anything is created, when any component of it is `.claude`, compared without regard to letter case, in the path as given or in the path its existing part leads to with symbolic links resolved; no other directory name is refused. When the archive directory is inside a git work tree, which means that it or a directory above it, symbolic links resolved, holds a directory or file named `.git`, the archive SHALL be written as usual and every result that is not an error SHALL have a `warning` naming that work tree and asking to make sure that git ignores the archive; otherwise the result SHALL have no `warning`. When both `after_ts` and `since_date` are given, `after_ts` SHALL take precedence. When `utc_offset` is absent, the offset recorded in the conversation's existing day files under `output_dir` SHALL be used, and the server's local offset at the time of the call only when there is no day file; `since_date` SHALL start at midnight at the offset used, and the result SHALL report it. A given `utc_offset` that differs from the recorded one SHALL be refused with a message naming both. Without `utc_offset`, a first day file that is not a regular file, a day file without a readable offset, or day files recording different offsets SHALL be refused with a message naming the file. These refusals SHALL come before Slack is called. An invalid argument SHALL produce `isError: true` with a message naming the argument and SHALL NOT write any file.

#### Scenario: Relative output directory is refused

- **WHEN** the tool is called with `output_dir` `archives/slack`
- **THEN** the result has `isError: true`, the message names `output_dir`, and no file is written

#### Scenario: The clock changes after the first archive

- **WHEN** a conversation was archived without `utc_offset` while the server was at one offset, and the tool is called without `utc_offset` while the server is at another
- **THEN** the call succeeds at the offset the day files record

##### Example: archived in summer, called again in winter

- **GIVEN** a first call without `utc_offset` while the server is at `+02:00`, which wrote `2026-10-20.md`
- **WHEN** the tool is called without `utc_offset` while the server is at `+01:00`, and Slack has a new message `1793658600.000100` (00:30 on 2026-11-03 at `+02:00`)
- **THEN** the message is written to `2026-11-03.md` with the time `00:30` and `utc_offset` `+02:00`, and the result's `utc_offset` is `+02:00`

##### Example: which offset a call uses

| `utc_offset` given | Recorded in the day files | Server | Outcome |
| --- | --- | --- | --- |
| absent | `+08:00` | `+01:00` | archives at `+08:00` |
| absent | no day file | `+01:00` | archives at `+01:00` |
| `+08:00` | `+08:00` | `+01:00` | archives at `+08:00` |
| `+05:30` | no day file | `+01:00` | archives at `+05:30` |
| `+01:00` | `+08:00` | `+01:00` | refused, naming `utc_offset`, `+01:00` and `+08:00` |

##### Example: a since_date range continued in winter

- **GIVEN** a call with `since_date` `2026-10-20` and no `utc_offset` while the server is at `+02:00`, stopped by the page limit after writing down to `1792503600.000100`
- **WHEN** the same call is made while the server is at `+01:00`
- **THEN** the history is requested with `oldest` `1792447200` (midnight at `+02:00`) and `latest` `1792503600.000100`, so the range continues

#### Scenario: Day files whose offset cannot be used

- **WHEN** the tool is called without `utc_offset` and the existing day files do not all record one same readable offset
- **THEN** the result has `isError: true`, names the day file, Slack is not called, and no file is written

##### Example: day files refused without utc_offset

| Day files | Refused naming |
| --- | --- |
| `2026-10-20.md` without `utc_offset` | `2026-10-20.md`, no readable `utc_offset` |
| `2026-10-20.md` at `+02:00`, `2026-10-21.md` without `utc_offset` | `2026-10-21.md`, no readable `utc_offset` |
| `2026-10-20.md` at `+02:00`, `2026-10-30.md` at `+01:00` | both files and both offsets |

#### Scenario: Output directory inside a .claude directory

- **WHEN** the tool is called with an `output_dir` that is, is inside or leads into a directory named `.claude`
- **THEN** the result has `isError: true`, the message names `output_dir` and `.claude`, Slack is not called, and nothing is created

##### Example: which output directories are refused

| `output_dir` under a scratch directory | Outcome |
| --- | --- |
| `project/.claude` | refused |
| `project/.claude/rules/slack` | refused |
| `project/.Claude/slack` | refused |
| `link/slack`, where `link` is a symbolic link to `project/.claude/rules` | refused |
| `project/.claude-archive/slack` | archived |
| `project/claude/slack` | archived |

#### Scenario: Output directory inside a git work tree

- **WHEN** the tool is called with an `output_dir` inside a git work tree
- **THEN** the day files are written, and the result has a `warning` that names the work tree

##### Example: which archives get a warning

| Under a scratch directory | `output_dir` | `warning` |
| --- | --- | --- |
| `project/.git` is a directory | `project/notes/slack` | names `project` |
| `project/.git` is a file, as in a linked work tree | `project/notes/slack` | names `project` |
| `project/.git` is a directory, `link` is a symbolic link to `project/notes` | `link/slack` | names `project` |
| there is no `.git` | `project/notes/slack` | absent |

---
### Requirement: Slack day file format

The tool SHALL write each archived message into `<output_dir>/<team_id>/<conversation_id>/<YYYY-MM-DD>.md`, where the date is the message's local date at the effective `utc_offset`. Each file SHALL begin with a YAML frontmatter block holding `team_id`, `conversation_id`, `date` and `utc_offset`. Each message SHALL be written as a line `<!-- msg:<ts> -->`, then a header line, then the converted body and a blank line. The header SHALL be `**<HH:mm> <sender>**：` for a top-level message and `**<HH:mm> <sender>** ↳ thread:<parent_ts>：` for a thread reply. The sender SHALL be `我` for the user's own messages, the display name when one is known, `Bot <bot_id>` for a bot message, and `User <user_id>` otherwise. A body line that begins with `<!--`, or that begins with `**` followed by a time, SHALL be written with a leading backslash, and a line break in a sender name SHALL be written as a space. Directories the tool creates SHALL have mode 0700 and day files mode 0600.

#### Scenario: Reply lands in its own day

- **WHEN** a parent message `1793451600.000100` was posted on 2026-10-31 and its reply `1793494800.000200` on 2026-11-01, both at +08:00
- **THEN** the reply is written in `2026-11-01.md` under the header `↳ thread:1793451600.000100`, and `2026-10-31.md` holds the parent unchanged

##### Example: day file

- **GIVEN** workspace `T01`, conversation `C01`, `utc_offset` `+08:00`, a message `1793498700.000100` from `Alex` with text `hello` at 10:05 on 2026-11-01, and the user's own reply `1793498820.000200` in that thread at 10:07
- **WHEN** the tool archives them
- **THEN** `T01/C01/2026-11-01.md` contains, after the frontmatter, `<!-- msg:1793498700.000100 -->`, `**10:05 Alex**：`, `hello`, a blank line, `<!-- msg:1793498820.000200 -->`, `**10:07 我** ↳ thread:1793498700.000100：` and the reply text


<!-- @trace
source: add-che-slack-mcp
updated: 2026-10-31
code:
  - .agents/skills/spectra-ingest/SKILL.md
  - .agents/skills/spectra-drift/SKILL.md
  - .agents/skills/spectra-archive/SKILL.md
  - AGENTS.md
  - .agents/skills/spectra-commit/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - CLAUDE.md
  - .agents/skills/spectra-review/SKILL.md
  - che-msg.code-workspace
  - .agents/skills/spectra-propose/SKILL.md
  - .agents/skills/spectra-audit/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-analyze/SKILL.md
  - .agents/skills/spectra-verify/SKILL.md
-->

---
### Requirement: Slack markup conversion

The body SHALL be the message text with Slack markup converted to markdown: a user mention `<@U123>` becomes `@` followed by that user's display name, or `@U123` when unknown; a channel mention `<#C123|general>` becomes `#general`; a link `<https://x.example|label>` becomes `[label](https://x.example)`; a bare link `<https://x.example>` becomes `https://x.example`; and the entities `&amp;`, `&lt;` and `&gt;` become `&`, `<` and `>`. Each file attached to a message SHALL be appended on its own line as `[file: <name>](<permalink>)`. The tool SHALL NOT download files.

#### Scenario: Mixed markup

- **WHEN** a message's text is `<@U9> see <#C7|general> and <https://x.example|the doc> &amp; more` and `U9` resolves to `Kim`
- **THEN** the body is `@Kim see #general and [the doc](https://x.example) & more`

##### Example: conversion cases

| Slack text | Markdown body |
| --- | --- |
| `<@U9>` with `U9` unknown | `@U9` |
| `<#C7\|general>` | `#general` |
| `<https://x.example>` | `https://x.example` |
| `a &lt; b` | `a < b` |
| message with file `plan.pdf`, permalink `https://t.slack.com/files/U9/F1/plan.pdf` and no text | `[file: plan.pdf](https://t.slack.com/files/U9/F1/plan.pdf)` |


<!-- @trace
source: add-che-slack-mcp
updated: 2026-10-31
code:
  - .agents/skills/spectra-ingest/SKILL.md
  - .agents/skills/spectra-drift/SKILL.md
  - .agents/skills/spectra-archive/SKILL.md
  - AGENTS.md
  - .agents/skills/spectra-commit/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - CLAUDE.md
  - .agents/skills/spectra-review/SKILL.md
  - che-msg.code-workspace
  - .agents/skills/spectra-propose/SKILL.md
  - .agents/skills/spectra-audit/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-analyze/SKILL.md
  - .agents/skills/spectra-verify/SKILL.md
-->

---
### Requirement: Incremental archive and manifest

The tool SHALL keep `<output_dir>/<team_id>/<conversation_id>/manifest.json` holding the newest archived top-level `ts`, the newest archived reply `ts` per thread parent within the lookback window, the time of the last run, and message counts, and no message text, sender name or file name. Without `after_ts` and `since_date`, a run SHALL write only top-level messages newer than the manifest's newest top-level `ts`. When `thread_lookback_days` is greater than 0, the run SHALL also list the top-level messages inside the lookback window, only to read their `latest_reply` for the "Thread replies and lookback" requirement, and SHALL NOT write those listed messages again. Listing the lookback window SHALL NOT by itself make `complete` false: a run whose walk has reached its lower bound and that stops at the per-call page limit while still listing the window SHALL report `complete` as if the listing had finished. Every result SHALL report `lookback_complete`: true when the walk listed everything down to the start of the lookback window, or down to its lower bound when the window starts later or is 0 days, and false otherwise. When `lookback_complete` is false and `complete` is true, the result SHALL say that the thread parents in the rest of the window were not checked for new replies and that a smaller `thread_lookback_days` lists fewer messages. A message whose `<!-- msg:<ts> -->` block is already in its day file SHALL be left unchanged when it is archived again, as telegram-chat-archive does: the day file keeps what was archived first, so an edited message keeps its archived text and a renamed sender keeps the archived name, and running the tool twice leaves every day file byte-identical. A message not yet in its day file SHALL be inserted in `ts` order. Slack's `has_more: true` without a next cursor SHALL be treated as a walk that stopped before its lower bound, for the history and for a thread's replies, so that the newest top-level `ts` and a reply bookmark never move past messages not read. When the history walk has already listed a message below its lower bound, so that only the lookback window is left, the walk SHALL end as it does at the per-call page limit inside the window: `complete` keeps its value and `lookback_complete` is false. When a run stops before its walk reaches its lower bound, because of the per-call page limit, the request budget, a rate limit or any other error, the manifest SHALL record where that walk continues: the newest top-level `ts` the walk started from and the oldest top-level `ts` it wrote. The next run SHALL first continue that walk below the recorded oldest `ts`, passing it to Slack as `latest`, down to the lower bound, and only when the walk reaches the lower bound SHALL the manifest's newest top-level `ts` advance, to the newest `ts` of that walk. A run SHALL NOT advance the newest top-level `ts` past messages it has not read. When `after_ts` or `since_date` is given, the run SHALL advance the newest top-level `ts` only when that lower bound is at or before the existing newest top-level `ts`, or when there is none, and only once its walk reaches that lower bound; a range that starts after the bookmark SHALL leave the bookmark unchanged. An explicit range whose walk stops before its lower bound SHALL be recorded together with that lower bound, and a later call with the same `after_ts` or `since_date` SHALL continue below where it stopped. The call whose walk reaches that lower bound SHALL report `complete: false` and keep the record with the newest top-level `ts` the range has written; the next call with the same lower bound SHALL write only messages newer than that `ts`, and once it reaches it and no thread is recorded as cut SHALL drop the record and report `complete: true`. While a thread is recorded as cut, the record SHALL be kept with the newest top-level `ts` the range has written, and a call whose walk reaches its lower bound without such a record SHALL record the range the same way, so that no later call with that lower bound reads the range, and the threads already finished in it, again. A call with another lower bound SHALL neither continue nor drop the record, and SHALL replace it only when its own walk stops before its lower bound or a thread is still recorded as cut when it ends.

#### Scenario: Second run with no new messages

- **WHEN** the tool archives `C01` and then runs again with no new messages or replies
- **THEN** every day file is byte-identical after the second run and the manifest records the second run's time

#### Scenario: Edited message keeps its archived text

- **WHEN** a message's block was archived with the text `before`, Slack now returns that message edited to `after`, and a call archives it again
- **THEN** the block still holds `before` and the day file is byte-identical to what it was

#### Scenario: has_more without a cursor does not move the bookmark

- **WHEN** a history page answers `has_more: true` with no `next_cursor`
- **THEN** the run reports `complete: false`, records where the walk continues, and leaves the manifest's newest top-level `ts` unchanged

#### Scenario: Busy lookback window does not keep complete false

- **WHEN** the manifest has a newest top-level `ts`, 10 top-level messages are newer than it, 12000 older top-level messages fall inside the 30-day lookback window, and no thread is recorded as cut
- **THEN** the call writes the 10 messages, stops listing the window at the page limit, moves the manifest's newest top-level `ts` to the newest of the 10, records no continuation, and reports `complete: true` and `lookback_complete: false` with a note about `thread_lookback_days`

#### Scenario: Explicit range newer than the bookmark keeps the bookmark

- **WHEN** the manifest's newest top-level `ts` is `1789995600.000100` (2026-09-21 21:00 at +08:00) and a call gives `since_date` `2026-10-25` with `utc_offset` `+08:00`
- **THEN** messages from 2026-10-25 on are written and the manifest's newest top-level `ts` is still `1789995600.000100`

#### Scenario: Explicit range continues on the next call

- **WHEN** a call with `since_date` `2026-01-01` on a conversation with 15000 top-level messages since then stops at the 50-page limit after writing the newest 10000
- **THEN** a second call with the same `since_date` requests only history older than the oldest message written, writes the remaining 5000 and reports `complete: false`, and a third call with the same `since_date` requests only history newer than the newest message the first call wrote and reports `complete: true`

#### Scenario: Unfinished walk continues on the next call

- **WHEN** a first archive of a conversation with 12000 top-level messages stops at the 50-page limit after writing the newest 10000
- **THEN** the manifest records the oldest written `ts` as the point to continue from and leaves the newest top-level `ts` unset, and the next call requests only history older than that `ts`, writes the remaining 2000, and then sets the newest top-level `ts` to the newest of the 12000

#### Scenario: An error after the first page

- **WHEN** a history page was merged into the day files and the next request fails, whatever the error
- **THEN** the manifest records the oldest written `ts` as the point to continue from, and the next call requests only history older than that `ts`

##### Example: four errors on page 2

- **GIVEN** a first archive whose page 1 holds `1793498700.000100` and page 2 `1793494800.000100`
- **WHEN** the request for page 2 fails with a network error, a cancellation, `invalid_auth` or `internal_error`
- **THEN** the result has `isError: true`, names that error and says that 1 message written is kept, the manifest records `1793498700.000100` as the point to continue below and no newest top-level `ts`, and the next call sends `latest` `1793498700.000100`, writes `1793494800.000100` and sets the newest top-level `ts` to `1793498700.000100`

#### Scenario: A range whose threads are cut in different calls

- **WHEN** an explicit range older than the lookback window holds threads of unequal length, so that one is read to its end by a call that cuts another
- **THEN** calling the tool with the same lower bound until `complete` is true ends, a thread read to its end is not read again, and every message is written once

##### Example: threads of 1, 1, 2, 12 and 6 replies

- **GIVEN** five thread parents 60 days old with 1, 1, 2, 12 and 6 replies, newest first, reply pages of one reply, and an `after_ts` below them
- **WHEN** the tool is called with that `after_ts` until `complete` is true
- **THEN** a budget of 10 requests takes 4 calls and the default budget 3, which read 14, 6 and 2 reply pages, and the manifest then records no range

---
### Requirement: Thread replies and lookback

For each thread parent fetched in the run, and for each thread parent whose `ts` is within the last `thread_lookback_days` days and whose `latest_reply` is newer than the reply `ts` recorded in the manifest, the tool SHALL fetch the replies with `conversations.replies` and archive the ones not yet written, except that a thread remembered as empty is not asked for (requirement "Work remembered between calls"). When the manifest records a reply `ts` for that parent, the replies SHALL be requested starting after it, passing it to Slack as `oldest`, so that a thread longer than one call's reply page limit is archived over successive calls. A thread whose replies were cut short by that limit, or by the request budget, SHALL keep its reply bookmark in the manifest whatever its parent's age, and later runs SHALL continue it until all its replies are written, also when the parent is older than the lookback window or `thread_lookback_days` is 0; while such a thread remains, a run SHALL report `complete: false`. This holds also when a rate limit, a cancellation or another error then stops the run: each thread whose replies were written before the stop SHALL be recorded with the newest reply written, and as cut when it was cut short. A thread stopped while the names its replies need are looked up SHALL have the replies before that one written, and SHALL be recorded as cut after them. A run the page limit or the request budget stops SHALL record the reply bookmark of every thread it read, as a run that was not stopped does. A thread whose parent Slack answers `thread_not_found` for when it is continued SHALL leave the manifest's record of cut threads, and the call SHALL NOT be an error. Otherwise, replies to thread parents older than the lookback window SHALL NOT be fetched. A thread parent listed only for the lookback window SHALL have its replies fetched only when its block is already in its day file or the thread is recorded as cut; a parent that was never archived, for example because an earlier call started at `since_date` or `after_ts` after it, SHALL NOT have its replies fetched. A reply that was also sent to the conversation appears in the history among its top-level messages and SHALL be archived with them, as a reply block, whether or not its parent is archived.

#### Scenario: Late reply outside the window is not fetched

- **WHEN** `thread_lookback_days` is 30 and a thread whose parent is 45 days old receives a new reply
- **THEN** the run does not call `conversations.replies` for that parent and the reply is not archived

#### Scenario: Long thread outside the window continues

- **WHEN** on a first archive with `thread_lookback_days` 30 a parent posted 60 days ago has 1300 replies
- **THEN** the first call archives 1000 of them and reports `complete: false`, and the next call archives the remaining 300 although the parent is outside the window

#### Scenario: Thread cut before a rate limit continues

- **WHEN** on a first archive with `thread_lookback_days` 30 a parent posted 60 days ago has 1300 replies, its first 1000 are written, and a rate limit then stops the run on a later history page
- **THEN** the manifest records that thread as cut with its 1000th reply, and the calls that follow archive the remaining 300 although the parent is outside the window and below the point the walk continues from

#### Scenario: Lookback skips a parent that was never archived

- **WHEN** a first call archived with `since_date` `2026-10-25` and the next call without `since_date` lists, inside its lookback window, a thread parent posted on 2026-10-20 that has replies
- **THEN** no reply of that parent is fetched or written

#### Scenario: Cut thread whose parent is gone is dropped

- **WHEN** a thread recorded as cut is continued and Slack answers `thread_not_found` for its parent
- **THEN** the call is not an error, the thread is no longer recorded as cut, and later calls do not ask for it

#### Scenario: Long thread continues on the next call

- **WHEN** a thread inside the lookback window has 1300 replies and one call reads at most 1000 replies of a thread
- **THEN** the first call archives replies up to the 1000th and records its `ts`, and the next call requests only replies after that `ts` and archives the remaining 300

#### Scenario: Budget used up inside the lookback window

- **WHEN** a run has written every message above its lower bound and uses up its request budget while reading threads of the lookback window
- **THEN** the threads it read keep their new reply bookmarks, the result keeps `complete` as it is, has `lookback_complete: false` and `stopped_reason` `request_budget`, and says that the next call without `after_ts` and `since_date` goes on with the rest of the window

##### Example: three archived threads with new replies and a budget of 3

- **GIVEN** three archived thread parents inside the window, each with one reply newer than its bookmark, and a budget of 3 requests
- **WHEN** the tool is called until a result has `complete` and `lookback_complete` true
- **THEN** the first call reads the replies of the newest parent only and reports `complete: true` and `lookback_complete: false`, and the two calls after it read one parent each

#### Scenario: A call cancelled inside one thread

- **WHEN** a call is cancelled while it looks up the name of a reply's sender, after the names for earlier replies of that thread were found
- **THEN** the parent and those earlier replies are written, each with its sender's name, the thread is recorded as cut after the newest of them, and the next call goes on with the reply after it

##### Example: a thread with 40 senders and calls cancelled at request 12

- **GIVEN** a first archive of one parent with 40 replies, each from another sender
- **WHEN** a call is cancelled at its 12th request, after 1 history page, the parent's sender, 1 reply page and 8 of the senders
- **THEN** the parent and 8 replies are written, the manifest records the thread as cut with its 8th reply, and calling again, cancelled at the 12th request each time, ends with all 41 messages written once

---
### Requirement: Archive concurrency and partial progress

Two calls archiving the same `conversation_id` of the same workspace into the same `output_dir` SHALL NOT run at the same time: the second SHALL fail with `isError: true` saying another archive of that conversation is running, and SHALL NOT write any file. When the client gives up on a `rateLimited` error during a run, the tool SHALL keep every day file written so far, SHALL leave the manifest's newest top-level `ts` unchanged, because Slack lists messages newest first and the unread range below the written ones would otherwise be skipped for good, SHALL record the oldest top-level `ts` written as the point the next run continues below (requirement "Incremental archive and manifest"), and SHALL return a result that is not an error and reports that the run stopped early, how many messages were written, and that calling the tool again continues from there. The manifest SHALL be written after every history page and every continued thread merged into the day files when that moved what the next run continues from, so that a run ended at any later moment, by an error or by the end of the process, leaves the same record as a rate limit there. A run ended by an error before that SHALL leave the manifest as it was. The names a message needs, its sender's and those of the users it mentions, SHALL be looked up when the message is read, before the next message or thread is asked for, so that writing what was read needs no request. An error from Slack or the network, a rate limit or a cancellation part way through a page or a thread SHALL NOT keep the messages and replies read before it from being written and recorded, and after a cancellation no request SHALL be sent for that. A message whose names could not all be looked up, because an error, a rate limit or a cancellation came first, SHALL NOT be written; the names found for it are used by the next calls to the same server process (requirement "Work remembered between calls"). When writing the messages of a history page or a continued thread stops at a day file or manifest that cannot be read or written, the day files written before it SHALL stay, and that page or thread, with the replies read for it, SHALL NOT be recorded, so that the next call reads it again. An error other than a rate limit, a cancelled call and a day file or manifest that cannot be read or written included, SHALL remain an error result, and when the run had archived something the message SHALL say how many messages were written and whether calling the tool again continues from there.

#### Scenario: Rate limit stops a run midway

- **WHEN** the manifest's newest top-level `ts` is `1793451600.000100`, a run has written messages down from `1793498700.000100`, and the client then throws `rateLimited` before the walk reaches `1793451600.000100`
- **THEN** the written day files remain, the manifest's newest top-level `ts` is still `1793451600.000100`, the manifest records `1793498700.000100` as the point the next run continues below, and the result says the run stopped early and can be resumed

#### Scenario: The process ends during a run

- **WHEN** the server process ends while a history page is being read, after earlier pages of that walk were merged
- **THEN** the manifest on disk records where the walk continues below those pages, and the next call continues there

##### Example: the manifest while page 3 is read

- **GIVEN** a first archive of 3 pages holding `1793498700.000100`, `1793498640.000100` and `1793498580.000100`
- **WHEN** page 3 is requested
- **THEN** the manifest already records a walk from `1793498700.000100` to continue below `1793498640.000100`, with no newest top-level `ts`

#### Scenario: A day file cannot be used after the first page

- **WHEN** a history page was merged into the day files, and the day file for a message of the next page cannot be used
- **THEN** the result has `isError: true`, names that file, says how many messages were written and that calling the tool again continues from there, and the next call, with the file moved aside, continues below the first page

##### Example: two day files that cannot be used

- **GIVEN** a first archive whose page 1 holds `1793498700.000100` and page 2 `1793412300.000100`, and `2026-10-31.md` made during the call as a directory, or as a file that is not UTF-8 text
- **WHEN** the tool is called, the file is removed, and the tool is called again
- **THEN** the first result names `2026-10-31.md` and says that 1 message written is kept and that calling again continues from there, and the second call sends `latest` `1793498700.000100` and writes the other message

#### Scenario: A day file cannot be used inside the first page

- **WHEN** a first archive reads one history page with messages of several days, and the day file of one of those days cannot be used
- **THEN** the day files of the days before it are written, no manifest is written, the result has `isError: true`, names that file and says how many messages were written and that calling the tool again reads the same range again, and the next call, with the file moved aside, writes the messages left

##### Example: the newest of three days cannot be written

- **GIVEN** a first archive whose only page holds `1793498700.000100`, `1793412300.000100` and `1793325900.000100`, and `2026-11-01.md` made during the call as a directory
- **WHEN** the tool is called, the directory is removed, and the tool is called again
- **THEN** the first result names `2026-11-01.md` and says that 2 messages written are kept and that calling again reads the same range again, there is no `manifest.json`, and the second call writes the third message and is complete

#### Scenario: A call cancelled inside its first page

- **WHEN** a first archive is cancelled after it has read some of the threads of its first history page
- **THEN** the messages and replies read before that are written, the result has `isError: true` and says how many messages were written and that calling the tool again continues from there, no request is sent after the cancellation, and the next call continues below them

##### Example: 200 threads and calls cancelled at request 191

- **GIVEN** 200 thread parents from one sender on one history page, each with one reply from another sender
- **WHEN** the tool is called until a result is complete, and every call is cancelled at its 191st request
- **THEN** the first call writes 188 parents and 187 replies, and the third call is complete, with all 400 messages written once

#### Scenario: Calls always cancelled at the same request

- **WHEN** every call is cancelled at the same request, and in every call that request comes after the call has read a message that starts no thread, or a reply, not recorded yet, and has looked up its sender and every user it mentions
- **THEN** calling the tool again with the same arguments ends, with every message written once

##### Example: cancelled at request 9 or 14

| 20 threads of 6 replies, 2 per reply page | Archived before |
| --- | --- |
| a first archive | nothing |
| the same, called with an `after_ts` below them | nothing |
| inside the lookback window | the parents and the first reply of each |
| 60 days old and recorded as cut threads | the parents and the first reply of each |

---
### Requirement: Archive request budget

One archive call SHALL have a budget of 1000 Slack requests. Each `conversations.history` page, each `conversations.replies` page and each `users.info` lookup SHALL count once; the client's retries after a rate limit SHALL NOT count. Before each history page, each thread it would read and each message that needs a name not looked up yet, a run whose budget is used up SHALL stop. A thread SHALL be read with at most the requests left, and at least one, and is recorded as cut when that was not enough. The names of messages already read SHALL be looked up although the budget is used up, because a message is written only with its sender's name and would otherwise be read again by the next call: every sender's name, and a mentioned user's only while the requests made, together with those the senders of the thread just read still need, are fewer than 1000 more than its budget. A mentioned user not looked up for that reason SHALL be written as `@` and the user id, as one Slack does not know. The budget SHALL NOT stop a run that has not yet read a message to write or moved a thread's record, so that calling the tool again with the same arguments ends, and SHALL NOT keep a run that wrote no new message from continuing one cut thread, also when that run only recorded its range over one recorded with another lower bound. A run the budget stops SHALL write every message read, SHALL record where it stopped as the page limit does (requirement "Incremental archive and manifest"), and SHALL return a result that is not an error, with `stopped_reason` `request_budget`, no `retry_after_seconds`, and a note saying how many messages were written and that calling the tool again continues. Its `complete` SHALL be false, except when every new message and every cut thread is written and only the rest of the lookback window was not checked (requirement "Thread replies and lookback").

#### Scenario: A first archive larger than one call's budget

- **WHEN** a first archive needs more than 1000 requests
- **THEN** the call stops with `stopped_reason` `request_budget`, and the calls that follow write the rest, each message once

##### Example: 250 threads of 5 reply pages each

- **GIVEN** 250 thread parents from one sender, each with 5 reply pages of one reply from another sender, history pages of 200 messages, and `thread_lookback_days` 0
- **WHEN** the tool is called three times
- **THEN** the first call makes 1000 requests (1 history page, 997 reply pages, 2 names), writes 200 parents and 997 replies, and records the 200th thread as cut after its 2nd reply; the second makes 256 requests and writes the other 303 messages; the third makes 1 request and reports `complete: true`

#### Scenario: A budget smaller than one page of work

- **WHEN** the budget is used up by the first message of every call
- **THEN** calling the tool until `complete` is true still ends, with every message written once

##### Example: budgets of 1, 2, 3 and 7

| Conversation | Archived before |
| --- | --- |
| 8 parents with 7 replies each | nothing |
| the same, called with an `after_ts` below them | nothing |
| the same, inside the lookback window | the parents and the first reply of each |
| the same, 60 days old and recorded as cut threads | the parents and the first reply of each |

#### Scenario: Names past the budget

- **WHEN** the last message read before the budget is used up mentions users not looked up yet
- **THEN** their names are looked up and the message is written, and the next message that needs another name is left to the next call

##### Example: a message that mentions five users with a budget of 2

- **GIVEN** the newest message mentions `U10` to `U14`, an older one is from another sender, and the budget is 2
- **WHEN** the tool is called
- **THEN** it makes 6 `users.info` requests, writes the newest message with all five names, and stops with `stopped_reason` `request_budget` before the older one

#### Scenario: More mentions than a call looks up

- **WHEN** the messages read before the budget is used up mention more users than 1000 requests past the budget can look up
- **THEN** the lookups end there, every message is written with its sender's name and the other mentions as ids, and the next call goes on below them

##### Example: a message with 3500 mentions

- **GIVEN** the newest message is from `U03` and mentions 3500 users, `U10000` to `U13499`, and an older one is from another sender
- **WHEN** the tool is called twice with the default budget
- **THEN** the first call makes 2000 requests, writes the newest message with the sender's name, the names of `U10000` to `U11997` and `@U11998` to `@U13499`, and stops with `stopped_reason` `request_budget`; the second writes the older message

#### Scenario: Cut threads under ranges read again

- **WHEN** a call reads a range the archive already holds, uses up the budget with it and writes no new message, while a thread the range does not hold is recorded as cut
- **THEN** the call still continues one cut thread, so that calls which alternate between lower bounds write its replies

##### Example: two bounds in turn over 12 archived messages

- **GIVEN** 12 archived messages from one sender, one per history page, an older thread of 40 replies, one per reply page, recorded as cut after its 15th reply, and calls that alternate between two `after_ts` values below the 12 messages and above the thread
- **WHEN** the tool is called 25 times with a budget of 13 (the range just reaches its lower bound) or 8 (it stops above it)
- **THEN** every call writes one reply, and after the last one every message is archived once and no thread is recorded as cut

---
### Requirement: Archive call that cannot move forward

A result with `complete: false` whose call wrote no message and moved neither the newest top-level `ts`, a point to continue from, a recorded range, a reply bookmark nor the record of cut threads SHALL have `stopped_reason` `no_progress` and a note saying that calling the tool again the same way will not help while Slack keeps answering like this. A call stopped by a rate limit SHALL keep `stopped_reason` `rate_limited`, and a result with `complete: true` SHALL NOT have `no_progress`.

#### Scenario: Slack says there is more but gives nothing

- **WHEN** Slack answers `has_more: true` without a next cursor and without a message the archive does not have, in every call
- **THEN** each of those calls reports `complete: false` and `stopped_reason` `no_progress`, and the manifest's records stay as they are

##### Example: has_more without messages or a cursor

- **GIVEN** a first call that wrote `1793498700.000100` from a page with `has_more: true` and no cursor
- **WHEN** the tool is called twice more, and Slack answers the history below it with no messages, `has_more: true` and no cursor
- **THEN** the first call has no `stopped_reason`, the other two have `no_progress`, `new_messages` 0 and the note

---
### Requirement: The archive lock ends with the call

When a call to `archive_conversation_to_markdown` ends, with a result or with an error, it SHALL hold no lock on the conversation from then on, whatever child processes the server started while the call ran. A later call archiving the same conversation into the same `output_dir` SHALL NOT be refused as running at the same time as a call that has returned.

#### Scenario: A child process is started while an archive runs

- **WHEN** the server starts a child process while a call archives a conversation, and the call ends while the child still has a copy of the descriptor that holds the lock
- **THEN** the lock is dropped, and the next call archiving the same conversation is not refused

##### Example: a child still has the lock's descriptor when the call returns

- **GIVEN** a call archiving conversation `C01` of workspace `T01`, and a child process started during it that keeps its copy of the descriptor
- **WHEN** the call has returned its result and a second call archives conversation `C01` into the same `output_dir` while the child still runs
- **THEN** the second call succeeds

##### Example: the call ends with an error

- **GIVEN** the same call into a conversation directory that cannot be written, so it fails under the lock, and the same kind of child process
- **WHEN** the call has ended with that error while the child still runs
- **THEN** the lock on conversation `C01` in that `output_dir` is free

---
### Requirement: Work remembered between calls

So that calls which are always stopped at the same request still get further, the server process SHALL remember two things a call that ended with an error, a cancellation or a rate limit found, and SHALL use them only to leave out requests that call already made:

- the names found for a message or reply the call was stopped at while its sender and the users it mentions were looked up, until that message is written, also when a later call is stopped at another message first. The next calls SHALL look up only the others for it. A remembered name SHALL be used for no other message, and not when the call has looked up that user itself;
- each thread parent listed only for the lookback window whose `latest_reply` is newer than its recorded reply `ts`, or has none recorded, and whose replies, read to their end, held nothing newer. The next calls SHALL NOT ask for its replies while its `latest_reply` and its recorded reply `ts` stay the same; once a call lists the parent with another of either, the answer SHALL be dropped, also when that call is stopped before it has read the replies. Its reply bookmark SHALL NOT move, and a thread recorded as cut is always asked for.

Both SHALL be dropped when a call for the same archive ends without an error or a rate limit, also when that call did not get to the message or thread, and the names also once their message is merged into its day file, also when the call then fails at a later one, so that a user who is renamed keeps an old name only in messages a call was stopped at. What is remembered SHALL be kept in the memory of the server process only: not in the manifest, not elsewhere on disk and not in a result, so a restarted server remembers nothing. It SHALL be kept apart per workspace, account, conversation and `output_dir`, and SHALL be dropped when a tool call reads the list of imported workspaces and the workspace is not in it; what an archive call that started before that found SHALL NOT be remembered, also when the workspace is imported again meanwhile. At most 20 archives SHALL be remembered, the one stopped longest ago being dropped first, and for each at most 5000 names, those of the newest messages first, and the 10000 newest thread parents. When a call finds not even one more name before it is stopped, the next one is stopped at the same place.

An empty answer remembered this way can cost a reply that Slack returns only later under the same `latest_reply`: when no call asks for the thread again before its parent leaves the lookback window, because every call until then was stopped, or because the one that ended normally was the last, later calls with that `thread_lookback_days` do not fetch the reply. This is accepted, because such calls would otherwise never reach the threads behind it, whose replies Slack does return and which leave the window as well; because the first call that ends normally drops the answer; and because the bookmark does not move, so a call with a larger `thread_lookback_days` still fetches the reply. When the answer is still remembered, that call leaves the thread out as well, and the call after the first one that ends normally fetches it.

#### Scenario: Calls always cancelled while one message's names are looked up

- **WHEN** every call to one server process is cancelled at the same request, while it looks up the users one message mentions, after it has found at least one of them that no call before had found
- **THEN** each call looks up only the users the calls before did not find, and calling again ends with every message written once, that message with every name

##### Example: a message that mentions 20 users and calls cancelled at request 12

- **GIVEN** 5 top-level messages from one sender on one history page, the second newest mentioning 20 other users
- **WHEN** the tool is called until a result is complete, and every call is cancelled at its 12th request
- **THEN** the first call finds the sender and 9 of the 20 users, the second 10 more, the third the last one and writes the message and the older ones, and the fourth is complete

##### Example: a reply that mentions 20 users and calls cancelled at request 12

- **GIVEN** a thread whose first reply mentions 20 users, on a first archive
- **WHEN** the tool is called until a result is complete, and every call is cancelled at its 12th request
- **THEN** all 3 messages are written once, the reply with all 20 names

#### Scenario: Calls stopped at one message after another

- **WHEN** a call finishes the lookups of a message another call was stopped at, and is itself stopped while it looks up the names of the message after it
- **THEN** the first message is written with every name found for it, and the names found for the second are used by the next call

##### Example: two messages and calls cancelled at request 4

- **GIVEN** a message that mentions 2 users, an older one from another sender that mentions 1 user, and a first archive
- **WHEN** the tool is called until a result is complete, and every call is cancelled at its 4th request
- **THEN** the second call writes the newer message with its sender's name and both mentioned names, and the third looks up only the user the older one mentions

#### Scenario: A later day file cannot be written

- **WHEN** a message a call was stopped at is merged into its day file, and the call then fails at the file of a later day
- **THEN** the names found for that message are used no more

##### Example: the message before it is written, the one after it is not

- **GIVEN** a message whose lookups were cancelled, and a message of the next day whose day file cannot be written
- **WHEN** the tool is called, which writes the first and fails at the second, and once more when the file can be written
- **THEN** the last call looks up the sender and every mentioned user of the first message again

#### Scenario: The server restarts between cancelled calls

- **WHEN** every call goes to a server process started for it and is cancelled while it looks up the users the same message mentions
- **THEN** each call looks them up from the first one, the messages before it are written once, and none of the calls writes that message or an older one, until one gets through its lookups

##### Example: a message that mentions 30 users, each call to a new process

- **GIVEN** 5 top-level messages from one sender on one history page, the second newest mentioning 30 other users
- **WHEN** three calls are cancelled at their 20th request, and the calls after them at their 33rd, each in a process of its own
- **THEN** after each of the three calls only the newest message is written, and the calls after them end with all 5 messages written once

#### Scenario: A user renamed after a stopped call

- **WHEN** a call is cancelled while it looks up the names of a message, and a user found for it is renamed before the next call
- **THEN** that message can have the name found first, and every other message written from then on has the new one

##### Example: the sender of a message whose lookups were cancelled

- **GIVEN** a call cancelled at its 12th request in a message from `U04` that mentions 20 users, after which `U04` is renamed
- **WHEN** the tool is called again, `U04` posts another message, and the tool is called a third time
- **THEN** the first message has the old name, the later one the new name, and the second call does not look `U04` up while the third does

#### Scenario: A call that ends normally forgets

- **WHEN** a call ends without an error or a rate limit after a stopped one
- **THEN** the calls after it look up every name and ask for every thread again

##### Example: a range above the message is read in between

- **GIVEN** a call cancelled at its 12th request inside the lookups of a message that mentions 20 users
- **WHEN** a call with `after_ts` at that message ends normally, and the tool is then called without `after_ts`
- **THEN** the last call looks up the sender and all 20 users

#### Scenario: What one call remembers is for one archive

- **WHEN** a stopped call for one conversation and `output_dir` is followed by calls for another conversation, or for the same one into another `output_dir`
- **THEN** those calls look up every name themselves, and the next call for the first archive still leaves out the names found for it

##### Example: another conversation and another output directory

- **GIVEN** a call for `C01` cancelled at its 12th request inside the lookups of a message that mentions 20 users
- **WHEN** `C02` is archived into the same directory, `C01` into another, and `C01` into the first
- **THEN** the first two look up all 21 users, and the last one only the 11 not found yet, and the sender for the messages after

#### Scenario: The workspace is removed

- **WHEN** a workspace is removed with `slack-all auth remove` and a tool call then reads the list of workspaces
- **THEN** nothing found for that workspace is used any more

##### Example: removed and imported again between two calls

- **GIVEN** a cancelled call that found 9 of 20 mentioned users
- **WHEN** the workspace is removed, `list_workspaces` is called, the workspace is imported again and the tool is called
- **THEN** the call looks up the sender and all 20 users

#### Scenario: The workspace is removed while an archive runs

- **WHEN** a tool call finds that a workspace is no longer imported while an archive of it runs, and that archive is then stopped
- **THEN** nothing it found is used by the calls after it, and what a call on another workspace finds is remembered as before

##### Example: removed and imported again during a call that is cancelled

- **GIVEN** a call that is looking up the 20 users a message mentions
- **WHEN** the workspace is removed, `list_workspaces` is called, the workspace is imported again, the first call is cancelled and the tool is called again
- **THEN** the last call looks up the sender and all 20 users

##### Example: two workspaces, one removed while a call on each runs

- **GIVEN** a call on each of two workspaces, and a tool call that finds one of the two removed
- **WHEN** both calls are stopped, and later another call on the removed one, imported again, is stopped
- **THEN** what the first call on the removed workspace found is not kept, and what the other two found is

#### Scenario: Lookback threads whose replies come back empty

- **WHEN** every call to one server process is cancelled at the same request, and Slack returns no reply for some threads of the lookback window although their `latest_reply` names one
- **THEN** each call leaves out the threads the calls before found empty, gets to the ones behind them, and records no bookmark for an empty one

##### Example: 29 empty threads and calls cancelled at request 20

- **GIVEN** 30 archived messages that each got a first reply since, and Slack returns it only for the oldest of them
- **WHEN** the tool is called until a result is complete, and every call is cancelled at its 20th request
- **THEN** the first call asks for 19 threads and is cancelled in the 19th, and the second asks for that one and the 11 behind it, writes the reply of the oldest and is complete

#### Scenario: An empty thread gets its reply later

- **WHEN** Slack returns the replies of a thread remembered as empty after all
- **THEN** they are written by the first call after one that ended normally, by the next call when a call has listed the thread with another `latest_reply`, and by the first call to a restarted server

##### Example: the same latest_reply after a call that ended normally

- **GIVEN** the 30 threads above, 29 of them found empty, and a call that ended normally
- **WHEN** Slack returns every reply and the tool is called
- **THEN** the call asks for those 29 threads and writes their replies

##### Example: another reply before a call ended normally

- **GIVEN** the 30 threads above, and one call cancelled at its 20th request
- **WHEN** one of the threads found empty gets another reply and the tool is called
- **THEN** the call asks for that thread and the 12 not answered yet, and writes both of its replies

##### Example: the newer reply is deleted before it was read

- **GIVEN** the 30 threads above, one call cancelled at its 20th request, and one of the threads found empty getting another reply
- **WHEN** a call is cancelled while it asks for that thread, the new reply is deleted, so that `latest_reply` is the earlier one again, and the tool is called
- **THEN** the call asks for that thread and the 12 not answered yet

##### Example: a restarted server

- **GIVEN** the 30 threads above, and one call cancelled at its 20th request
- **WHEN** the server is started again, Slack returns every reply and the tool is called
- **THEN** the call asks for all 30 threads and writes their replies

#### Scenario: An empty thread leaves the lookback window while calls fail

- **WHEN** a thread was found empty, no call has ended normally since, and its parent leaves the lookback window
- **THEN** a call with the same `thread_lookback_days` does not fetch the reply Slack returns by then, and a call whose window reaches the parent does once a call has ended normally

##### Example: a reply returned only after the window has passed

- **GIVEN** the 30 threads above, one call cancelled at its 20th request, another cancelled 29 days later, and a window of 30 days
- **WHEN** Slack returns every reply, and the tool is called 31 days after the first call and once more with `thread_lookback_days` 60
- **THEN** the first of the two asks for no thread and is complete, and the second asks for all 30 and writes their replies

##### Example: the next call already looks further back

- **GIVEN** the 30 threads above, one call cancelled at its 20th request, and a window of 30 days
- **WHEN** Slack returns every reply, and the tool is called twice with `thread_lookback_days` 60, 31 days after that call
- **THEN** the first of the two asks for the 12 threads not answered yet and is complete, and the second asks for the 18 found empty and writes their replies

#### Scenario: More stopped archives than the server remembers

- **WHEN** more archives were stopped than are remembered, or one of them has more names or threads than are kept
- **THEN** the archive stopped longest ago, the names over the limit and the oldest thread parents are dropped, and their requests are made again

##### Example: 21 conversations, 5001 names and 10001 threads

- **GIVEN** 21 conversations with something to remember, and one with 5001 names and 10001 threads
- **WHEN** they are stored one after another
- **THEN** the first of the 21 is dropped and the other 20 are kept, and of the last one 5000 names and the 10000 newest thread parents
