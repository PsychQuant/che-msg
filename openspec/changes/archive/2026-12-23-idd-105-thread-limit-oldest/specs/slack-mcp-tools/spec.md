## MODIFIED Requirements

### Requirement: Conversation read tools

`list_conversations` SHALL return the conversations the user is a member of, covering public channels, private channels, direct messages and group direct messages, each with its id, type and name (for a direct message, the other user's display name). `get_conversation_history` SHALL take a required `conversation_id` and optional `limit` (1 to 200, default 50), `oldest` and `latest` timestamps, and return messages newest first with `ts`, sender, text and, for a thread parent, `reply_count`. `get_thread_replies` SHALL take a required `conversation_id` and `thread_ts` and optional `limit` (1 to 200, default 200) and `oldest` timestamp. Without `oldest` it SHALL return the parent followed by the thread's first replies, oldest first; with `oldest` it SHALL return only the replies after that timestamp, oldest first, without the parent. `limit` SHALL count replies, not the parent, and `has_more` SHALL be true when Slack says that the thread has more or when replies were left out to fit `limit`, so that calling again with the `ts` of the last reply returned as `oldest` reads a thread of any length to its end. `get_user` SHALL take a required `user_id` and return the user's display name, real name and whether the account is a bot. An argument outside its allowed form or range SHALL produce `isError: true` naming the argument, without calling Slack.

#### Scenario: Limit out of range is refused

- **WHEN** `get_conversation_history` is called with `limit` 500
- **THEN** the result has `isError: true`, names `limit`, and no request is sent to Slack

##### Example: thread arguments refused before Slack is called

| `get_thread_replies` argument | Value | Names |
| --- | --- | --- |
| `limit` | `0` | `limit` |
| `limit` | `201` | `limit` |
| `limit` | `"50"` (a string) | `limit` |
| `oldest` | `1730000310.0001` (a number) | `oldest` |
| `oldest` | `"yesterday"` | `oldest` |

#### Scenario: A thread is read in parts

- **WHEN** `get_thread_replies` is called again with the `ts` of the last reply it returned as `oldest`, until `has_more` is false
- **THEN** every reply of the thread is returned exactly once, in order, and the parent only by the first call

##### Example: three replies with a limit of 1

- **GIVEN** the thread `1730000300.000300` with the replies `1730000310.000310`, `1730000320.000320` and `1730000330.000330`, whether or not Slack counts the parent in its own `limit` and whether or not it repeats the parent when asked for later replies
- **WHEN** `get_thread_replies` is called with `limit` 1, first without `oldest` and then with the `ts` of the last reply returned
- **THEN** the three calls return the parent and `1730000310.000310`, then `1730000320.000320`, then `1730000330.000330`, with `has_more` true, true and false
