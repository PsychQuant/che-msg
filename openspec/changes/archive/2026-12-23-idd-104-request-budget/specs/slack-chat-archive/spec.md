## ADDED Requirements

### Requirement: Archive request budget

One archive call SHALL have a budget of 1000 Slack requests. Each `conversations.history` page, each `conversations.replies` page and each `users.info` lookup SHALL count once; the client's retries after a rate limit SHALL NOT count. The lookups that messages already read still need SHALL count as used. Before each history page, each thread it would read and each message that needs a name not looked up yet, a run whose budget is used up SHALL stop. A thread SHALL be read with at most the requests left, and at least one, and is recorded as cut when that was not enough. The names of messages already read SHALL be looked up although the budget is used up, because a message is written only with its sender's name and would otherwise be read again by the next call. The budget SHALL NOT stop a run that has not yet read a message to write or moved a thread's record, so that every call it stops leaves the archive further than it found it, and SHALL NOT keep a run whose walk moved nothing from continuing one cut thread. A run the budget stops SHALL write every message read, SHALL record where it stopped as the page limit does (requirement "Incremental archive and manifest"), and SHALL return a result that is not an error, with `stopped_reason` `request_budget`, no `retry_after_seconds`, and a note saying how many messages were written and that calling the tool again continues. Its `complete` SHALL be false, except when every new message and every cut thread is written and only the rest of the lookback window was not checked (requirement "Thread replies and lookback").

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

## MODIFIED Requirements

### Requirement: Incremental archive and manifest

The tool SHALL keep `<output_dir>/<team_id>/<conversation_id>/manifest.json` holding the newest archived top-level `ts`, the newest archived reply `ts` per thread parent within the lookback window, the time of the last run, and message counts, and no message text, sender name or file name. Without `after_ts` and `since_date`, a run SHALL write only top-level messages newer than the manifest's newest top-level `ts`. When `thread_lookback_days` is greater than 0, the run SHALL also list the top-level messages inside the lookback window, only to read their `latest_reply` for the "Thread replies and lookback" requirement, and SHALL NOT write those listed messages again. Listing the lookback window SHALL NOT by itself make `complete` false: a run whose walk has reached its lower bound and that stops at the per-call page limit while still listing the window SHALL report `complete` as if the listing had finished. Every result SHALL report `lookback_complete`: true when the walk listed everything down to the start of the lookback window, or down to its lower bound when the window starts later or is 0 days, and false otherwise. When `lookback_complete` is false and `complete` is true, the result SHALL say that the thread parents in the rest of the window were not checked for new replies and that a smaller `thread_lookback_days` lists fewer messages. A message whose `<!-- msg:<ts> -->` block is already in its day file SHALL be left unchanged when it is archived again, as telegram-chat-archive does: the day file keeps what was archived first, so an edited message keeps its archived text and a renamed sender keeps the archived name, and running the tool twice leaves every day file byte-identical. A message not yet in its day file SHALL be inserted in `ts` order. Slack's `has_more: true` without a next cursor SHALL be treated as a walk that stopped before its lower bound, for the history and for a thread's replies, so that the newest top-level `ts` and a reply bookmark never move past messages not read. When the history walk has already listed a message below its lower bound, so that only the lookback window is left, the walk SHALL end as it does at the per-call page limit inside the window: `complete` keeps its value and `lookback_complete` is false. When a run stops before its walk reaches its lower bound, because of the per-call page limit, the request budget, a rate limit or any other error, the manifest SHALL record where that walk continues: the newest top-level `ts` the walk started from and the oldest top-level `ts` it wrote. The next run SHALL first continue that walk below the recorded oldest `ts`, passing it to Slack as `latest`, down to the lower bound, and only when the walk reaches the lower bound SHALL the manifest's newest top-level `ts` advance, to the newest `ts` of that walk. A run SHALL NOT advance the newest top-level `ts` past messages it has not read. When `after_ts` or `since_date` is given, the run SHALL advance the newest top-level `ts` only when that lower bound is at or before the existing newest top-level `ts`, or when there is none, and only once its walk reaches that lower bound; a range that starts after the bookmark SHALL leave the bookmark unchanged. An explicit range whose walk stops before its lower bound SHALL be recorded together with that lower bound, and a later call with the same `after_ts` or `since_date` SHALL continue below where it stopped. The call whose walk reaches that lower bound SHALL report `complete: false` and keep the record with the newest top-level `ts` the range has written; the next call with the same lower bound SHALL write only messages newer than that `ts`, and once it reaches it SHALL drop the record and report `complete: true`. A call with another lower bound SHALL neither continue nor drop the record, and SHALL replace it only when its own walk stops before its lower bound.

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

---
### Requirement: Thread replies and lookback

For each thread parent fetched in the run, and for each thread parent whose `ts` is within the last `thread_lookback_days` days and whose `latest_reply` is newer than the reply `ts` recorded in the manifest, the tool SHALL fetch the replies with `conversations.replies` and archive the ones not yet written. When the manifest records a reply `ts` for that parent, the replies SHALL be requested starting after it, passing it to Slack as `oldest`, so that a thread longer than one call's reply page limit is archived over successive calls. A thread whose replies were cut short by that limit, or by the request budget, SHALL keep its reply bookmark in the manifest whatever its parent's age, and later runs SHALL continue it until all its replies are written, also when the parent is older than the lookback window or `thread_lookback_days` is 0; while such a thread remains, a run SHALL report `complete: false`. This holds also when a rate limit or another error then stops the run: a thread cut short in that run whose replies were written before the stop SHALL be recorded with the newest reply written, although the run moves no other reply bookmark. A run the page limit or the request budget stops SHALL record the reply bookmark of every thread it read, as a run that was not stopped does. A thread whose parent Slack answers `thread_not_found` for when it is continued SHALL leave the manifest's record of cut threads, and the call SHALL NOT be an error. Otherwise, replies to thread parents older than the lookback window SHALL NOT be fetched. A thread parent listed only for the lookback window SHALL have its replies fetched only when its block is already in its day file or the thread is recorded as cut; a parent that was never archived, for example because an earlier call started at `since_date` or `after_ts` after it, SHALL NOT have its replies fetched. A reply that was also sent to the conversation appears in the history among its top-level messages and SHALL be archived with them, as a reply block, whether or not its parent is archived.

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

---
### Requirement: Archive concurrency and partial progress

Two calls archiving the same `conversation_id` of the same workspace into the same `output_dir` SHALL NOT run at the same time: the second SHALL fail with `isError: true` saying another archive of that conversation is running, and SHALL NOT write any file. When the client gives up on a `rateLimited` error during a run, the tool SHALL keep every day file written so far, SHALL leave the manifest's newest top-level `ts` unchanged, because Slack lists messages newest first and the unread range below the written ones would otherwise be skipped for good, SHALL record the oldest top-level `ts` written as the point the next run continues below (requirement "Incremental archive and manifest"), and SHALL return a result that is not an error and reports that the run stopped early, how many messages were written, and that calling the tool again continues from there. The manifest SHALL be written after every history page and every continued thread merged into the day files when that moved what the next run continues from, so that a run ended at any later moment, by an error or by the end of the process, leaves the same record as a rate limit there. A run ended by an error before that SHALL leave the manifest as it was. An error on a thread's replies SHALL NOT keep the messages listed before it from being written when their names can be looked up. An error other than a rate limit, a cancelled call included, SHALL remain an error result, and when the run had archived something the message SHALL say how many messages were written and whether calling the tool again continues from there.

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
