## MODIFIED Requirements

### Requirement: forward_messages reports each message's result

`forward_messages` SHALL return an array with one entry per id in `message_ids`, in the same order. `message_ids` SHALL be a list of one or more integers, each a number or its decimal text; when any item is something else, the tool SHALL return an argument error that names the item and SHALL forward nothing. Each entry SHALL carry `source_message_id` and `status` (`sent`, `failed`, `deleted` or `unconfirmed`), decided as `send_message` decides them, with `timeout_seconds` (1 to 1800, default 60) bounding the wait for all entries together; a pending message's result SHALL be matched by the chat id and temporary id in TDLib's answer. Only a `sent` entry SHALL carry the forwarded message's fields, when they can be read, and it SHALL always carry the new id; a `failed` entry SHALL carry `error` with TDLib's code and message (empty for code 406); an entry that is `unconfirmed` because no result arrived in time SHALL carry the temporary id and the same `note` as `send_message`. A message TDLib returns as `null` SHALL be reported `failed` with a message saying it could not be forwarded, and nothing else SHALL be reported that way: when TDLib has accepted the request but its answer for a message cannot be read, the message SHALL be reported `unconfirmed` without an id, with a `note` saying that the answer could not be read, that the message may have been forwarded, and that the chat is to be checked before forwarding again. An answer to an accepted request that departs from the format TDLib documents in one of these four ways SHALL count as unreadable: (1) it has no list, or a list without one item per id in `message_ids`, which makes it unreadable for every message; (2) an item other than `null` has no id or no chat id; (3) the answer has no type or names a type other than `messages`, or an item names a type other than `message` (an item without a type counts as a message); (4) a failed sending state has no error, or an error without a code or a message. A failed sending state SHALL otherwise be reported `failed` with the code and message TDLib gave, and any other sending state, with a known type, an unknown one or none, SHALL be waited for like a pending one whatever its other fields hold. A returned message whose full fields do not decode SHALL still be reported from its id, chat id and sending state. Once TDLib has accepted the request, the tool SHALL NOT return an error result, also when some entries failed; when TDLib refuses the request, the tool SHALL return TDLib's error, and an answer of type `error` SHALL count as a refusal also when its code or message cannot be read; without a readable code the error SHALL carry code 0 and an empty message, because the code may be 406. TDLib is not known to give an answer that departs from its format in a way this requirement and its Examples do not name, such as a type that is `null`, a sending state that is a number, or an error code beyond 32 bits. For such an answer the tool SHALL still return an error result when TDLib refuses the request, and for an accepted request one entry per id in `message_ids`, in order, and no error result; what that error or the entries it affects say is not specified. The one error result that MAY follow an accepted request is the one of the requirement "Values that are not valid JSON are reported as errors"; no answer of TDLib is known to lead to it.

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

#### Scenario: TDLib accepted the forward but its answer cannot be read

- **WHEN** TDLib accepts the request and its answer has no message list, a list of another length, or an item that is neither `null` nor a readable message
- **THEN** the tool SHALL return one entry per id in `message_ids`, report the messages it cannot read as `unconfirmed`, and SHALL NOT return an error or say they could not be forwarded

##### Example: Unreadable forward answers are unconfirmed

- **GIVEN** `message_ids` `[11, 12]`

| `messages` in TDLib's answer | Entry for 11 | Entry for 12 |
| ---------------------------- | ------------ | ------------ |
| `null` | unconfirmed, no `id` | unconfirmed, no `id` |
| `[{"id":301,"chat_id":42}]` | unconfirmed, no `id` | unconfirmed, no `id` |
| `[{"id":301,"chat_id":42}, 7]` | sent, `id` 301 | unconfirmed, no `id` |
| `[{"id":301,"chat_id":42}, {"chat_id":42}]` | sent, `id` 301 | unconfirmed, no `id` |
| `[null, {"id":302,"chat_id":42}]` | failed, could not be forwarded | sent, `id` 302 |

#### Scenario: A sending state has fields that cannot be read

- **WHEN** a forwarded message comes back with a sending state of an unknown type, or a failed state without TDLib's error
- **THEN** the unknown state SHALL be waited for, and the failed state SHALL be reported `unconfirmed` as an answer that cannot be read

##### Example: The type of a sending state decides how it is read

- **GIVEN** a forwarded message with temporary id 306, and `updateMessageSendSucceeded` for it with new id 7006 where the message is waited for

| `sending_state` in TDLib's answer | Entry |
| --------------------------------- | ----- |
| `{"@type":"messageSendingStateFuture","error":"x"}` | sent, `id` 7006 |
| `{}` | sent, `id` 7006 |
| `{"@type":"messageSendingStateFailed","error":{"code":400,"message":"PEER_ID_INVALID"}}` | failed, "PEER_ID_INVALID" |
| `{"@type":"messageSendingStateFailed"}` | unconfirmed, no `id` |

#### Scenario: TDLib refuses the request with an error that cannot be read in full

- **WHEN** TDLib answers the request with an object of type `error`
- **THEN** the tool SHALL return an error result with the fields that can be read

##### Example: An error answer is a refusal whatever its fields hold

| TDLib's answer | Error |
| -------------- | ----- |
| `{"@type":"error","code":400,"message":7}` | code 400, empty message |
| `{"@type":"error","code":true,"message":"SECRET_REASON"}` | code 0, empty message |
| `{"@type":"error","code":"406","message":"SECRET_REASON"}` | code 0, empty message |
| `{"@type":"error"}` | code 0, empty message |

#### Scenario: An object in the answer has another type

- **WHEN** TDLib's answer, or an item of its list, is an object of another type than the expected one
- **THEN** the messages it stands for SHALL be reported `unconfirmed` as an answer that cannot be read

##### Example: An object of another type is not read

- **GIVEN** `message_ids` `[11]`

| TDLib's answer | Entry for 11 |
| -------------- | ------------ |
| `{"@type":"ok","messages":[null]}` | unconfirmed, no `id` |
| `{"@type":"messages","messages":[{"@type":"chat","id":301,"chat_id":42}]}` | unconfirmed, no `id` |
| `{"@type":"messages","messages":[{"@type":"message","id":301,"chat_id":42}]}` | sent, `id` 301 |

#### Scenario: An answer departs from TDLib's format in a way that is not named

- **WHEN** TDLib accepts the request and an item of its answer holds a value TDLib does not document, other than those named above
- **THEN** the tool SHALL return one entry per id in `message_ids`, in order, and SHALL NOT return an error result

##### Example: An answer outside the documented format still has one entry per id

- **GIVEN** `message_ids` `[11, 12]`

| `messages` in TDLib's answer | Entry for 11 | Entry for 12 |
| ---------------------------- | ------------ | ------------ |
| `[{"@type":null,"id":301,"chat_id":42}, null]` | any `status` | failed, could not be forwarded |
| `[{"id":301,"chat_id":42,"sending_state":7}, null]` | any `status` | failed, could not be forwarded |
| `[{"id":301,"chat_id":42,"sending_state":{"@type":"messageSendingStateFailed","error":{"code":4000000000,"message":"X"}}}, null]` | any `status` | failed, could not be forwarded |

#### Scenario: message_ids is checked before forwarding

- **WHEN** `forward_messages` is called with `message_ids` that holds an item which is not an integer
- **THEN** the tool SHALL return an argument error and forward nothing

##### Example: Forward ids are read or refused as a whole

| `message_ids` | Result |
| ------------- | ------ |
| `[11, "12", 13]` | 11, 12 and 13 are forwarded |
| `[11, "12x", 13]` | error naming `message_ids[1]` |
| `[11, null]` | error naming `message_ids[1]` |
| `[1.5]` | error naming `message_ids[0]` |
| `[]` | error naming `message_ids` |
| absent | error naming `message_ids` |
