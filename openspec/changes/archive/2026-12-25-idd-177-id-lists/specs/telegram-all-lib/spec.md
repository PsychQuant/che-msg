## ADDED Requirements

### Requirement: A list of ids is read or refused as a whole

`message_ids` of `delete_messages` and `mark_as_read`, and `user_ids` of `create_group`, SHALL be a list of one or more integers, each a number or its decimal text. When any item is something else, the tool SHALL return an argument error that names the item by its position, counted from 0, and SHALL send no request for the call. When the argument is absent, null, empty or not a list, the error SHALL name the argument. `create_group` without a `title` SHALL return an error that names `title`. The same reading applies to `message_ids` of `forward_messages`, whose own requirement states it.

#### Scenario: One item is not an integer

- **WHEN** `delete_messages`, `mark_as_read` or `create_group` is called with a list that holds an item which is not an integer
- **THEN** the tool returns an argument error that names the item, and no message is deleted or marked as read and no group is created

##### Example: id lists

| List | Result |
| ---- | ------ |
| `[11, "12", 13.0]` | 11, 12, 13 |
| `[11, "12x", 13]` | error naming item 1 and quoting `12x` |
| `[11, null]` | error naming item 1 |
| `[1.5]` | error naming item 0 |
| `[true]` | error naming item 0 |
| `[]` | error naming the argument |
| `"11"` | error naming the argument and saying that it must be a list of integers |
| null | error naming the argument |
| absent | error naming the argument |
