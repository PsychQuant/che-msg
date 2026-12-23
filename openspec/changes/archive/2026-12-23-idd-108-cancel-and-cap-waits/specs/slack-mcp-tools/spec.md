## MODIFIED Requirements

### Requirement: Send message

`send_message` SHALL take a required `conversation_id`, a required non-empty `text` of at most 40000 characters and an optional `thread_ts`, post the message as the user with `chat.postMessage`, and return the new message's `ts` and conversation id. When `thread_ts` is given the message SHALL be posted as a reply in that thread. When the call fails in a way after which the message may still have been posted — a network error, an answer that is not the expected JSON, an HTTP status other than 200 and 429 (a rate limit, which Slack answers without posting), or Slack's `internal_error` or `fatal_error` — the error result SHALL say that the message may have been posted, and tell the caller to check the conversation before sending again. A call cancelled while its `chat.postMessage` request is in flight SHALL say the same; one cancelled before the request was sent SHALL post nothing and SHALL NOT say so.

#### Scenario: Reply in a thread

- **WHEN** `send_message` is called with `conversation_id` `C01`, `text` `收到`, and `thread_ts` `1730000000.000100`
- **THEN** `chat.postMessage` is called with `channel=C01`, `text=收到` and `thread_ts=1730000000.000100`, and the result returns the new `ts`

#### Scenario: internal_error may have posted

- **WHEN** `chat.postMessage` answers `{"ok": false, "error": "internal_error"}`
- **THEN** the result has `isError: true` and says the message may have been posted, and tells the caller to check the conversation before sending again

#### Scenario: A cancelled send may have posted

- **WHEN** a `send_message` call is cancelled while Slack has its `chat.postMessage` request and has not answered
- **THEN** the result has `isError: true`, says that the call was cancelled and that the message may have been posted, and tells the caller to check the conversation before sending again

##### Example: cancelled in flight and cancelled before it was sent

| Cancelled | Requests sent | Says the message may have been posted |
| --- | --- | --- |
| after `chat.postMessage` was sent, before its answer | 1 | yes |
| before `chat.postMessage` was sent | 0 | no |
