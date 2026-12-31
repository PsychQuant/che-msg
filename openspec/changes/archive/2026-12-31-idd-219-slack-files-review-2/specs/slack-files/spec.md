## MODIFIED Requirements

### Requirement: Listing files

`list_files` SHALL list the files of one workspace, or with `conversation_id` those of one conversation, without downloading anything. It SHALL read `files.list` as the `slack-web-client` capability defines, 100 files a page, from `page` (an integer from 1 to 100000, default 1) on, until it has 100 files, has read 10 pages or is at the end. The result SHALL have `has_more` true and `next_page`, the page to go on with, unless the end was reached.

A file of the mode `file_access`, which comes without its facts, SHALL be asked for once with `files.info`, for at most 100 files in a call, and be treated by what comes back; when Slack answers with an error it SHALL stay as it is.

Each file SHALL have `id`, `kind` and `conversation_ids`, and where Slack gives them `name`, `title`, `type`, `mode`, `size`, `created` in UTC and `user_id`. A file of the kind `external` SHALL have `url`, its address, unless that is an address of Slack, is not `http` or `https`, or holds a user name or password. The result SHALL NOT contain any other address of a file, nor a credential.

#### Scenario: An entry of the list

- **WHEN** files of several kinds are listed
- **THEN** each has the fields Slack gave, and only an external one an address

##### Example: what is returned for each kind

| File | `kind` | `url` |
| --- | --- | --- |
| uploaded, with `url_private_download` | `uploaded` | absent |
| external, at `https://docs.example.com/d/1?x=2` | `external` | `https://docs.example.com/d/1?x=2` |
| mode `tombstone` | `deleted` | absent |
| canvas | `canvas` | absent |

#### Scenario: Pages of the list

- **WHEN** a call has 100 files or has read 10 pages, or is at the end
- **THEN** it says whether to go on and where

##### Example: when more is said to come

- **GIVEN** 100 files on page 1, none on page 2 and one on page 3, and Slack counts 3 pages
- **WHEN** `list_files` is called without `page` and then with `page` 2
- **THEN** the first result has 100 files, `has_more` true and `next_page` 2, and the second has the file of page 3 and `has_more` false

### Requirement: Saving files

`save_files` SHALL save either the files named in `file_ids` (1 to 100 ids) or, with `all` true, those `list_files` lists with the same `conversation_id` and `include_direct_messages`; a call with both or neither, or with a filter and `file_ids`, SHALL be refused before the Keychain is read. Files of the kinds `uploaded` and `canvas` SHALL be saved. A file of the kind `external` SHALL only be listed, with its address as `list_files` gives it. A file of another kind SHALL be reported as `unavailable` with the reason.

The result SHALL name each file with its `status`, one of `saved`, `skipped`, `failed`, `link` and `unavailable`, with the `path` relative to `output_dir` or the `reason`, and SHALL have the number of files of each status. It SHALL name at most 300 files, the failed ones first and the skipped ones last, and say how many it does not name. A file that fails SHALL NOT keep the others from being saved.

`complete` SHALL be true only when the list was read to its end, no file was left out as undetermined, every wanted file was looked at, and none failed or was left. It says nothing about files this tool cannot save: `cannot_be_saved` SHALL have the number of those with the status `link` or `unavailable`, and when it is not 0 the note SHALL say so.

#### Scenario: What is saved

- **WHEN** `save_files` is called with `all` true
- **THEN** uploaded files and canvases are written and the others are reported, with `cannot_be_saved` 2 and `complete` true for the files below

##### Example: one file of each kind

| File | `status` | Written |
| --- | --- | --- |
| uploaded `a.png`, F1, in C01 | `saved` | `T01/C01/files/a-F1.png` |
| canvas `Plan`, F2, in C01, sent as HTML | `saved` | `T01/C01/files/Plan-F2.html` |
| external, F3 | `link` | nothing |
| deleted, F4 | `unavailable` | nothing |
| uploaded, F5, only in D01 | counted in `direct_message_files_left_out` | nothing |

### Requirement: Where files are saved

A file SHALL be saved in `<output_dir>/<team_id>/<conversation_id>/files/`. For `output_dir` the rules of the `slack-chat-archive` capability SHALL hold: an absolute path, not inside a `.claude` directory, a warning inside a git work tree, directories with the permissions 0700 and files with 0600, and nothing written through a symbolic link below `output_dir`. A directory or a file that is a link SHALL fail the files that would go there, and no others.

A file SHALL be saved once. Before a download its id SHALL be looked for in the `files` directory of every conversation of the team below `output_dir`, `no-conversation` included; a directory that is a link SHALL be passed over. A copy found there SHALL count as the file's copy and stay there. Otherwise the conversation SHALL be the first public channel by id, without one the first private channel, without one the first direct message, group ones included. What a conversation is SHALL be told as in the requirement "Direct messages in a file list", not by the field it stands in; an id for which Slack does not say SHALL come last. A file for which Slack names no conversation SHALL be saved under the conversation the call asked for, or without one under `no-conversation`.

While files of a conversation are saved, the call SHALL hold the lock of an archive of that conversation into that `output_dir`. When an archive or another `save_files` call holds it, the files of that conversation SHALL fail with a reason that says so; an archive started meanwhile fails as for another archive.

#### Scenario: The directory of a file

- **WHEN** a file is shared in several conversations or in none
- **THEN** it is saved once, in a directory that does not depend on the order Slack uses

##### Example: shared in several conversations or none

| `channels` | `groups` | `ims` | Directory |
| --- | --- | --- | --- |
| C05, C02 | G01 | D01 | `T01/C02/files` |
| | C09, a group direct message, and G01 | D01 | `T01/G01/files` |
| | C09 and C02, a public channel | | `T01/C02/files` |
| | G98, unknown, and G02, a group direct message | | `T01/G02/files` |
| | | D02, D01 | `T01/D01/files` |
| | | | `T01/no-conversation/files` |

#### Scenario: Links below output_dir

- **WHEN** something below `output_dir` that a file would be written through is a symbolic link
- **THEN** the files that would go there fail and the others are saved

##### Example: what is not written through

- **GIVEN** F1 in C01, F2 in C02, and a link at `T01/C01`, at `T01/C01/files` or at `T01/C01/files/a-F1.png`
- **WHEN** both files are saved
- **THEN** F1 is `failed`, F2 is `saved`, and nothing is written where the link leads

#### Scenario: A file saved elsewhere

- **WHEN** a file is wanted whose id is in the name of a file below another conversation of the team
- **THEN** that copy counts, and the file is not saved a second time

##### Example: the copy is found by its id

| Copy | Conversations now | Outcome |
| --- | --- | --- |
| `T01/no-conversation/files/a-F1.png` | C01 | `skipped` with that path |
| `T01/C05/files/a-F1.png` | C01 | `skipped` with that path |

### Requirement: Saving again

An uploaded file whose copy has the size Slack lists SHALL be skipped without a download; a copy of another size SHALL be replaced. A canvas SHALL be fetched again on every call, because Slack does not document a field that changes with it: the same contents leave the copy as it is and count as `skipped`, other contents replace it, and an empty answer SHALL NOT replace a copy that is not empty. An empty canvas without a copy SHALL be saved empty, and the result SHALL say so. Files without a copy SHALL come first, then uploaded files of another size, then canvases with a copy, the one compared longest ago first.

A call SHALL end between two files when it has made 1000 downloads and session checks, when 300 seconds have passed since the list was read, reading it not counted, or when the next file would take it past 1 GiB downloaded; it SHALL fetch at least one file. It SHALL also end when the client gives up on a rate limit. The result SHALL then not be an error, and SHALL have `stopped_reason`, the number of files not looked at in `left`, and a note that calling again goes on with what is not saved yet. When files failed too, the note SHALL say that they are tried again on every call and how to leave them out with `file_ids`. When canvases with a copy are among those left, the note SHALL give their number and say that `complete` stays false while there are more canvases than one call can fetch. A list of more than 100 pages SHALL be reported with `listing_complete` false.

#### Scenario: A second run

- **WHEN** `save_files` is called again
- **THEN** uploaded files already saved are not downloaded

##### Example: what is fetched again

| Copy | Listed size | Second run |
| --- | --- | --- |
| 3 bytes | 3 | `skipped`, no download |
| 2 bytes | 3 | downloaded and replaced |

#### Scenario: A canvas fetched again

- **WHEN** a canvas that was saved before is fetched again
- **THEN** the copy is replaced only by other contents that are not empty

##### Example: unchanged, changed and empty

| Copy | Slack sends | `status` | Copy after it |
| --- | --- | --- | --- |
| `one` | `one` | `skipped` | `one`, the same file |
| `one` | `two` | `saved` | `two` |
| `two` | nothing | `failed` | `two` |

#### Scenario: A call that stops

- **WHEN** a budget is used up before every file was looked at
- **THEN** the call ends with what it saved, and the next call goes on

##### Example: what ends it and what the next call does

- **GIVEN** five new files of 3 bytes, and a limit of 2 requests or of 7 bytes
- **WHEN** the tool is called three times
- **THEN** the first call saves two files and has `left` 3 and `stopped_reason` `request_budget` or `byte_budget`, and after the third all five are saved, each downloaded once

### Requirement: Downloads that are not the file

A download SHALL be written to a temporary file in the same directory and put in place in one step after every check has passed; after a failure or a cancellation neither the file nor the temporary one SHALL be left, and what a killed run left SHALL be removed by the next one. An answer SHALL NOT be saved, and the file SHALL be `failed` with the reason, when it is a web page for an uploaded file that is not one, when an uploaded file has another size than Slack lists, when it is for a canvas a page with a password field or with a form that posts to an address one part of which is a word such as `signin`, `login` or `sso`, when it is a redirect or has another status than 200, or when it has more bytes than `max_file_bytes` (1 to 1073741824, default 104857600). An uploaded file listed as larger SHALL NOT be asked for.

HTML is what a canvas is expected to be, and words in its text SHALL NOT count. A canvas with any other form or script SHALL be saved only when `auth.test` confirms the session; otherwise it SHALL be `failed`.

After an answer that a session no longer valid would explain, the tool SHALL ask `auth.test` once. When the session is not valid or the workspace is restricted, the call SHALL end with that error, as for every tool, saying how many files it had saved; these SHALL stay.

#### Scenario: An answer that is not the file

- **WHEN** Slack answers a download with something else than the file
- **THEN** nothing is saved for it, and the other files are

##### Example: what is not saved

| File | Answer | Reason names |
| --- | --- | --- |
| `a.png` | HTML with status 200 | a web page |
| `a.html` of 3 bytes | a longer page | the bytes |
| canvas | HTML with a form that posts to `/signin` | a sign-in page |
| `a.png` of 3 bytes | 2 bytes | 2 bytes |
| `a.png` | HTTP 302 | the redirect |
| `a.png` | HTTP 404 | HTTP 404 |

#### Scenario: A session that ended

- **WHEN** a download brings a sign-in page and `auth.test` answers `invalid_auth`
- **THEN** the call ends with the error for an invalid session

##### Example: during the downloads

- **GIVEN** three files, of which the first is saved and the second is answered with a sign-in page
- **WHEN** `auth.test` answers `invalid_auth`
- **THEN** the third is not asked for, the first stays, and the error says to import the workspace again and that 1 file was saved
