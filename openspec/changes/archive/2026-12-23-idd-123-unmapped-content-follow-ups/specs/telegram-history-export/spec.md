## ADDED Requirements

### Requirement: Message objects of type other name their TDLib content

In TDLib mode, a message object whose `type` is `other` SHALL carry `content_type`, the TDLib constructor name of the message's content (for example `messageContact`). For these seven kinds, and no other, it SHALL also carry the fields listed: `messageContact` — `contact_name` and `contact_user_id`; `messageDice` — `emoji` and `value`; `messageCall` — `duration`, `is_video` and `discard_reason`; `messageStory` — `story_poster_chat_id`, `story_id` and `via_mention`; `messageVenue` — `title`, `address`, `latitude` and `longitude`; `messageAnimatedEmoji` — `emoji`; `messagePinMessage` — `pinned_message_id`. A contact's phone number and vCard SHALL NOT be included. TDLib writes 0 for a `contact_user_id` or `pinned_message_id` it does not know and for the `value` of a dice that has no final state yet; each of these three fields SHALL be left out when it is 0.

`content_type` and `discard_reason` SHALL be a constructor name only: an ASCII lower-case letter followed by nothing but ASCII letters and digits. When the server cannot read such a name, the field SHALL be `unknown`; text printed from the content itself SHALL NOT appear in it.

A field that comes from the content, of any `type`, SHALL NOT replace the message's own `id`, `chat_id`, `date`, `sender` or `is_outgoing`, or its `file`.

The descriptions of the tools `get_chat_history` and `search_messages` SHALL say that a message of type `other` carries `content_type`, because an MCP client reads the tool list and not the README.

#### Scenario: Contact in the message JSON

- **WHEN** `get_chat_history` returns a message that shares a contact
- **THEN** its message object says that it is a contact and whose, without the phone number or the vCard

##### Example: a shared contact

- **GIVEN** a message whose content is `messageContact` for `Ann` `Lee`, user id 42, with a phone number and a vCard
- **WHEN** its content fields are read
- **THEN** they are `type` `other`, `content_type` `messageContact`, `contact_name` `Ann Lee` and `contact_user_id` 42, and nothing else

#### Scenario: Name that cannot be read

- **WHEN** a content value gives no constructor name, as it could after a change in the TDLib binding
- **THEN** the name is reported as `unknown`

##### Example: a printed payload is never a name

- **GIVEN** a value that is not an enum case and prints as `Contact(phoneNumber: "+15550100")`, one that prints as the single word `ann`, and enum cases that print as `messageContact` followed by a line break and as `messageÉcole`
- **WHEN** their constructor names are read
- **THEN** each is `unknown`

#### Scenario: Dice without a final state

- **WHEN** a dice message is returned while TDLib gives its value as 0
- **THEN** its message object has no `value`

##### Example: a dice before and after it settles

- **GIVEN** two `messageDice` contents with the emoji `🎲`, one with the value 0 and one with the value 5
- **WHEN** their content fields are read
- **THEN** the first has `emoji` `🎲` and no `value`, and the second has `emoji` `🎲` and `value` 5

#### Scenario: Content field named like a message field

- **WHEN** a content field has the same name as one of the message's own fields
- **THEN** the message's own value stays

##### Example: the message's own id stays

- **GIVEN** a message with `id` 5 and `chat_id` 777, and content fields `id` 9 and `title` `Cafe`
- **WHEN** the message object is built
- **THEN** it has `id` 5, `chat_id` 777 and `title` `Cafe`

#### Scenario: Tool list names the field

- **WHEN** an MCP client lists the tools
- **THEN** it can learn of `content_type` without the README

##### Example: both reading tools describe content_type

- **GIVEN** the server's tool list
- **WHEN** the descriptions of `get_chat_history` and `search_messages` are read
- **THEN** each contains `content_type` and `other`
