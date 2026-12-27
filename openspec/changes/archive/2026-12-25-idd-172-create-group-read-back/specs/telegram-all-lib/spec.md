## ADDED Requirements

### Requirement: create_group reports a group it could not read back

`TDLibClient.createGroup` creates the group with one request and reads the new chat with a second one. When the first request succeeded and the second one fails for any reason, including a session that is closing, `createGroup` and the `create_group` tool SHALL answer with a success, not with an error: an object with exactly two fields, `id`, the chat id TDLib gave the new group, and `note`. The `note` SHALL say that the group was created and that it is not to be created again, and SHALL end with the description of the error of the second request. The answer SHALL NOT hold a title or any other detail of the chat, because none was read. When the second request succeeds the answer is the chat, without a `note`. When the first request fails, the call fails with its error.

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
