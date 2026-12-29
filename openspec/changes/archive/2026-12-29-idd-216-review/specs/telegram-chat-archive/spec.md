## MODIFIED Requirements

### Requirement: The sync process archives for the server

While the sync process holds TDLib, as the `telegram-sync-process` capability defines, `archive_chat_to_markdown` and `download_message_media` SHALL check their arguments in the server as always and SHALL then be run by the sync process with its TDLib, through the socket the `telegram-sync-process` capability defines. The names, the parameters, the result and the errors SHALL be those the tools have when the server uses its own TDLib: the manifest has `source: "tdlib"`, media is downloaded, and `bookmark_safe` follows the same rules.

When the sync process did not take the request, the tool SHALL do what it does while any other process holds TDLib, and SHALL say why the sync process did not run it: `archive_chat_to_markdown` archives from the local cache and says it in the source note, and `download_message_media` returns the `tdlib_in_use` error and says it in the message. These are the cases, and only these: the last heartbeat is too old for the sync process to seem to run, in which case it is not asked; the socket is missing, does not accept a connection, belongs to a process of another user, or has a path that is too long; the request is longer than the limit of the `telegram-sync-process` capability, in which case it is not sent; the request could not be sent; the sync process refused it.

When the request was sent and the connection ends without an answer, the tool SHALL return `isError: true` with a JSON object whose `type` is `sync_process_unavailable`, and SHALL NOT archive from the local cache: the request can still be running or have written day files. The message SHALL say so, and that running it again is safe.

#### Scenario: Archive through the sync process

- **WHEN** `archive_chat_to_markdown` is called while the sync process holds TDLib and is synced
- **THEN** the manifest reports `source: "tdlib"` and `bookmark_safe: true`, and no TDLib client is created in the server process

##### Example: one archive and one download handed over

| Call | Sync process | Result |
| --- | --- | --- |
| archive of chat 777 after 9000 | runs, 2 new messages | the manifest, `source: "tdlib"`, `new_messages: 2`, `bookmark_safe: true` |
| media of message 5 in chat 777 | runs | the result with `path` and `size` |
| archive with a relative `output_dir` | is not asked | the same refusal as without a sync process |
| archive of chat 777 | reports the TDLib error 429 | the same `tdlib_error` as without a sync process |
| archive of chat 777 | takes the request and ends the connection | `sync_process_unavailable`, no day file written by the server |

#### Scenario: The sync process does not take the request

- **WHEN** one of the two tools is called while the sync process holds TDLib and does not take the request
- **THEN** the tool does what it does while another process holds TDLib, and says why

##### Example: archive and media without the sync process

| Sync process | Archive | Media | Both name |
| --- | --- | --- | --- |
| no socket | from the local cache | `tdlib_in_use` | that its socket is not there |
| a socket nobody serves | from the local cache | `tdlib_in_use` | that nothing answers at its socket |
| a heartbeat 400 seconds old | from the local cache, not asked | `tdlib_in_use`, not asked | the 400 seconds |
| refuses because it is ending | from the local cache | `tdlib_in_use` | the refusal |
