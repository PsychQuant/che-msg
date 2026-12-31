# slack-files Specification

## Purpose

Lists the files of a Slack workspace or conversation, and saves uploaded files and canvases to a local directory beside the archive.

## Requirements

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

---
### Requirement: Direct messages in a file list

Without `conversation_id` and without `include_direct_messages` true, `list_files`, and `save_files` with `all`, SHALL use a file only when one of its conversations is known to be a channel, public or private. Such a file SHALL count as a file of the channel wherever else it is shared. A file whose conversations are all direct messages, group ones included, SHALL be left out and counted in `direct_message_files_left_out`.

An id SHALL count as a channel only when Slack answered for that id with both `is_im` and `is_mpim` false, and as a direct message when one of them is true. The field of the file in which an id stands SHALL NOT make it a channel; an id only in `ims` that the list does not name a channel SHALL count as a direct message. The answers are the user's own conversation list, read once in a call, and `conversations.info` for an id in `channels` or `groups` that the list does not have or does not give both flags for. A call SHALL ask `conversations.info` only for files without a known channel, once for each id, for at most 100 ids, and under the requirement "Request pacing" of the `slack-web-client` capability.

A file with no known channel for which an id stays unknown, or for which Slack names no conversation, SHALL be left out too. This is so when `conversations.info` answers with an error or without the two flags or for another id, and when the 100 ids are used up. These files SHALL be counted in `undetermined_files_left_out`, apart from those of direct messages, and `undetermined_file_ids` SHALL have their ids, at most 1000, without names or titles; `note` SHALL say to ask for them with `include_direct_messages` or by `file_ids`, and `complete` of `save_files` SHALL be false. A file of the kind `deleted` or `hidden` SHALL be listed whatever its place, because nothing of it can be saved and Slack often sends it without its conversations. It SHALL NOT count as undetermined or as a file of direct messages. Unless its conversation was asked for, `include_direct_messages` is true, or one of its conversations is in the conversation list as a channel, the result SHALL have only its `id`, `kind` and `mode`, with `conversation_ids` empty; `conversations.info` SHALL NOT be asked for it.

When the conversation list cannot be read, and on an invalid session, a rate limit or a network error, the call SHALL fail.

A conversation named by `conversation_id` SHALL be used whatever it is. Of the files Slack returns for it, one whose conversations do not include it, because Slack names none or only others, SHALL be left out and reported as undetermined, by its id only and with a `note` to ask for it by `file_ids`. With `include_direct_messages` and without `conversation_id` nothing SHALL be left out, and files named by `file_ids` SHALL be saved wherever they are shared.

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

#### Scenario: A conversation asked for

- **WHEN** Slack returns for a `conversation_id` files it does not say are there
- **THEN** they are neither listed nor saved

##### Example: files Slack returns for it

- **GIVEN** `conversation_id` C01, for which Slack returns F1 in D01, F2 in no conversation and F3 in C01
- **WHEN** the files are listed or saved
- **THEN** only F3 is, and `undetermined_file_ids` is F1 and F2

#### Scenario: Files that are gone

- **WHEN** Slack lists files that were deleted or are hidden by the plan's limit
- **THEN** each is listed and counts in `cannot_be_saved` of `save_files`, whose `complete` stays true

##### Example: what is said of them

| File | Conversations | Listed with |
| --- | --- | --- |
| deleted | C01, a channel | all its facts |
| deleted | D01 | id, kind and mode |
| hidden | G99, unknown | id, kind and mode |
| hidden | none | id, kind and mode |

---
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

---
### Requirement: Where files are saved

A file SHALL be saved in `<output_dir>/<team_id>/<conversation_id>/files/`. For `output_dir` the rules of the `slack-chat-archive` capability SHALL hold: an absolute path, not inside a `.claude` directory, a warning inside a git work tree, directories with the permissions 0700 and files with 0600, and nothing written through a symbolic link below `output_dir`. A directory or a file that is a link SHALL fail the files that would go there, and no others. This SHALL be checked before each file is begun and again before it is put in place; an exchange of a directory in the instant between a check and the step after it is not noticed.

Team, conversation and file ids SHALL be used only when they are 1 to 64 ASCII capital letters and digits, because ids that differ only in letter case would share a name on a file system that ignores case.

A file SHALL be saved once. Before a download its id SHALL be looked for in the `files` directory of every conversation of the team below `output_dir`, `no-conversation` included; a directory that is a link SHALL be passed over. A copy found there SHALL count as the file's copy and stay there. Otherwise the conversation SHALL be the first public channel by id, without one the first private channel, without one the first direct message, group ones included. What a conversation is SHALL be told as in the requirement "Direct messages in a file list", not by the field it stands in; an id for which Slack does not say SHALL come last. A file for which Slack names no conversation SHALL be saved under `no-conversation`.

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

---
### Requirement: Names of saved files

A file SHALL be saved as `<name>-<file id>.<extension>`, always with the id, so that files of one name are all kept and a later run finds the file. The name SHALL be the file's name, for a canvas its title, in Unicode form NFC, with `/`, `\` and `:` replaced by `_` and without control, format, separator-line, private-use and unassigned characters, leading dots and combining marks, and spaces or dots at its ends, and with a leading `-` replaced by `_`; when nothing is left it SHALL be `file`. The extension SHALL be what follows the last dot when that is 1 to 16 ASCII letters and digits with a letter among them; for a canvas it SHALL be `html` or `txt`, after the content type. The whole name SHALL have at most 200 bytes in UTF-8 and SHALL be cut between characters.

#### Scenario: A name from Slack

- **WHEN** a file with a name that a file system or a reader could trip over is saved
- **THEN** its name is made safe and ends in the id and the extension

##### Example: names given and names written

| Name in Slack | Id | Saved as |
| --- | --- | --- |
| `image.png` | F1 | `image-F1.png` |
| `../../etc/passwd` | F1 | `_.._etc_passwd-F1` |
| `.hidden` | F1 | `hidden-F1` |
| `.`, U+0308, `zshrc` | F1 | `zshrc-F1` |
| `-rf` | F1 | `_rf-F1` |
| empty | F1 | `file-F1` |
| `evil`, U+202E, `gnp.exe` | F1 | `evilgnp-F1.exe` |
| `v1.2` | F1 | `v1.2-F1` |
| `報告.pdf` | F1 | `報告-F1.pdf` |

---
### Requirement: Saving again

An uploaded file whose copy has the size Slack lists SHALL be skipped without a download; a copy of another size SHALL be replaced. A canvas SHALL be fetched again on every call, because Slack does not document a field that changes with it: the same contents leave the copy as it is and count as `skipped`, other contents replace it unless the requirement "Downloads that are not the file" refuses them, and an empty answer SHALL NOT replace a copy that is not empty. An empty copy SHALL be replaced by any answer that would be saved without a copy, and get the extension of its type. An empty canvas without a copy SHALL be saved empty, and the result SHALL say so. Files without a copy SHALL come first, then uploaded files of another size, then canvases with a copy, the one compared longest ago first.

A call SHALL end between two files when it has made 1000 downloads and session checks, when 300 seconds have passed since the list was read, reading it not counted, or when the next file would take it past 1 GiB downloaded; it SHALL begin at least one file. A download still running when the 300 seconds have passed SHALL be ended, waiting for a turn or after a rate limit included; nothing of it SHALL be kept, its file SHALL count in `left` and not as `failed`, and the note SHALL name it and say how to leave it out. It SHALL also end when the client gives up on a rate limit. The result SHALL then not be an error, and SHALL have `stopped_reason`, the number of files not looked at in `left`, and a note that calling again goes on with what is not saved yet. When files failed too, the note SHALL say that they are tried again on every call and how to leave them out with `file_ids`. When canvases with a copy are among those left, the note SHALL give their number and say that `complete` stays false while there are more canvases than one call can fetch. A list of more than 100 pages SHALL be reported with `listing_complete` false.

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
| empty, as text | a page | `saved` | the page, now `.html` |

#### Scenario: A call that stops

- **WHEN** a budget is used up before every file was looked at
- **THEN** the call ends with what it saved, and the next call goes on

##### Example: what ends it and what the next call does

- **GIVEN** five new files of 3 bytes, and a limit of 2 requests or of 7 bytes
- **WHEN** the tool is called three times
- **THEN** the first call saves two files and has `left` 3 and `stopped_reason` `request_budget` or `byte_budget`, and after the third all five are saved, each downloaded once

#### Scenario: A slow download

- **WHEN** the time of a call is over while a file is downloaded
- **THEN** the download ends and the lock is released

##### Example: the time of a call ends during it

- **GIVEN** two new files, F1 and F2, and a server that stops sending F1 half way
- **WHEN** the time is over
- **THEN** `stopped_reason` is `time_budget`, `left` is 2, no file is `failed`, nothing is on disk, and the note names F1

---
### Requirement: Downloads that are not the file

A download SHALL be written to a temporary file in the same directory and put in place in one step after every check has passed; after a failure or a cancellation neither the file nor the temporary one SHALL be left, and what a killed run left SHALL be removed by the next one. An answer SHALL NOT be saved, and the file SHALL be `failed` with the reason, when its content type cannot be the file's own, when an uploaded file has another size than Slack lists, when it is for a canvas a page with a password field or with a form that posts to an address one part of which is a word such as `signin`, `login` or `sso`, when it is a redirect or has another status than 200, or when it has more bytes than `max_file_bytes` (1 to 1073741824, default 104857600). An uploaded file listed as larger SHALL NOT be asked for.

The content type SHALL be judged so, a page being `text/html` or `application/xhtml+xml`, and JSON `application/json` or a type that ends in `+json`:

- A canvas may be a page or `text/plain`, and nothing else.
- An uploaded file may be a page or JSON only when Slack lists it as one, by its type or its name, and with a size.
- An uploaded file without a listed size may otherwise only have the type Slack lists for it, or `application/octet-stream`.

The first 256 KiB of a canvas SHALL be looked at for these signs, in a time proportional to their length whatever they hold. Words in its text SHALL NOT count. A canvas with any other form or script SHALL be saved only when `auth.test` confirms the session. A copy of a canvas saved before that is not empty SHALL stay, and the file SHALL be `failed`, when the answer is refused, when it is text and the copy a page or the other way round, when it has a form or a script and the copy has none, and when the copy cannot be read. Whether a copy is empty SHALL be told from its size, and types SHALL be compared by the extension without regard to letter case; a copy keeps its own name when the type is the same.

What cannot be told apart: a page without a form, a script or a password field in its first 256 KiB that Slack sends with status 200 instead of a canvas, such as an unknown error page, is saved as the canvas and replaces the copy of one. An uploaded file with the listed size is not looked into further.

After an answer that a session no longer valid would explain, the tool SHALL ask `auth.test` once. When the session is not valid or the workspace is restricted, the call SHALL end with that error, as for every tool, saying how many files it had saved; these SHALL stay.

#### Scenario: An answer that is not the file

- **WHEN** Slack answers a download with something else than the file
- **THEN** nothing is saved for it, and the other files are

##### Example: what is not saved

| File | Answer | Reason names |
| --- | --- | --- |
| `a.png` | HTML with status 200 | a web page |
| `a.png` | JSON with status 200 | JSON |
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

#### Scenario: The content type of an answer

- **WHEN** Slack answers a download with status 200
- **THEN** the content type decides whether it can be the file

##### Example: what each file may be

| File | Content type | Outcome |
| --- | --- | --- |
| canvas | `text/html`, `application/xhtml+xml` or `text/plain` | `saved` |
| canvas | `application/json` or `image/png` | `failed` |
| `a.png` of 3 bytes | `application/octet-stream`, 3 bytes | `saved` |
| `a.png` of 3 bytes | `application/json`, 3 bytes | `failed` |
| `a.json` of 3 bytes | `application/json`, 3 bytes | `saved` |
| `a.png`, no size, listed as `image/png` | `image/png` | `saved` |
| `a.png`, no size, listed as `image/png` | `text/plain` | `failed` |
| `a.png`, no size and no type listed | `image/png` | `failed` |
| `a.html`, no size, listed as `text/html` | `text/html` | `failed` |

#### Scenario: A copy that is kept

- **WHEN** the answer for a canvas saved before is suspicious
- **THEN** the canvas is `failed` and the copy stays

##### Example: answers that do not replace a canvas

| Copy | Answer |
| --- | --- |
| a page | `{"ok":false}` as JSON |
| a page | `application/xhtml+xml` with a sign-in form |
| a page | `error` as `text/plain` |
| a page without a script | a page with a script |
| a page that cannot be read | another page |

#### Scenario: A page of tags that never end

- **WHEN** a canvas repeats the beginning of a tag without its end
- **THEN** the check ends in time

##### Example: 256 KiB of one beginning

- **GIVEN** a canvas of 256 KiB that repeats `<form `, or `<form action` followed by spaces only
- **WHEN** it is looked at for the signs of a sign-in page
- **THEN** there are none, and each byte was read a bounded number of times

---
### Requirement: Quarantine of saved files

Every uploaded file and canvas SHALL get the macOS attribute `com.apple.quarantine`, of the type for an attachment received in a message, before it is put in place. A file that cannot be marked SHALL NOT be saved: it SHALL be `failed` with a reason that names the attribute, a copy saved before SHALL stay, and the other files SHALL be saved.

#### Scenario: A saved file is quarantined

- **WHEN** `save_files` has saved a file
- **THEN** the file has the `com.apple.quarantine` attribute

##### Example: uploaded file and canvas

- **GIVEN** an uploaded file F1 and a canvas F2 in C01
- **WHEN** `save_files` is called with `all` true, and again after the canvas changed
- **THEN** `T01/C01/files/a-F1.png` and `T01/C01/files/Plan-F2.html` have the attribute with the type `LSQuarantineTypeInstantMessageAttachment` after each call
