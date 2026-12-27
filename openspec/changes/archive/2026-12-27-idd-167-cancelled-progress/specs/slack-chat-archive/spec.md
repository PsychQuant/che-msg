## ADDED Requirements

### Requirement: Work remembered between calls

So that calls which are always stopped at the same request still get further, the server process SHALL remember two things a call that ended with an error, a cancellation or a rate limit found, and SHALL use them only to leave out requests that call already made:

- the names found for the one message or reply the call was stopped at while its sender and the users it mentions were looked up. The next calls SHALL look up only the others for it. A remembered name SHALL be used for no other message, and not when the call has looked up that user itself;
- each thread parent listed only for the lookback window whose `latest_reply` is newer than its recorded reply `ts`, or has none recorded, and whose replies, read to their end, held nothing newer. The next calls SHALL NOT ask for its replies while its `latest_reply` and its recorded reply `ts` stay the same. Its reply bookmark SHALL NOT move, and a thread recorded as cut is always asked for.

Both SHALL be dropped when a call for the same archive ends without an error or a rate limit, also when that call did not get to the message or thread, and the names also once their message is written, so that a user who is renamed keeps an old name in at most that one message. What is remembered SHALL be kept in the memory of the server process only: not in the manifest, not elsewhere on disk and not in a result, so a restarted server remembers nothing. It SHALL be kept apart per workspace, account, conversation and `output_dir`, and SHALL be dropped when a tool call reads the list of imported workspaces and the workspace is not in it. At most 20 archives SHALL be remembered, the one stopped longest ago being dropped first, and for each at most 5000 names and the 10000 newest thread parents. When a call finds not even one more name before it is stopped, the next one is stopped at the same place.

An empty answer remembered this way can cost a reply that Slack returns only later under the same `latest_reply`: when no call asks for the thread again before its parent leaves the lookback window, because every call until then was stopped, or because the one that ended normally was the last, later calls with that `thread_lookback_days` do not fetch the reply. This is accepted, because such calls would otherwise never reach the threads behind it, whose replies Slack does return and which leave the window as well; because the first call that ends normally drops the answer; and because the bookmark does not move, so a call with a larger `thread_lookback_days` still fetches the reply.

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

#### Scenario: Lookback threads whose replies come back empty

- **WHEN** every call to one server process is cancelled at the same request, and Slack returns no reply for some threads of the lookback window although their `latest_reply` names one
- **THEN** each call leaves out the threads the calls before found empty, gets to the ones behind them, and records no bookmark for an empty one

##### Example: 29 empty threads and calls cancelled at request 20

- **GIVEN** 30 archived messages that each got a first reply since, and Slack returns it only for the oldest of them
- **WHEN** the tool is called until a result is complete, and every call is cancelled at its 20th request
- **THEN** the first call asks for 19 threads and is cancelled in the 19th, and the second asks for that one and the 11 behind it, writes the reply of the oldest and is complete

#### Scenario: An empty thread gets its reply later

- **WHEN** Slack returns the replies of a thread remembered as empty after all
- **THEN** they are written by the first call after one that ended normally, by the next call when `latest_reply` has changed, and by the first call to a restarted server

##### Example: the same latest_reply after a call that ended normally

- **GIVEN** the 30 threads above, 29 of them found empty, and a call that ended normally
- **WHEN** Slack returns every reply and the tool is called
- **THEN** the call asks for those 29 threads and writes their replies

##### Example: another reply before a call ended normally

- **GIVEN** the 30 threads above, and one call cancelled at its 20th request
- **WHEN** one of the threads found empty gets another reply and the tool is called
- **THEN** the call asks for that thread and the 12 not answered yet, and writes both of its replies

##### Example: a restarted server

- **GIVEN** the 30 threads above, and one call cancelled at its 20th request
- **WHEN** the server is started again, Slack returns every reply and the tool is called
- **THEN** the call asks for all 30 threads and writes their replies

#### Scenario: An empty thread leaves the lookback window while calls fail

- **WHEN** a thread was found empty, no call has ended normally since, and its parent leaves the lookback window
- **THEN** a call with the same `thread_lookback_days` does not fetch the reply Slack returns by then, and a call whose window reaches the parent does

##### Example: a reply returned only after the window has passed

- **GIVEN** the 30 threads above, one call cancelled at its 20th request, another cancelled 29 days later, and a window of 30 days
- **WHEN** Slack returns every reply, and the tool is called 31 days after the first call and once more with `thread_lookback_days` 60
- **THEN** the first of the two asks for no thread and is complete, and the second asks for all 30 and writes their replies

#### Scenario: More stopped archives than the server remembers

- **WHEN** more archives were stopped than are remembered, or one of them has more names or threads than are kept
- **THEN** the archive stopped longest ago, the names over the limit and the oldest thread parents are dropped, and their requests are made again

##### Example: 21 conversations, 5001 names and 10001 threads

- **GIVEN** 21 conversations with something to remember, and one with 5001 names and 10001 threads
- **WHEN** they are stored one after another
- **THEN** the first of the 21 is dropped and the other 20 are kept, and of the last one 5000 names and the 10000 newest thread parents

## MODIFIED Requirements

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
