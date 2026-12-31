## MODIFIED Requirements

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
