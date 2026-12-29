## MODIFIED Requirements

### Requirement: send_message answers after the send result

After TDLib creates a text message, `send_message` SHALL answer only once the message's send result is known or `timeout_seconds` (an integer from 1 to 1800, default 60) has passed. A message TDLib returns without a sending state SHALL count as sent; a message in the pending state SHALL take its result from `updateMessageSendSucceeded`, `updateMessageSendFailed` or `updateDeleteMessages` (with `from_cache` false), matched by chat id and temporary id. The answer SHALL be the message object the tool returned before this change, with these differences:

- sent: `id` SHALL be the new message id from TDLib and `status` SHALL be `sent`;
- failed: the tool SHALL return an error result carrying TDLib's error code and message, and the message SHALL be empty when the code is 406;
- deleted before it was sent: the tool SHALL return an error result saying the message was deleted before it was sent;
- no result within `timeout_seconds`: `status` SHALL be `unconfirmed`, `id` SHALL stay the temporary id, and `note` SHALL say that the message may already have been sent, that its id will change, and that the chat is to be checked before sending again or editing. An unconfirmed message SHALL NOT be reported as an error, and nothing SHALL be cancelled.

When the call is cancelled, `send_message` and `forward_messages` SHALL wait no longer for a result; the message is still sent.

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


<!-- @trace
source: idd-130-send-result-wait
updated: 2026-12-22
code:
  - che-telegram-all-mcp/CHANGELOG.md
  - che-telegram-all-mcp/README.md
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/HandlerArgs.swift
  - che-telegram-all-mcp/Sources/CheTelegramAllMCPCore/Server.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/ForwardResult.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/SendResultWaiter.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/SendSettle.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient+SendFiles.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibClient.swift
  - che-telegram-all-mcp/Sources/TelegramAllLib/TDLibRequests.swift
  - che-telegram-all-mcp/Sources/telegram-all/TelegramAllCLI.swift
  - che-telegram-all-mcp/Tests/CheTelegramAllMCPTests/SendResultToolsTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllCLITests/SendCommandTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/ForwardResultTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/RawAnswerTests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/SendFailure406Tests.swift
  - che-telegram-all-mcp/Tests/TelegramAllLibTests/SendSettleTests.swift
  - plugins/che-telegram-mcp/CHANGELOG.md
  - plugins/che-telegram-mcp/README.md
  - plugins/che-telegram-mcp/skills/send/SKILL.md
  - plugins/che-telegram-mcp/skills/telegram-messaging/SKILL.md
-->

#### Scenario: A cancelled call stops waiting for the result

- **WHEN** a call that sends a text or forwards messages is cancelled before the send result is known
- **THEN** it ends at once, and the messages without a result count as `unconfirmed`

##### Example: cancelled while it waits and before

- **GIVEN** a pending message 301 without a result, and a timeout of 10 seconds
- **WHEN** the call is cancelled while it waits, and in a second run before it begins to wait
- **THEN** each time it ends before the timeout with `unconfirmed`
