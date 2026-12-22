## ADDED Requirements

### Requirement: send_message answers after the send result

After TDLib creates a text message, `send_message` SHALL answer only once the message's send result is known or `timeout_seconds` (an integer from 1 to 1800, default 60) has passed. A message TDLib returns without a sending state SHALL count as sent; a message in the pending state SHALL take its result from `updateMessageSendSucceeded`, `updateMessageSendFailed` or `updateDeleteMessages` (with `from_cache` false), matched by chat id and temporary id. The answer SHALL be the message object the tool returned before this change, with these differences:

- sent: `id` SHALL be the new message id from TDLib and `status` SHALL be `sent`;
- failed: the tool SHALL return an error result carrying TDLib's error code and message, and the message SHALL be empty when the code is 406;
- deleted before it was sent: the tool SHALL return an error result saying the message was deleted before it was sent;
- no result within `timeout_seconds`: `status` SHALL be `unconfirmed`, `id` SHALL stay the temporary id, and `note` SHALL say that the message may already have been sent, that its id will change, and that the chat is to be checked before sending again or editing. An unconfirmed message SHALL NOT be reported as an error, and nothing SHALL be cancelled.

A `timeout_seconds` that is not an integer from 1 to 1800 SHALL be rejected before anything is sent.

#### Scenario: A pending text message is answered with its new id

- **WHEN** TDLib returns a pending message with temporary id 101 and later reports `updateMessageSendSucceeded` with new id 5001
- **THEN** `send_message` SHALL answer with `id` 5001 and `status` `sent`

##### Example: Text send outcomes become answers

| Outcome for temporary id 101 | Answer |
| ---------------------------- | ------ |
| `sent(5001)` | message object, `id` 5001, `status` "sent" |
| `failed(400, "PEER_ID_INVALID")` | error, code 400, message "PEER_ID_INVALID" |
| `deleted` | error, message says it was deleted before it was sent |
| `unconfirmed` | message object, `id` 101, `status` "unconfirmed", `note` present |

#### Scenario: Settling a group of messages

- **WHEN** one message comes back with no sending state, one is pending and gets a success update, and one is pending with no update before the timeout
- **THEN** their outcomes SHALL be `sent` with its own id, `sent` with the new id, and `unconfirmed`

##### Example: Settle mixes immediate, awaited and timed-out results

- **GIVEN** messages 201 (no sending state), 202 (pending) and 203 (pending), and a waiter that receives `sent(6002)` for 202
- **WHEN** they are settled with a timeout of 1 second
- **THEN** the outcomes are `201 → sent(201)`, `202 → sent(6002)`, `203 → unconfirmed`

#### Scenario: timeout_seconds is checked before sending

- **WHEN** `send_message` or `forward_messages` is called with `timeout_seconds` outside 1 to 1800
- **THEN** the tool SHALL return an argument error and send nothing

##### Example: Send timeout arguments

| `timeout_seconds` | Result |
| ----------------- | ------ |
| absent | 60 |
| 60 | 60 |
| 1800 | 1800 |
| 0 | rejected |
| 1801 | rejected |
| "ten" | rejected |

### Requirement: forward_messages reports each message's result

`forward_messages` SHALL return an array with one entry per id in `message_ids`, in the same order. Each entry SHALL carry `source_message_id` and `status` (`sent`, `failed`, `deleted` or `unconfirmed`), decided as `send_message` decides them, with `timeout_seconds` (1 to 1800, default 60) bounding the wait for all entries together. A `sent` entry SHALL carry the forwarded message's fields with the new id; a `failed` entry SHALL carry `error` with TDLib's code and message (empty for code 406); an `unconfirmed` entry SHALL carry the temporary id and the same `note` as `send_message`. A message TDLib returns as `null` SHALL be reported `failed` with a message saying it could not be forwarded. A returned message whose full fields do not decode SHALL still be reported from its id, chat id and sending state. Once TDLib has accepted the request, the tool SHALL NOT return an error result, also when some entries failed; when TDLib refuses the request, the tool SHALL return TDLib's error.

#### Scenario: One message cannot be forwarded

- **WHEN** three messages are forwarded and TDLib returns the second as `null`
- **THEN** the tool SHALL report the first and third from their own results and the second as `failed`, and the call SHALL NOT be an error

##### Example: Forward result with a null entry is read per message

- **GIVEN** `message_ids` `[11, 12, 13]` and TDLib's answer `{"@type":"messages","total_count":3,"messages":[{"id":301,"chat_id":42,...}, null, {"id":303,"chat_id":42,"sending_state":{"@type":"messageSendingStatePending"},...}]}`
- **WHEN** the answer is read
- **THEN** the entries are `11 → message 301, sent`, `12 → cannot be forwarded`, `13 → message 303, pending`

##### Example: Forwarded entry without decodable fields keeps its result

- **GIVEN** an answer whose only message has `"id":304,"chat_id":42` and a `content` of an unknown type
- **WHEN** the answer is read
- **THEN** the entry is `message 304, sent` without message fields

##### Example: Forward report keeps the input order

| Source id | Outcome | Entry |
| --------- | ------- | ----- |
| 11 | `sent(7001)` | `source_message_id` 11, `status` "sent", `id` 7001 |
| 12 | cannot be forwarded | `source_message_id` 12, `status` "failed", `error` message says it could not be forwarded |
| 13 | `unconfirmed` | `source_message_id` 13, `status` "unconfirmed", `id` 303, `note` present |
