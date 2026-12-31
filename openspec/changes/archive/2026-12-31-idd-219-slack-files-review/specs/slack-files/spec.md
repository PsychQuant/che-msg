## MODIFIED Requirements

### Requirement: Direct messages in a file list

Without `conversation_id` and without `include_direct_messages` true, `list_files`, and `save_files` with `all`, SHALL use a file only when one of its conversations is known to be a channel, public or private. Such a file SHALL count as a file of the channel wherever else it is shared. A file whose conversations are all direct messages, group ones included, SHALL be left out and counted in `direct_message_files_left_out`.

An id SHALL count as a channel only when Slack answered for that id with both `is_im` and `is_mpim` false, and as a direct message when one of them is true. The field of the file in which an id stands SHALL NOT make it a channel; an id only in `ims` that the list does not name a channel SHALL count as a direct message. The answers are the user's own conversation list, read once in a call, and `conversations.info` for an id in `channels` or `groups` that the list does not have or does not give both flags for. A call SHALL ask `conversations.info` only for files without a known channel, once for each id, for at most 100 ids, and under the requirement "Request pacing" of the `slack-web-client` capability.

A file with no known channel for which an id stays unknown, or for which Slack names no conversation, SHALL be left out too. This is so when `conversations.info` answers with an error or without the two flags or for another id, and when the 100 ids are used up. These files SHALL be counted in `undetermined_files_left_out`, apart from those of direct messages, and `undetermined_file_ids` SHALL have their ids, at most 1000, without names or titles; `note` SHALL say to ask for them with `include_direct_messages` or by `file_ids`, and `complete` of `save_files` SHALL be false. When the conversation list cannot be read, and on an invalid session, a rate limit or a network error, the call SHALL fail.

A conversation named by `conversation_id` SHALL be used whatever it is, and files named by `file_ids` SHALL be saved wherever they are shared.

#### Scenario: Files of direct messages

- **WHEN** a whole workspace is listed without `include_direct_messages`
- **THEN** only files with a known channel are listed, and the others are counted

##### Example: which files the whole workspace has

- **GIVEN** the conversation list has C01, a channel, G01, a private channel, G02 and C09, group direct messages, and D01, a direct message; `conversations.info` says that C77 is a channel and C78 an archived group direct message, and answers `channel_not_found` for C79 and G99

| `channels` | `groups` | `ims` | Outcome |
| --- | --- | --- | --- |
| C01 | | | listed |
| | G01 | | listed |
| | | D01 | direct message |
| | G02 | | direct message |
| C09 | | | direct message |
| C01 | | D01 | listed |
| | G99 | | undetermined |
| | | | undetermined |
| C77 | | | listed |
| C78 | | | direct message |
| C79 | | | undetermined |
| C80, C01 | | | listed, C80 not asked about |
| | | D99 | direct message |
| C79 | | D01 | undetermined |

## ADDED Requirements

### Requirement: Quarantine of saved files

Every uploaded file and canvas SHALL get the macOS attribute `com.apple.quarantine`, of the type for an attachment received in a message, before it is put in place. A file that cannot be marked SHALL NOT be saved: it SHALL be `failed` with a reason that names the attribute, a copy saved before SHALL stay, and the other files SHALL be saved.

#### Scenario: A saved file is quarantined

- **WHEN** `save_files` has saved a file
- **THEN** the file has the `com.apple.quarantine` attribute

##### Example: uploaded file and canvas

- **GIVEN** an uploaded file F1 and a canvas F2 in C01
- **WHEN** `save_files` is called with `all` true, and again after the canvas changed
- **THEN** `T01/C01/files/a-F1.png` and `T01/C01/files/Plan-F2.html` have the attribute with the type `LSQuarantineTypeInstantMessageAttachment` after each call
