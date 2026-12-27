## MODIFIED Requirements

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
