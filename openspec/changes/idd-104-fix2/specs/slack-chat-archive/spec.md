## MODIFIED Requirements

### Requirement: Archive request budget

One archive call SHALL have a budget of 1000 Slack requests. Each `conversations.history` page, each `conversations.replies` page and each `users.info` lookup SHALL count once; the client's retries after a rate limit SHALL NOT count. The lookups that messages already read still need SHALL count as used. Before each history page, each thread it would read and each message that needs a name not looked up yet, a run whose budget is used up SHALL stop. A thread SHALL be read with at most the requests left, and at least one, and is recorded as cut when that was not enough. The names of messages already read SHALL be looked up although the budget is used up, because a message is written only with its sender's name and would otherwise be read again by the next call: every sender's name, before any mentioned user's, and a mentioned user's only while the call has made fewer than 1000 requests more than its budget. A mentioned user not looked up for that reason SHALL be written as `@` and the user id, as one Slack does not know. The budget SHALL NOT stop a run that has not yet read a message to write or moved a thread's record, so that calling the tool again with the same arguments ends, and SHALL NOT keep a run that wrote no new message from continuing one cut thread, also when that run only recorded its range over one recorded with another lower bound. A run the budget stops SHALL write every message read, SHALL record where it stopped as the page limit does (requirement "Incremental archive and manifest"), and SHALL return a result that is not an error, with `stopped_reason` `request_budget`, no `retry_after_seconds`, and a note saying how many messages were written and that calling the tool again continues. Its `complete` SHALL be false, except when every new message and every cut thread is written and only the rest of the lookback window was not checked (requirement "Thread replies and lookback").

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
