## MODIFIED Requirements

### Requirement: Reader answers five tools with the TDLib-mode JSON fields

The local reader SHALL answer `get_chats`, `search_chats`, `get_chat_history`, `search_messages` and `dump_chat_to_markdown`. Chat objects SHALL use the fields `id`, `title`, `type` and, when the cache holds a message for the chat, `last_message` (the newest cached message; one that cannot be decoded appears as "Undecodable records are reported, not guessed" describes). Message objects SHALL use the fields `id`, `chat_id`, `date`, `sender`, `is_outgoing`, `type`, `text` or `caption` when present, `content_type` when present, and `sending_state` as "Messages that were not sent are marked" of the `telegram-history-export` capability defines. A field the reader cannot determine SHALL be omitted rather than filled with a placeholder value. A message whose decoded internal content type is `Audio` SHALL have `type` `audio`, as in TDLib mode. A message whose `type` is `other` SHALL carry `content_type`, the TDLib API constructor name that TDLib 1.8.60's `get_message_content_object` returns for its internal content type (for example `messageContact` for `Contact`, `messageBasicGroupChatCreate` for `ChatCreate`), when that function returns one constructor for that internal type whatever the payload. For the 12 internal content types where it chooses between constructors, `content_type` SHALL be what the requirement "Names of content types that depend on the stored record" gives, or omitted where that requirement says so. The `type` of a decoded message SHALL follow from its internal content type alone. For a named internal content type that is the `type` TDLib mode gives for most messages of that type, but not for all, because TDLib mode also looks at the payload: for example, it reports a `Text` message that is a single emoji, when the emoji has an animation or is a custom emoji, as `other` (`messageAnimatedEmoji`), and it replaces content it rejects as invalid when it loads the message, such as a `Photo` message whose photo is empty, with `other` (`messageUnsupported`). The reader does not check the payload for either, so it reports those messages as `text` and `photo`. A message whose `type` is not `other` SHALL NOT carry `content_type`. `get_chat_history` SHALL accept the same arguments as in TDLib mode, including its date range filters, `format` and `utc_offset`. Without `format`, or with `format: "json"`, the message objects SHALL be exactly as above. With `format: "lines"`, the reader's messages SHALL be written in the line format defined by the `telegram-history-export` capability, taking the chat type from the cache, user display names from the user records in the cache, and chat titles from the chat records in the cache; a name the cache does not hold SHALL fall back to `User <user_id>` or `Chat <chat_id>`, and a chat whose type the cache does not hold SHALL be treated as a group. `search_chats` SHALL match chats as the `telegram-chat-search` capability defines. `dump_chat_to_markdown` SHALL produce the Markdown format defined by the `telegram-history-export` capability. Message text SHALL come from decoding the message `data`, not from the `text` column. `search_messages` SHALL return the messages whose decoded text contains the query as a case-insensitive substring.

#### Scenario: Search matches decoded text

- **WHEN** `search_messages` is called with query `HELLO` for a chat whose cached messages decode to the texts "hello there" and "bye"
- **THEN** the result contains only the message whose text is "hello there"

#### Scenario: Chat history from the local cache

- **WHEN** `get_chat_history` is called for a private chat whose messages exist in the cache
- **THEN** the first content item is a JSON array of message objects ordered as in TDLib mode, each with `id`, `chat_id`, `date`, `sender`, `is_outgoing`, `type`, and `text` for text messages

##### Example: one text message

- **GIVEN** the cache holds message 5242880 in chat 777 sent by user 1001 at Unix time 1760000000 with text "hello"
- **WHEN** `get_chat_history` is called with `chat_id` 777
- **THEN** the array contains `{"id":5242880,"chat_id":777,"date":1760000000,"sender":{"type":"user","user_id":1001},"is_outgoing":false,"type":"text","text":"hello"}`

#### Scenario: Content type of a message the reader does not map

- **WHEN** the reader decodes a cached message as far as its content, and the internal content type is outside the types the reader maps to a named `type`
- **THEN** its object has `type` `other`, and `content_type` when TDLib names that internal type with one constructor, or when the stored record or the chat tells which of several it is

##### Example: a cached contact carries its content type

- **GIVEN** the cache holds message 5242880 in chat 777 sent by user 1001 at Unix time 1760000000 whose internal content type is 8 (`Contact`)
- **WHEN** `get_chat_history` is called with `chat_id` 777
- **THEN** the array contains `{"id":5242880,"chat_id":777,"date":1760000000,"sender":{"type":"user","user_id":1001},"is_outgoing":false,"type":"other","content_type":"messageContact"}`

##### Example: every internal content type has its type and name

- **GIVEN** a cached message for each internal content type from 0 to 85, whose record ends right after the type except that a `Text` record carries its text
- **WHEN** the reader decodes them
- **THEN** each has the `type` `text` 0, `animation` 1, `audio` 2, `document` 3, `photo` 4, `sticker` 5, `video` 6, `voice_note` 7, `location` 9 and 35, `video_note` 31, `poll` 40, otherwise `other`; among the 74 reported as `other`, the 12 with more than one constructor have no `content_type`, because what decides between them is missing, and the other 62 have the constructor `get_message_content_object` returns for them, and no message with a named `type` has `content_type`

#### Scenario: Audio from the local cache

- **WHEN** the reader decodes a cached message as far as its content, and the internal content type is 2 (`Audio`)
- **THEN** its object has `type` `audio` and no `content_type`

##### Example: a cached audio message

- **GIVEN** the cache holds message 5242880 in chat 777 sent by user 1001 at Unix time 1760000000 whose internal content type is 2 (`Audio`)
- **WHEN** `get_chat_history` is called with `chat_id` 777, and `dump_chat_to_markdown` is called for the same chat
- **THEN** the array contains `{"id":5242880,"chat_id":777,"date":1760000000,"sender":{"type":"user","user_id":1001},"is_outgoing":false,"type":"audio"}`, and the dump writes the message as `[audio]`

#### Scenario: A named type follows the internal content type, not the payload

- **WHEN** the reader decodes a cached text message whose whole text is one emoji
- **THEN** its object has `type` `text`, the emoji as `text`, and no `content_type`, although TDLib mode can report that message as `other` with `content_type` `messageAnimatedEmoji`

##### Example: a one-emoji text stays text

- **GIVEN** a cached message whose internal content type is 0 (`Text`) and whose text is `👍`
- **WHEN** the reader decodes it
- **THEN** its object has `type` `text`, `text` `👍` and no `content_type`

#### Scenario: History pages strictly below from_message_id, like TDLib

- **WHEN** `get_chat_history` is called with a non-zero `from_message_id`, with or without `max_messages`
- **THEN** the result starts at the newest cached message whose id is below `from_message_id`, and does not include the message `from_message_id` itself, as TDLib's `getChatHistory` at offset 0 does

##### Example: paging with the lowest id returned

- **GIVEN** chat 777 holds messages 5242880, 6291456 and 7340032 in the cache
- **WHEN** `get_chat_history` is called with `chat_id` 777, `limit` 1, and `from_message_id` set each time to the lowest id of the previous page (0 at first)
- **THEN** the pages are `[7340032]`, `[6291456]`, `[5242880]`, then `[]`, and no message appears twice

#### Scenario: Chat history as lines from the local cache

- **WHEN** `get_chat_history` is called with `format: "lines"` while another process holds TDLib
- **THEN** the first content item is in the line format, with sender names taken from the cache, the second content item is the local-cache source note, and the last is the message-text notice

##### Example: basic group from the cache

- **GIVEN** the cache holds basic group -42 titled "Study Group" with message 2097152 from user 777 (cached name "Bob" "Chen") at Unix time 1760000200 with text "bye" and message 1048576 from user 1001 (cached name "Ada" "Lovelace") at 1760000100 with text "hello there"
- **WHEN** `get_chat_history` is called with `chat_id` -42, `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the first content item is the three lines `senders: {"Ada Lovelace":1001,"Bob Chen":777}`, `2097152 2025-10-09T16:56:40+08:00 in Bob Chen: bye` and `1048576 2025-10-09T16:55:00+08:00 in Ada Lovelace: hello there`

#### Scenario: Sender missing from the cache

- **WHEN** a group message in a `format: "lines"` result was sent by user 1009, whose record the cache does not hold
- **THEN** its line names the sender `User 1009` and the `senders` object maps `User 1009` to 1009

##### Example: user 1009 is not in the cache

- **GIVEN** the cache holds basic group -42 with one message, 1048576 from user 1009 at Unix time 1760000100 with text "hi", and no record for user 1009
- **WHEN** `get_chat_history` is called with `chat_id` -42, `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the first content item is the two lines `senders: {"User 1009":1009}` and `1048576 2025-10-09T16:55:00+08:00 in User 1009: hi`

#### Scenario: Chat type missing from the cache

- **WHEN** `get_chat_history` with `format: "lines"` reads a chat whose record the cache does not hold
- **THEN** its lines name the senders, as in a group

##### Example: chat 1009 has messages but no record

- **GIVEN** the cache holds message 1048576 in chat 1009 from user 1001 (cached name "Ada" "Lovelace") at Unix time 1760000100 with text "hi", and no record for chat 1009
- **WHEN** `get_chat_history` is called with `chat_id` 1009, `format: "lines"` and `utc_offset: "+08:00"`
- **THEN** the first content item is the two lines `senders: {"Ada Lovelace":1001}` and `1048576 2025-10-09T16:55:00+08:00 in Ada Lovelace: hi`

#### Scenario: Unread count omitted

- **WHEN** `get_chats` is answered by the reader and the unread count is not decodable from the cache
- **THEN** chat objects omit `unread_count` instead of reporting 0
