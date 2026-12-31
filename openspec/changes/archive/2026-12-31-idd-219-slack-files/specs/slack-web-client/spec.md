## ADDED Requirements

### Requirement: File listing

The client SHALL read `files.list` one page at a time, for the whole workspace or for one conversation, and `files.info` for one file. Only the file id SHALL be required; any other field that is missing or of another JSON type SHALL count as absent.

`paging.total` and `paging.pages` also count files the user cannot see. They SHALL NOT be used to say that a list is complete. The walk through the pages SHALL go on after a page that brought a file not seen before, and after an empty page only while `paging.pages` names a later one. It SHALL end after any other empty page, after a page with only files seen before, and when Slack answers another page than was asked for, whose files are not used. The caller SHALL bound the number of pages.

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

### Requirement: Kinds of files

The client SHALL give every file one kind, the first that fits. These are the kinds, and only these: `deleted` for the mode `tombstone`; `hidden` for the mode `hidden_by_limit`; `external` for the mode `external` or `is_external` true; `canvas` for the mode or file type `quip` or `canvas`, or the MIME type `application/vnd.slack-docs`; `uploaded` for the mode `hosted` or `snippet`; `other` for the rest.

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
| `post` | none | `other` |
| absent | none | `other` |

### Requirement: File downloads

The client SHALL fetch the contents of a file with a GET that carries the token as `Authorization: Bearer <token>` and the cookie as `Cookie: d=<cookie value>`, and neither in the URL. It SHALL send this only to an address whose scheme is `https`, whose host is exactly `files.slack.com`, whose port is absent or 443, and which has no user information; for any other address it SHALL send nothing. A redirect SHALL NOT be followed and SHALL be an error that names its status.

The body SHALL be handed over piece by piece and SHALL NOT be held in memory as a whole. Only the body of an answer with the status 200 SHALL be handed over. A download SHALL fail when the body is longer than the limit the caller gives, or when its length differs from `Content-Length` and the body was not compressed on the way. Downloads SHALL follow the requirements "Request pacing", "Rate limit retry" and "Cancelled calls"; the place among the workspace's requests in flight SHALL be held until the body has ended. No error SHALL contain the address, the token or the cookie.

#### Scenario: Address of a download

- **WHEN** a download is asked for
- **THEN** the credential is sent only when the address passes every check

##### Example: which addresses get the credential

| Address | Request |
| --- | --- |
| `https://files.slack.com/files-pri/T01-F1/a.png` | sent |
| `https://FILES.slack.com:443/files-pri/T01-F1/a.png` | sent |
| `http://files.slack.com/files-pri/T01-F1/a.png` | none |
| `https://files.slack.com:8443/a.png` | none |
| `https://user@files.slack.com/a.png` | none |
| `https://files.slack.com.example.com/a.png` | none |
| `https://files.slack.com./a.png` | none |
| `https://slack.com/a.png` | none |
| `https://files.slack.com@example.com/a.png` | none |

#### Scenario: A redirect of a download

- **WHEN** `files.slack.com` answers a download with HTTP 302 to another host
- **THEN** the download fails with the status

##### Example: nothing is sent to the other address

- **GIVEN** a server that answers `https://files.slack.com/moved` with 302 to `https://example.invalid/steal`
- **WHEN** the file is downloaded
- **THEN** the only address asked for is `https://files.slack.com/moved`, and the error names 302
