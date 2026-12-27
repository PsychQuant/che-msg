## ADDED Requirements

### Requirement: Users that were not added to a group are reported

TDLib answers a request that adds people to a group with a success and a list of the users that were not added, each with its user id and whether a Telegram Premium subscription would have allowed adding it. The list SHALL reach the caller:

- When the list of an `addChatMember` answer is not empty, `TDLibClient.addChatMember` and the `add_chat_member` tool SHALL fail with an error that names the user id and the chat id, says that the user was not added, and says that a Telegram Premium subscription would have allowed it when TDLib says so and only then. The error SHALL NOT state a reason as certain, because TDLib gives none. When the list is empty the answer is `{"ok": true}`.
- When the list of a new group is not empty, `TDLibClient.createGroup` and the `create_group` tool SHALL still answer with a success, because the group exists, and the answer SHALL hold `not_added`: one object per listed user in TDLib's order, with exactly the fields `user_id` and `premium_would_allow`. This applies to the answer with the chat and to the answer with a `note` alike. When the list is empty the answer SHALL NOT hold `not_added`.

#### Scenario: Adding one user to a group

- **WHEN** `add_chat_member` is called and TDLib answers the request without an error
- **THEN** the tool answers `{"ok": true}` only when TDLib lists nobody as not added, and with an error otherwise

##### Example: answers to adding one user

- **GIVEN** user 1002 is to be added to chat -5012

| TDLib's list of users not added | Result |
| ------------------------------- | ------ |
| empty | `{"ok": true}` |
| 1002, Premium would not allow it | error `User 1002 was not added to chat -5012. Telegram gives no reason; the user's privacy settings may not allow it.` |
| 1002, Premium would allow it | the same error, followed by ` A Telegram Premium subscription would have allowed it.` |

#### Scenario: Creating a group with several users

- **WHEN** `create_group` creates a group and TDLib lists users that were not added
- **THEN** the answer is a success that holds the group and lists these users in `not_added`

##### Example: answers to creating a group

- **GIVEN** TDLib created the group with chat id -5012

| TDLib's list of users not added | Reading the group back | Answer |
| ------------------------------- | ---------------------- | ------ |
| empty | `{"id": -5012, "title": "Trip"}` | `{"id":-5012,"title":"Trip"}` |
| 1003 (Premium would allow it), 1002 (it would not) | `{"id": -5012, "title": "Trip"}` | `{"id":-5012,"not_added":[{"premium_would_allow":true,"user_id":1003},{"premium_would_allow":false,"user_id":1002}],"title":"Trip"}` |
| 1002 (Premium would not allow it) | fails with `tdlibError(code: 500, message: "Request aborted")` | exactly `id` -5012, the `note` of "read-back results" for this error, and `not_added` `[{"premium_would_allow":false,"user_id":1002}]` |

## MODIFIED Requirements

### Requirement: create_group reports a group it could not read back

`TDLibClient.createGroup` creates the group with one request and reads the new chat with a second one. When the first request succeeded and the second one fails for any reason, including a session that is closing, `createGroup` and the `create_group` tool SHALL answer with a success, not with an error: an object with the fields `id`, the chat id TDLib gave the new group, and `note`, with `not_added` when TDLib lists users that were not added ("Users that were not added to a group are reported"), and with no other field. The `note` SHALL say that the group was created and that it is not to be created again, and SHALL end with the description of the error of the second request. The answer SHALL NOT hold a title or any other detail of the chat, because none was read. When the second request succeeds the answer is the chat, without a `note`. When the first request fails, the call fails with its error.

#### Scenario: Reading the new group back fails

- **WHEN** TDLib created the group and the request that reads it back fails
- **THEN** the answer is a success with the chat id of the group and a `note`

##### Example: read-back results

- **GIVEN** TDLib created the group with chat id -5012

| Second request | Answer |
| -------------- | ------ |
| succeeds with `{"id": -5012, "title": "Trip"}` | `{"id":-5012,"title":"Trip"}` |
| `tdlibError(code: 500, message: "Request aborted")` | `id` -5012 and the `note` `The group was created, and id is its chat id. Do not create it again: that makes a second group. Only reading its details back failed: TDLib error 500: Request aborted` |
| `tdlibError(code: 406, message: "")` | `id` -5012 and a `note` that ends with `failed: TDLib error 406: ` |
| `sessionClosed` | `id` -5012 and a `note` that ends with the description of `sessionClosed` |
