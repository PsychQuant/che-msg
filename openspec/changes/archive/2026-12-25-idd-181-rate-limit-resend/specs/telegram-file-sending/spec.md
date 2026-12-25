## ADDED Requirements

### Requirement: A file held back by the rate limit is sent again

When a file of `send_document` or `send_photo` fails and TDLib's failed state says that the message can be sent again after a wait (`can_retry` true and `retry_after` greater than 0), the tool SHALL wait until that time has passed and then ask TDLib to send the message again with `resendMessages`, which replaces the failed message, provided that the wait ends before `timeout_seconds` passes. `timeout_seconds` SHALL cover the waits: it starts once, when the sends of the call have been issued. The results of the other files SHALL be taken while a file waits. The waiting files of one group SHALL be sent again in one request, once the longest of their waits has ended, so that an album stays an album. A file SHALL be sent again at most 5 times in one call.

The file SHALL be reported `failed` with the code and message of its last failure, without a further request, in exactly these cases: (1) TDLib gives no wait or says the message cannot be sent again; (2) the wait does not end before `timeout_seconds` passes; (3) the file has been sent again 5 times; (4) TDLib refuses the request to send it again, or answers `null` for the message. When TDLib accepted the request but its answer for the message cannot be read, the file SHALL be `unconfirmed`. Once `timeout_seconds` has passed, the tool SHALL NOT ask TDLib to send any file again, because the caller may send the files reported `failed` a second time. It SHALL NOT ask after the call was cancelled either; the files that are being sent are still waited for.

The entry of a file that was sent again SHALL carry `waited_seconds`: the seconds between each failure and the request that followed it, added up and rounded to a whole number, at least 1. The entry of any other file SHALL NOT carry it. `send_message` and `forward_messages` do not send again.

#### Scenario: A rate-limited album is sent again after the wait

- **WHEN** Telegram limits the sending rate while an album is sent, and the wait TDLib gives ends before the timeout
- **THEN** the files are sent again in one request after the wait and are reported with the result of that request

##### Example: two of three files wait 32 seconds

- **GIVEN** an album `a`, `b`, `c` with temporary ids 201, 202, 203 and a timeout of 300 seconds; `a` succeeds as 5001; `b` and `c` fail with code 429 "Too Many Requests: retry after 32", `can_retry` true and `retry_after` 32, as the failed messages 302 and 303
- **WHEN** 32 seconds have passed and TDLib answers the request for `[302, 303]` with the pending messages 401 and 402, which succeed as 5002 and 5003
- **THEN** exactly one request to send again is made, for 302 and 303 in that order and not before the 32 seconds have passed, and the report is `a` sent 5001 without `waited_seconds`, `b` sent 5002 and `c` sent 5003, each with `waited_seconds` 33

#### Scenario: A file that is not sent again stays failed

- **WHEN** a file fails and one of the four cases applies
- **THEN** it is reported `failed` with TDLib's error

##### Example: what happens after a failure

One file, timeout 300 seconds, failure 429 "Too Many Requests: retry after N" with `retry_after` N unless the row says otherwise.

| Failure and what follows | Requests to send again | Report |
| ------------------------ | ---------------------- | ------ |
| code 400 "PEER_ID_INVALID", `retry_after` 0 | 0 | `failed` 400 |
| `retry_after` 32 with `can_retry` false | 0 | `failed` 429 |
| `retry_after` 400 | 0 | `failed` 429, at once |
| `retry_after` 32; TDLib refuses the request | 1 | `failed` 429, `waited_seconds` 33 |
| `retry_after` 32; TDLib answers `null` | 1 | `failed` 429, `waited_seconds` 33 |
| `retry_after` 32; TDLib's answer has no list | 1 | `unconfirmed`, `waited_seconds` 33 |
| `retry_after` 32; then `retry_after` 290 | 1 | `failed` 429 "Too Many Requests: retry after 290", `waited_seconds` 33 |
| `retry_after` 9 each time | 5 | `failed` 429, `waited_seconds` 50 |
| `retry_after` 32 as the message TDLib returned at once, then sent | 1 | `sent`, `waited_seconds` 33 |

#### Scenario: Nothing is sent again after the timeout

- **WHEN** the timeout passes while a file waits, for example because the computer slept
- **THEN** the file is reported `failed`, and no request to send it again is made

##### Example: the wait takes longer than planned

- **GIVEN** a file that waits 32 seconds with a timeout of 60 seconds
- **WHEN** the wait returns only after 100 seconds
- **THEN** no request to send again is made and the file is reported `failed` 429 without `waited_seconds`

#### Scenario: Other files are not held up

- **WHEN** one group waits and another group's file has no result
- **THEN** the waiting group is sent again when its wait ends, and the other file is `unconfirmed` at the timeout

##### Example: a slow upload beside a rate-limited file

- **GIVEN** two groups of one file each with a timeout of 60 seconds: the first never gets a result, the second waits 10 seconds and is then sent as 5002
- **WHEN** the call ends
- **THEN** the first file is `unconfirmed`, and the second is `sent` 5002 with `waited_seconds` 11

## MODIFIED Requirements

### Requirement: The tools wait for each file's send result

After the sends of a call are issued, the tool SHALL wait for each file's result, matched by the temporary message id that TDLib returned when the message was created: `updateMessageSendSucceeded` (by its `old_message_id`) SHALL mark the file `sent` with the new message id; `updateMessageSendFailed` SHALL mark it `failed` with TDLib's error code and message, except that the message SHALL be empty when the code is 406 (TDLib requires such a message not to be shown), and a message TDLib returns already in the failed state SHALL follow the same rule; a failure after which the file is sent again ("A file held back by the rate limit is sent again") SHALL NOT mark it, and the result of the message sent in its place SHALL count instead; `updateDeleteMessages` naming the temporary id with `from_cache` false SHALL mark it `deleted` (a message removed only from the cache is not deleted). Results are matched by chat id and temporary id. A result that arrives before the tool starts waiting for that id SHALL still be matched. When `timeout_seconds` (default 300) passes, every file still without a result SHALL be marked `unconfirmed`, with the message "still uploading or already sent; check the chat before sending again", and no upload SHALL be cancelled.

The first final result TDLib reports for a message SHALL be the one that is reported: a later update for the same message, such as its deletion after a failure, SHALL NOT replace it, whether or not the tool was already waiting. Results SHALL be recorded in the order in which TDLib delivers the updates. When the timeout passes, every file of the call SHALL be decided in one step, so that a result recorded afterwards changes no part of the answer. Every wait for a message SHALL get that message's result, also when the message is named twice in one wait or by two waits at the same time. A recorded result SHALL be kept for one hour, and longer while a send that was in progress when the result arrived has not ended. A failure SHALL be recorded when its chat id, its `old_message_id` and its error can be read, also when the new message id is missing or not a number.

#### Scenario: A result arriving early is not lost

- **WHEN** TDLib reports `updateMessageSendSucceeded` for a temporary id before the tool registers that id
- **THEN** the file SHALL be reported `sent` with the new message id

##### Example: Result before registration is matched

- **GIVEN** a waiter that has received a success for temporary id 101 with new id 5001
- **WHEN** the waiter is asked for the results of ids `[101]`
- **THEN** it returns `101 → sent(5001)` without waiting

##### Example: Missing result becomes unconfirmed at the timeout

- **GIVEN** a waiter with no result for temporary id 102
- **WHEN** it waits for `[102]` with a timeout of 1 second
- **THEN** it returns `102 → unconfirmed` after about 1 second

##### Example: Failure and deletion are matched to their files

| Update received | Temporary id | Result |
| --------------- | ------------ | ------ |
| `updateMessageSendFailed` code 400 "PEER_ID_INVALID" | 103 | `failed`, code 400, message "PEER_ID_INVALID" |
| `updateDeleteMessages` with `message_ids` [104], `is_permanent` true | 104 | `deleted` |

#### Scenario: Send-result updates are read without the rest of the message

- **WHEN** TDLib delivers `updateMessageSendSucceeded`, `updateMessageSendFailed` or `updateDeleteMessages` as JSON
- **THEN** the client SHALL read the chat id, the temporary id, the new message id and the error from it, also when other fields of the message would not decode, so that a result is never lost to a decoding failure of an unrelated field

##### Example: Send-result update JSON is read by the send-result reader

| Payload (abridged) | Read as |
| ------------------ | ------- |
| `{"@type":"updateMessageSendSucceeded","old_message_id":101,"message":{"@type":"message","id":5001,"chat_id":42,"content":{"@type":"messageUnknownFutureType"}}}` | chat 42, id 101 → `sent(5001)` |
| `{"@type":"updateMessageSendFailed","old_message_id":103,"message":{"id":103,"chat_id":42},"error":{"@type":"error","code":400,"message":"PEER_ID_INVALID"}}` | chat 42, id 103 → `failed(400, "PEER_ID_INVALID")` |
| the same failure with `message` `{"chat_id":42}` | chat 42, id 103 → `failed(400, "PEER_ID_INVALID")` |
| the same failure with `message` `{"id":"x","chat_id":42}` | chat 42, id 103 → `failed(400, "PEER_ID_INVALID")` |
| `{"@type":"updateMessageSendSucceeded","old_message_id":101,"message":{"chat_id":42}}` | nothing |
| `{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[104],"is_permanent":true,"from_cache":false}` | chat 42, id 104 → `deleted` |
| `{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[105],"is_permanent":false,"from_cache":true}` | nothing |
| `{"@type":"updateNewMessage","message":{"id":7}}` | nothing |

#### Scenario: The first final result stays

- **WHEN** TDLib reports that a message failed and then that it was deleted
- **THEN** the file SHALL be reported `failed` with TDLib's code and message

##### Example: A deletion after a failure does not replace it

- **GIVEN** the update JSON of a failure (code 400, "PEER_ID_INVALID") and then of a deletion, both for chat 42 and temporary id 107, given to the client's update step one after the other
- **WHEN** the results of `[107]` are asked for after both updates, and, in a second run, before both
- **THEN** both runs give `107 → failed(400, "PEER_ID_INVALID")`

##### Example: The update step has recorded the result when it returns

- **GIVEN** the update JSON of a success for chat 42 and temporary id 108
- **WHEN** the client's update step returns
- **THEN** the waiter already holds the result of 108

#### Scenario: The deadline decides all files together

- **WHEN** the timeout passes while two files have no result, and a result for one of them is recorded right afterwards
- **THEN** both files SHALL be reported `unconfirmed`

##### Example: A result recorded after the deadline is not used

- **GIVEN** a wait for temporary ids `[109, 110]` whose deadline the test controls
- **WHEN** the deadline passes and `sent(5110)` is recorded for 110 at once
- **THEN** the wait returns `109 → unconfirmed` and `110 → unconfirmed`, and a later wait for `[110]` returns `sent(5110)`

#### Scenario: Every wait gets the result

- **WHEN** a message is waited for more than once
- **THEN** each wait SHALL return its result

##### Example: One key waited for twice

| Waits for temporary id 111 | Result recorded | Each wait returns |
| -------------------------- | --------------- | ----------------- |
| one wait for `[111, 111]` | before | `sent(5111)` |
| one wait for `[111]`, and another after it returned | before | `sent(5111)` |
| two waits for `[111]` at the same time | after both began | `sent(5111)` |

#### Scenario: A long send keeps its early results

- **WHEN** creating the later groups of a call takes longer than an hour after the first file was sent
- **THEN** the first file SHALL be reported `sent`

##### Example: Results older than an hour during a send

- **GIVEN** a send in progress, `sent(5112)` recorded for temporary id 112, and 3601 seconds later another result
- **WHEN** the results of `[112]` are asked for before the send ends, and, in a second run, after it has ended and one more result was recorded
- **THEN** the first run gives `sent(5112)` and the second `unconfirmed`

#### Scenario: A failure with code 406 is reported without its message

- **WHEN** a file's send fails with error code 406
- **THEN** the file SHALL be reported `failed` with code 406 and an empty message

##### Example: Code 406 drops the failure message

| Source of the failure | Code | Message in the report |
| --------------------- | ---- | --------------------- |
| `updateMessageSendFailed` | 406 | "" |
| message returned in `messageSendingStateFailed` | 406 | "" |
| `updateMessageSendFailed` | 400 | "PEER_ID_INVALID" |

---
### Requirement: Results are reported per file

A call that passed the checks SHALL return a JSON object with `chat_id` and `files`, one entry per input path in input order, each with `path`, `status` (`sent`, `failed`, `deleted` or `unconfirmed`), `sent_as` (`photo` or `document`), and, when present, `message_id`, `fallback_reason`, `waited_seconds` (how long the file waited for the rate limit before it was sent again), `error` (`code`, `message`) and `note`. The result SHALL NOT be an MCP error when the sends were issued, also when some files failed; the object SHALL include `summary` with the count of each status. When TDLib refuses to create a group, every file of that group and of the groups not yet sent SHALL be reported `failed` with TDLib's error, and the files already reported SHALL keep their results.

#### Scenario: One failure in a group of three

- **WHEN** a group of three documents is sent and the second reports `updateMessageSendFailed`
- **THEN** `files` SHALL list the three in order as `sent`, `failed`, `sent`, and `summary` SHALL count 2 `sent` and 1 `failed`

##### Example: Mixed outcome report keeps input order

- **GIVEN** results `sent(5001)`, `failed(400, "FILE_PARTS_INVALID")`, `sent(5003)` for `a.txt`, `b.txt`, `c.txt`
- **WHEN** the report is built
- **THEN** `files` lists `a.txt sent 5001`, `b.txt failed 400`, `c.txt sent 5003`, and `summary` is `{"sent": 2, "failed": 1, "deleted": 0, "unconfirmed": 0}`
