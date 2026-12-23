## MODIFIED Requirements

### Requirement: Thread replies and lookback

For each thread parent fetched in the run, and for each thread parent whose `ts` is within the last `thread_lookback_days` days and whose `latest_reply` is newer than the reply `ts` recorded in the manifest, the tool SHALL fetch the replies with `conversations.replies` and archive the ones not yet written. When the manifest records a reply `ts` for that parent, the replies SHALL be requested starting after it, passing it to Slack as `oldest`, so that a thread longer than one call's reply page limit is archived over successive calls. A thread whose replies were cut short by that limit, or by the request budget, SHALL keep its reply bookmark in the manifest whatever its parent's age, and later runs SHALL continue it until all its replies are written, also when the parent is older than the lookback window or `thread_lookback_days` is 0; while such a thread remains, a run SHALL report `complete: false`. This holds also when a rate limit, a cancellation or another error then stops the run: each thread whose replies were written before the stop SHALL be recorded with the newest reply written, and as cut when it was cut short. A thread stopped while the names its replies need are looked up SHALL have the replies before that one written, and SHALL be recorded as cut after them. A run the page limit or the request budget stops SHALL record the reply bookmark of every thread it read, as a run that was not stopped does. A thread whose parent Slack answers `thread_not_found` for when it is continued SHALL leave the manifest's record of cut threads, and the call SHALL NOT be an error. Otherwise, replies to thread parents older than the lookback window SHALL NOT be fetched. A thread parent listed only for the lookback window SHALL have its replies fetched only when its block is already in its day file or the thread is recorded as cut; a parent that was never archived, for example because an earlier call started at `since_date` or `after_ts` after it, SHALL NOT have its replies fetched. A reply that was also sent to the conversation appears in the history among its top-level messages and SHALL be archived with them, as a reply block, whether or not its parent is archived.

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

Two calls archiving the same `conversation_id` of the same workspace into the same `output_dir` SHALL NOT run at the same time: the second SHALL fail with `isError: true` saying another archive of that conversation is running, and SHALL NOT write any file. When the client gives up on a `rateLimited` error during a run, the tool SHALL keep every day file written so far, SHALL leave the manifest's newest top-level `ts` unchanged, because Slack lists messages newest first and the unread range below the written ones would otherwise be skipped for good, SHALL record the oldest top-level `ts` written as the point the next run continues below (requirement "Incremental archive and manifest"), and SHALL return a result that is not an error and reports that the run stopped early, how many messages were written, and that calling the tool again continues from there. The manifest SHALL be written after every history page and every continued thread merged into the day files when that moved what the next run continues from, so that a run ended at any later moment, by an error or by the end of the process, leaves the same record as a rate limit there. A run ended by an error before that SHALL leave the manifest as it was. The names a message needs SHALL be looked up when the message is read, before the next message or thread is asked for, so that writing what was read needs no request. An error, a rate limit or a cancellation part way through a page or a thread SHALL NOT keep the messages and replies read before it from being written and recorded, and after a cancellation no request SHALL be sent for that. A message whose names could not be looked up SHALL NOT be written. An error other than a rate limit, a cancelled call and a day file or manifest that cannot be read or written included, SHALL remain an error result, and when the run had archived something the message SHALL say how many messages were written and whether calling the tool again continues from there.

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

#### Scenario: A call cancelled inside its first page

- **WHEN** a first archive is cancelled after it has read some of the threads of its first history page
- **THEN** the messages and replies read before that are written, the result has `isError: true` and says how many messages were written and that calling the tool again continues from there, no request is sent after the cancellation, and the next call continues below them

##### Example: 200 threads and calls cancelled at request 191

- **GIVEN** 200 thread parents from one sender on one history page, each with one reply from another sender
- **WHEN** the tool is called until a result is complete, and every call is cancelled at its 191st request
- **THEN** the first call writes 188 parents and 187 replies, and the third call is complete, with all 400 messages written once

#### Scenario: Calls always cancelled at the same request

- **WHEN** every call is cancelled at the same request, and that request comes after the call has read a message or a thread not recorded yet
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
