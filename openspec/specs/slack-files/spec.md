# slack-files Specification

## Purpose

Lists the files of a Slack workspace or conversation, and saves uploaded files and canvases to a local directory beside the archive.

## Requirements

### Requirement: Listing files

`list_files` SHALL list the files of one workspace, or with `conversation_id` those of one conversation, without downloading anything. It SHALL read `files.list` as the `slack-web-client` capability defines, 100 files a page, from `page` (an integer from 1 to 100000, default 1) on, until it has 100 files, has read 10 pages or is at the end. The result SHALL have `has_more` true and `next_page`, the page to go on with, unless the end was reached.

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

Without `conversation_id` and without `include_direct_messages` true, files shared only in direct messages, group ones included, SHALL be left out and counted in `direct_message_files_left_out`. A file that is also in a channel SHALL count as a file of the channel. What a conversation is SHALL be decided by the user's own conversation list; an id it does not have SHALL count as a channel in the field `channels`, as a direct message in `ims`, and as unknown in `groups`. A file in no channel for which an id is unknown, or for which Slack names no conversation, SHALL stay in the list with `place_unknown` true. A conversation named by `conversation_id` SHALL be listed whatever it is.

#### Scenario: Files of direct messages

- **WHEN** a whole workspace is listed without `include_direct_messages`
- **THEN** files that are only in direct messages are counted and not listed

##### Example: which files the whole workspace has

- **GIVEN** C01 is a channel, G01 a private channel, G02 and C09 are group direct messages and D01 is a direct message, and the conversation list has no G99 and no C77

| `channels` | `groups` | `ims` | In the list |
| --- | --- | --- | --- |
| C01 | | | yes |
| | G01 | | yes |
| | | D01 | no |
| | G02 | | no |
| C09 | | | no |
| C01 | | D01 | yes |
| | G99 | | yes, `place_unknown` |
| | | | yes, `place_unknown` |
| C77 | | | yes |

---
### Requirement: Saving files

`save_files` SHALL save either the files named in `file_ids` (1 to 100 ids) or, with `all` true, those `list_files` lists with the same `conversation_id` and `include_direct_messages`; a call with both or neither, or with a filter and `file_ids`, SHALL be refused before the Keychain is read. Files of the kinds `uploaded` and `canvas` SHALL be saved. A file of the kind `external` SHALL only be listed, with its address as `list_files` gives it. A file of another kind SHALL be reported as `unavailable` with the reason.

The result SHALL name each file with its `status`, one of `saved`, `skipped`, `failed`, `link` and `unavailable`, with the `path` relative to `output_dir` or the `reason`, and SHALL have the number of files of each status. It SHALL name at most 300 files, the failed ones first and the skipped ones last, and say how many it does not name. A file that fails SHALL NOT keep the others from being saved.

#### Scenario: What is saved

- **WHEN** `save_files` is called with `all` true
- **THEN** uploaded files and canvases are written and the others are reported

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

A file SHALL be saved in `<output_dir>/<team_id>/<conversation_id>/files/`. For `output_dir` the rules of the `slack-chat-archive` capability SHALL hold: an absolute path, not inside a `.claude` directory, a warning inside a git work tree, directories with the permissions 0700 and files with 0600, and nothing written through a symbolic link below `output_dir`. A directory or a file that is a link SHALL fail the files that would go there, and no others.

A file SHALL be saved once. When a copy is already saved under one of its conversations or under `no-conversation`, it SHALL stay there. Otherwise the conversation SHALL be the first by id of `channels`, without one the first of `groups`, without one the first of `ims`. A file for which Slack names no conversation SHALL be saved under the conversation the call asked for, or without one under `no-conversation`.

While files of a conversation are saved, the call SHALL hold the lock of an archive of that conversation into that `output_dir`. When an archive or another `save_files` call holds it, the files of that conversation SHALL fail with a reason that says so; an archive started meanwhile fails as for another archive.

#### Scenario: The directory of a file

- **WHEN** a file is shared in several conversations or in none
- **THEN** it is saved once, in a directory that does not depend on the order Slack uses

##### Example: shared in several conversations or none

| `channels` | `groups` | `ims` | Directory |
| --- | --- | --- | --- |
| C09, C02 | G01 | D01 | `T01/C02/files` |
| | G07, G01 | D01 | `T01/G01/files` |
| | | D02, D01 | `T01/D01/files` |
| | | | `T01/no-conversation/files` |

#### Scenario: Links below output_dir

- **WHEN** something below `output_dir` that a file would be written through is a symbolic link
- **THEN** the files that would go there fail and the others are saved

##### Example: what is not written through

- **GIVEN** F1 in C01, F2 in C02, and a link at `T01/C01`, at `T01/C01/files` or at `T01/C01/files/a-F1.png`
- **WHEN** both files are saved
- **THEN** F1 is `failed`, F2 is `saved`, and nothing is written where the link leads

---
### Requirement: Names of saved files

A file SHALL be saved as `<name>-<file id>.<extension>`, always with the id, so that files of one name are all kept and a later run finds the file. The name SHALL be the file's name, for a canvas its title, in Unicode form NFC, with `/`, `\` and `:` replaced by `_` and without control, format, separator-line, private-use and unassigned characters, leading dots, and spaces or dots at its ends; when nothing is left it SHALL be `file`. The extension SHALL be what follows the last dot when that is 1 to 16 ASCII letters and digits with a letter among them; for a canvas it SHALL follow from the content type. The whole name SHALL have at most 200 bytes in UTF-8 and SHALL be cut between characters.

#### Scenario: A name from Slack

- **WHEN** a file with a name that a file system or a reader could trip over is saved
- **THEN** its name is made safe and ends in the id and the extension

##### Example: names given and names written

| Name in Slack | Id | Saved as |
| --- | --- | --- |
| `image.png` | F1 | `image-F1.png` |
| `../../etc/passwd` | F1 | `_.._etc_passwd-F1` |
| `.hidden` | F1 | `hidden-F1` |
| empty | F1 | `file-F1` |
| `evil`, U+202E, `gnp.exe` | F1 | `evilgnp-F1.exe` |
| `v1.2` | F1 | `v1.2-F1` |
| `報告.pdf` | F1 | `報告-F1.pdf` |

---
### Requirement: Saving again

An uploaded file whose copy has the size Slack lists SHALL be skipped without a download; a copy of another size SHALL be replaced. A canvas SHALL be fetched again on every call, because Slack does not document a field that changes with it: the same contents leave the copy as it is and count as `skipped`, other contents replace it, and an empty answer SHALL NOT replace a copy that is not empty. An empty canvas without a copy SHALL be saved empty, and the result SHALL say so. New files SHALL come before canvases saved before, and of those the one checked longest ago SHALL come first.

A call SHALL end between two files when it has made 1000 downloads and session checks, when 300 seconds have passed since the list was read, or when the next file would take it past 1 GiB downloaded; it SHALL fetch at least one file. It SHALL also end when the client gives up on a rate limit. The result SHALL then not be an error, and SHALL have `stopped_reason`, the number of files not looked at in `left`, and a note that calling again goes on. A list of more than 100 pages SHALL be reported with `listing_complete` false.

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

---
### Requirement: Downloads that are not the file

A download SHALL be written to a temporary file in the same directory and put in place in one step after every check has passed; after a failure or a cancellation neither the file nor the temporary one SHALL be left, and what a killed run left SHALL be removed by the next one. An answer SHALL NOT be saved, and the file SHALL be `failed` with the reason, when it is a web page for an uploaded file that is not one, when an uploaded file has another size than Slack lists, when it is for a canvas a page with a form or a script that speaks of signing in, when it is a redirect or has another status than 200, or when it has more bytes than `max_file_bytes` (1 to 1073741824, default 104857600). An uploaded file listed as larger SHALL NOT be asked for.

After an answer that a session no longer valid would explain, the tool SHALL ask `auth.test` once. When the session is not valid or the workspace is restricted, the call SHALL end with that error, as for every tool, saying how many files it had saved; these SHALL stay.

#### Scenario: An answer that is not the file

- **WHEN** Slack answers a download with something else than the file
- **THEN** nothing is saved for it, and the other files are

##### Example: what is not saved

| File | Answer | Reason names |
| --- | --- | --- |
| `a.png` | HTML with status 200 | a web page |
| `a.html` of 3 bytes | a longer page | the bytes |
| canvas | HTML with a sign-in form | a sign-in page |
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
