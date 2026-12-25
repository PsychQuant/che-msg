## MODIFIED Requirements

### Requirement: The tools wait for each file's send result

After the sends of a call are issued, the tool SHALL wait for each file's result, matched by the temporary message id that TDLib returned when the message was created: `updateMessageSendSucceeded` (by its `old_message_id`) SHALL mark the file `sent` with the new message id; `updateMessageSendFailed` SHALL mark it `failed` with TDLib's error code and message, except that the message SHALL be empty when the code is 406 (TDLib requires such a message not to be shown), and a message TDLib returns already in the failed state SHALL follow the same rule; `updateDeleteMessages` naming the temporary id with `from_cache` false SHALL mark it `deleted` (a message removed only from the cache is not deleted). Results are matched by chat id and temporary id. A result that arrives before the tool starts waiting for that id SHALL still be matched. When `timeout_seconds` (default 300) passes, every file still without a result SHALL be marked `unconfirmed`, with the message "still uploading or already sent; check the chat before sending again", and no upload SHALL be cancelled.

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
| `{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[104],"is_permanent":true,"from_cache":false}` | chat 42, id 104 → `deleted` |
| `{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[105],"is_permanent":false,"from_cache":true}` | nothing |
| `{"@type":"updateNewMessage","message":{"id":7}}` | nothing |

#### Scenario: A failure with code 406 is reported without its message

- **WHEN** a file's send fails with error code 406
- **THEN** the file SHALL be reported `failed` with code 406 and an empty message

##### Example: Code 406 drops the failure message

| Source of the failure | Code | Message in the report |
| --------------------- | ---- | --------------------- |
| `updateMessageSendFailed` | 406 | "" |
| message returned in `messageSendingStateFailed` | 406 | "" |
| `updateMessageSendFailed` | 400 | "PEER_ID_INVALID" |
