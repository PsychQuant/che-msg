## MODIFIED Requirements

### Requirement: File downloads

The client SHALL fetch the contents of a file with a GET that carries the token as `Authorization: Bearer <token>` and the cookie as `Cookie: d=<cookie value>`, and neither in the URL. It SHALL send this only to an address whose scheme is `https`, whose host is exactly `files.slack.com`, whose port is absent or 443, and which has no user information; for any other address it SHALL send nothing. A redirect SHALL NOT be followed and SHALL be an error that names its status.

The body SHALL be handed over piece by piece and SHALL NOT be held in memory as a whole. Only the body of an answer with the status 200 SHALL be handed over. A download SHALL fail when the body is longer than the limit the caller gives, or when its length differs from `Content-Length`. The request SHALL have `Accept-Encoding: identity`, and an answer with another `Content-Encoding` SHALL fail before any of its body is handed over, because unpacking a body is not bounded by the limit. Downloads SHALL follow the requirements "Request pacing", "Rate limit retry" and "Cancelled calls"; the place among the workspace's requests in flight SHALL be held until the body has ended. No error SHALL contain the address, the token or the cookie.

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
