## MODIFIED Requirements

### Requirement: The tools wait for each file's send result

After the sends of a call are issued, the tool SHALL wait for each file's result, matched by the temporary message id that TDLib returned when the message was created: `updateMessageSendSucceeded` (by its `old_message_id`) SHALL mark the file `sent` with the new message id; `updateMessageSendFailed` SHALL mark it `failed` with TDLib's error code and message; `updateDeleteMessages` naming the temporary id with `from_cache` false SHALL mark it `deleted` (a message removed only from the cache is not deleted). Results are matched by chat id and temporary id. A result that arrives before the tool starts waiting for that id SHALL still be matched. When `timeout_seconds` (default 300) passes, every file still without a result SHALL be marked `unconfirmed`, with the message "still uploading or already sent; check the chat before sending again", and no upload SHALL be cancelled.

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
