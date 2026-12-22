## MODIFIED Requirements

### Requirement: Single message media download tool

The server SHALL expose an MCP tool `download_message_media` with a required integer `chat_id`, a required integer `message_id` and a required absolute path `output_dir`. It SHALL save the message's media under `<output_dir>/<chat_id>/media/<message_id>/` using the media download rule and return a JSON object with `message_id`, `type`, `path` (the absolute path of the saved file) and `size`, without message text or caption. When the file already exists it SHALL return its path without downloading again. A message without a file this tool downloads (a file of one of the types `photo`, `video`, `document`, `audio`, `voice_note`, `video_note`, `animation` and `sticker`) SHALL produce `isError: true` and an error saying `message <message_id> is <name>, which has no media file this tool downloads`, where `<name>` is the message's `content_type` when it has one and its `type` otherwise, or `message <message_id> has no media file this tool downloads` when it has neither. The text SHALL NOT claim that the message has no file at all, because some contents of type `other` carry one (a game or a chat photo, for example). While another process holds TDLib the tool SHALL return the `tdlib_in_use` error.

#### Scenario: Viewing one photo

- **WHEN** `download_message_media` is called for message 5243904 (a photo) in chat 777 with `output_dir` `/tmp/view`
- **THEN** the result has `path` `/tmp/view/777/media/5243904/photo.jpg` and that file exists

#### Scenario: Text message

- **WHEN** `download_message_media` is called for a text message
- **THEN** the result has `isError: true` and no file is written

##### Example: a text message and a shared contact

- **GIVEN** message 1, a text message, and message 2, whose `type` is `other` and `content_type` is `messageContact`
- **WHEN** `download_message_media` is called for each
- **THEN** the errors are `message 1 is text, which has no media file this tool downloads` and `message 2 is messageContact, which has no media file this tool downloads`, and nothing is downloaded
