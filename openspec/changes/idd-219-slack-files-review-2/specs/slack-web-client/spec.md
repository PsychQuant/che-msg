## MODIFIED Requirements

### Requirement: File listing

The client SHALL read `files.list` one page at a time, for the whole workspace or for one conversation, and `files.info` for one file. It SHALL ask for the files hidden by the plan's limit with `show_files_hidden_by_limit`; without it Slack leaves them out. Only the file id SHALL be required; any other field that is missing or of another JSON type SHALL count as absent.

`paging.total` and `paging.pages` also count files the user cannot see. They SHALL NOT be used to say that a list is complete. The walk through the pages SHALL go on after a page that brought a file not seen before, and after a page that brought none, whether it is empty or repeats files, only while `paging.pages` names a later one. It SHALL also end when Slack answers another page than was asked for, whose files are not used. The caller SHALL bound the number of pages.

#### Scenario: The end of a file list

- **WHEN** a page of `files.list` has been read
- **THEN** what it brought decides whether another page is asked for

##### Example: pages and what is asked for next

| Asked for | Files | `paging.pages` | Asked for next |
| --- | --- | --- | --- |
| page 1 | 2 | 1 | page 2 |
| page 2 | none | 1 | nothing |
| page 2 | none | 3 | page 3 |
| page 4 | none | 3 | nothing |
| page 5 | none | absent | nothing |
| page 2 | only files of page 1 | 3 | page 3 |
| page 2 | only files of page 1 | absent | nothing |

### Requirement: Kinds of files

The client SHALL give every file one kind, the first that fits. These are the kinds, and only these: `deleted` for the mode `tombstone`; `hidden` for the mode `hidden_by_limit` or an `is_hidden_by_limit` that is not 0; `external` for the mode `external` or `is_external` true; `canvas` for the mode or file type `quip` or `canvas`, or the MIME type `application/vnd.slack-docs`; `uploaded` for the mode `hosted` or `snippet`; `other` for the rest.

#### Scenario: Kinds of files

- **WHEN** a file from Slack is read
- **THEN** it has the first kind that fits

##### Example: what makes a kind

| Mode | Other fields | Kind |
| --- | --- | --- |
| `hosted` | type `png` | `uploaded` |
| `snippet` | type `text` | `uploaded` |
| `quip` | type `quip` | `canvas` |
| `hosted` | type `quip` | `canvas` |
| `hosted` | MIME type `application/vnd.slack-docs` | `canvas` |
| `external` | `is_external` true | `external` |
| `tombstone` | none | `deleted` |
| `hidden_by_limit` | none | `hidden` |
| `hosted` | `is_hidden_by_limit` 1 | `hidden` |
| `hosted` | `is_hidden_by_limit` 0 | `uploaded` |
| `post` | none | `other` |
| absent | none | `other` |
