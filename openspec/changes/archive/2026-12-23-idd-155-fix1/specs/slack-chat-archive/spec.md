## MODIFIED Requirements

### Requirement: Archive concurrency and partial progress

Two calls archiving the same `conversation_id` of the same workspace into the same `output_dir` SHALL NOT run at the same time: the second SHALL fail with `isError: true` saying another archive of that conversation is running, and SHALL NOT write any file. When the client gives up on a `rateLimited` error during a run, the tool SHALL keep every day file written so far, SHALL leave the manifest's newest top-level `ts` unchanged, because Slack lists messages newest first and the unread range below the written ones would otherwise be skipped for good, SHALL record the oldest top-level `ts` written as the point the next run continues below (requirement "Incremental archive and manifest"), and SHALL return a result that is not an error and reports that the run stopped early, how many messages were written, and that calling the tool again continues from there. The manifest SHALL be written after every history page and every continued thread merged into the day files when that moved what the next run continues from, so that a run ended at any later moment, by an error or by the end of the process, leaves the same record as a rate limit there. A run ended by an error before that SHALL leave the manifest as it was. The names a message needs, its sender's and those of the users it mentions, SHALL be looked up when the message is read, before the next message or thread is asked for, so that writing what was read needs no request. An error from Slack or the network, a rate limit or a cancellation part way through a page or a thread SHALL NOT keep the messages and replies read before it from being written and recorded, and after a cancellation no request SHALL be sent for that. A message whose names could not all be looked up, because an error, a rate limit or a cancellation came first, SHALL NOT be written, so calls that all end during the lookups of the same message keep nothing beyond the messages before it. When writing the messages of a history page or a continued thread stops at a day file or manifest that cannot be read or written, the day files written before it SHALL stay, and that page or thread, with the replies read for it, SHALL NOT be recorded, so that the next call reads it again. An error other than a rate limit, a cancelled call and a day file or manifest that cannot be read or written included, SHALL remain an error result, and when the run had archived something the message SHALL say how many messages were written and whether calling the tool again continues from there.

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

#### Scenario: Calls always cancelled while one message's names are looked up

- **WHEN** every call is cancelled while it looks up the users one message mentions
- **THEN** the messages before it are written once, none of the calls writes that message or an older one, and a later call that gets through its lookups goes on with it

##### Example: a message that mentions 30 users

- **GIVEN** 5 top-level messages from one sender on one history page, the second newest mentioning 30 other users
- **WHEN** three calls are cancelled at their 20th request, and the calls after them at their 33rd
- **THEN** after each of the three calls only the newest message is written, and the calls after them end with all 5 messages written once
