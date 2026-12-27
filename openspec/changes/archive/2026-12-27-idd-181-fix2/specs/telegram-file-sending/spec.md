## MODIFIED Requirements

### Requirement: A file held back by the rate limit is sent again

When a file of `send_document` or `send_photo` fails and TDLib's failed state says that the message can be sent again after a wait (`can_retry` true and `retry_after` greater than 0), the tool SHALL wait until that time has passed, counted from when the failure was recorded, and then ask TDLib to send the message again with `resendMessages`, which replaces the failed message, provided that the wait ends before `timeout_seconds` passes. `timeout_seconds` SHALL cover the waits: it starts once, when the sends of the call have been issued. The results of the other files SHALL be taken while a file waits. The waiting files of one group SHALL be sent again in one request, once the longest of their waits has ended, so that an album stays an album. While a file of an album has no result yet, no file of that album SHALL be sent again, because TDLib can still fail that file for good. While several groups wait, a group SHALL NOT be sent again before an earlier group of the call that waits, also when the earlier one has just been sent again and has to wait once more. A file SHALL be sent again at most 5 times in one call.

The file SHALL be reported `failed` with the code and message of its last failure, without a further request, in exactly these cases: (1) TDLib gives no wait or says the message cannot be sent again; (2) the wait does not end before `timeout_seconds` passes; (3) the file has been sent again 5 times; (4) TDLib refuses the request to send it again, or answers `null` for the message; (5) another file of its group failed and is not sent again, for example because TDLib failed the rest of the album with code 400 "Group send failed" when the upload of one file was limited, or the result of another file of its group cannot be known (see below). In case (5) no file of the group is sent again from then on. When TDLib accepted the request but its answer for the message cannot be read, the file SHALL be `unconfirmed`. Once `timeout_seconds` has passed, the tool SHALL NOT ask TDLib to send any file again, because the caller may send the files reported `failed` a second time. It SHALL NOT ask after the call was cancelled either; the files that are being sent are still waited for, and a cancelled call that only waits to send again SHALL end at once. A result recorded before `timeout_seconds` passed SHALL be reported, also when a request to send again was under way at that moment; a result recorded later SHALL change nothing. The state in TDLib's own answer to a request to send again counts whenever that answer comes.

The entry of a file that was sent again SHALL carry `waited_seconds`: the seconds between each failure and the request that followed it, added up and rounded to a whole number, at least 1. The entry of any other file SHALL NOT carry it. `send_message` and `forward_messages` do not send again.

#### Scenario: A rate-limited album is sent again after the wait

- **WHEN** Telegram limits the sending rate while an album is sent, and the wait TDLib gives ends before the timeout
- **THEN** the files are sent again in one request after the wait and are reported with the result of that request

##### Example: two of three files wait 32 seconds

- **GIVEN** an album `a`, `b`, `c` with temporary ids 201, 202, 203 and a timeout of 300 seconds; `a` succeeds as 5001; `b` and `c` fail with code 429 "Too Many Requests: retry after 32", `can_retry` true and `retry_after` 32, as the failed messages 302 and 303
- **WHEN** 32 seconds have passed and TDLib answers the request for `[302, 303]` with the pending messages 401 and 402, which succeed as 5002 and 5003
- **THEN** exactly one request to send again is made, for 302 and 303 in that order and not before the 32 seconds have passed, and the report is `a` sent 5001 without `waited_seconds`, `b` sent 5002 and `c` sent 5003, each with `waited_seconds` 33

#### Scenario: A file that is not sent again stays failed

- **WHEN** a file fails and one of the five cases applies
- **THEN** it is reported `failed` with TDLib's error

##### Example: what happens after a failure

One file, timeout 300 seconds, failure 429 "Too Many Requests: retry after N" with `retry_after` N unless the row says otherwise.

| Failure and what follows | Requests to send again | Report |
| ------------------------ | ---------------------- | ------ |
| code 400 "PEER_ID_INVALID", `retry_after` 0 | 0 | `failed` 400 |
| `retry_after` 32 with `can_retry` false | 0 | `failed` 429 |
| `retry_after` 400 | 0 | `failed` 429, at once |
| `retry_after` 32; TDLib refuses the request | 1 | `failed` 429, `waited_seconds` 33 |
| `retry_after` 32; TDLib answers `null` | 1 | `failed` 429, `waited_seconds` 33 |
| `retry_after` 32; TDLib's answer has no list | 1 | `unconfirmed`, `waited_seconds` 33 |
| `retry_after` 32; then `retry_after` 290 | 1 | `failed` 429 "Too Many Requests: retry after 290", `waited_seconds` 33 |
| `retry_after` 9 each time | 5 | `failed` 429, `waited_seconds` 50 |
| `retry_after` 32 as the message TDLib returned at once, then sent | 1 | `sent`, `waited_seconds` 33 |

#### Scenario: An album is sent again whole or not at all

- **WHEN** a file of an album is held back by the rate limit and another file of the album failed and cannot be sent again
- **THEN** no file of the album is sent again, and each is reported `failed` with its own error, at once

##### Example: one file of the album cannot be sent again

- **GIVEN** an album `a`, `b` with a timeout of 300 seconds, in which `b` fails with 429 "Too Many Requests: retry after 32" and can be sent again
- **WHEN** `a` fails with 400 "Group send failed", or with 429 "Too Many Requests: retry after 400"
- **THEN** no request to send again is made, `a` is reported `failed` with that error and `b` is reported `failed` 429, whichever of the two results came first

##### Example: the other file has no result yet

- **GIVEN** an album `a`, `b` and a later group `c`, with a timeout of 60 seconds; `b` and `c` fail with 429 and wait 10 seconds each, and `a` never gets a result
- **WHEN** the timeout passes
- **THEN** no request to send again was made, `a` is `unconfirmed`, and `b` and `c` are `failed` 429

##### Example: the answer for one file cannot be read

- **GIVEN** an album `a`, `b` in which both files wait 32 seconds and are sent again in one request
- **WHEN** TDLib's answer for `a` cannot be read, and `b` fails again with a wait of 20 seconds
- **THEN** no second request to send again is made, `a` is `unconfirmed` and `b` is `failed` 429 "Too Many Requests: retry after 20"

#### Scenario: The wait counts from the failure

- **WHEN** a file fails while the other groups of the call are still being created, and its wait is over by the time the results are read
- **THEN** it is sent again at once

##### Example: the wait is over before the results are read

- **GIVEN** a file that failed with `retry_after` 32, and 40 seconds later the start of a timeout of 10 seconds
- **WHEN** the results are read
- **THEN** the file is sent again at once and reported `sent` with `waited_seconds` 40

#### Scenario: Waiting groups keep their order

- **WHEN** two groups of a call wait and the wait of the later one ends first
- **THEN** the later group is sent again after the earlier one

##### Example: the second group's wait ends first

- **GIVEN** two groups of one file each: the first waits 32 seconds as the failed message 301, the second 20 seconds as 302
- **WHEN** both waits have ended
- **THEN** the requests to send again are for 301 and then for 302, both not before the 32 seconds have passed, and the second file has `waited_seconds` 33

##### Example: the first group has to wait again

- **GIVEN** two groups of one file each that both wait 32 seconds, as the failed messages 301 and 302
- **WHEN** the first is sent again and fails at once with a wait of 20 seconds, as 303
- **THEN** the requests to send again are for 301, then for 303 after its wait, and then for 302

#### Scenario: A result that came in time is reported

- **WHEN** a file succeeds before the timeout while a request to send another file again is under way, and TDLib answers that request after the timeout
- **THEN** the file is reported `sent`

##### Example: a request crosses the timeout

- **GIVEN** two groups of one file each with a timeout of 60 seconds: the first is still being uploaded, the second waits 58 seconds
- **WHEN** both succeed, as 5001 and 5002, during the request to send the second again, which TDLib answers after 61 seconds
- **THEN** the first is `sent` 5001 and the second is `sent` 5002

##### Example: one result comes after the timeout

- **GIVEN** the same two groups and the same request
- **WHEN** the second succeeds during the request and the success of the first is recorded after 61 seconds
- **THEN** the first is `unconfirmed` and the second is `sent` 5002

#### Scenario: Nothing is sent again after the timeout

- **WHEN** the timeout passes while a file waits, for example because the computer slept
- **THEN** the file is reported `failed`, and no request to send it again is made

##### Example: the wait takes longer than planned

- **GIVEN** a file that waits 32 seconds with a timeout of 60 seconds
- **WHEN** the wait returns only after 100 seconds
- **THEN** no request to send again is made and the file is reported `failed` 429 without `waited_seconds`

#### Scenario: Other files are not held up

- **WHEN** one group waits and another group's file has no result
- **THEN** the waiting group is sent again when its wait ends, and the other file is `unconfirmed` at the timeout

##### Example: a slow upload beside a rate-limited file

- **GIVEN** two groups of one file each with a timeout of 60 seconds: the first never gets a result, the second waits 10 seconds and is then sent as 5002
- **WHEN** the call ends
- **THEN** the first file is `unconfirmed`, and the second is `sent` 5002 with `waited_seconds` 11
