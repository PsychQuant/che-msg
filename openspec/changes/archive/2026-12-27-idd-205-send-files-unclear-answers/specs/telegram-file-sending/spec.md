## MODIFIED Requirements

### Requirement: send_photo accepts only images

`send_photo` SHALL treat an entry as an image only when ImageIO identifies its type as conforming to `public.image` (so a PDF, which ImageIO can also render, is not an image), reads at least one image from it, reports a pixel width and height above zero, and decodes at least a part of the first image. The first image SHALL be read before any file of the call is sent, from the picture itself and not from a thumbnail stored in the file. A picture that is wholly transparent or black is an image. A file of which a part of the picture can be decoded, such as a JPEG file cut off in the middle, is not refused: the check does not promise that the picture is complete. When any entry is not an image, the call SHALL fail naming that entry with reason `not an image`, and no file of the call SHALL be sent.

#### Scenario: A PDF given to send_photo refuses the call

- **WHEN** `send_photo` is called with a PNG file and a PDF file
- **THEN** the call SHALL fail naming the PDF with reason `not an image`, and the PNG SHALL NOT be sent

##### Example: Non-image entry stops send_photo

- **GIVEN** `a.png` (a 4×3 PNG) and `b.pdf`
- **WHEN** the send plan for `send_photo` is built from `[a.png, b.pdf]`
- **THEN** building fails for `b.pdf` with reason `not an image`

#### Scenario: A damaged image refuses the call

- **WHEN** `send_photo` is called with an image and a file that was cut off after its header, so that its size can be read but nothing of its picture
- **THEN** the call SHALL fail naming the damaged file with reason `not an image`, and no file SHALL be sent

##### Example: images cut off and images without a visible pixel

Each file follows a good PNG in the same call; the result is the same with `compress` true and false.

| File | Plan for `send_photo` |
| ---- | --------------------- |
| a 400×300 PNG, cut off after 430 bytes | fails with `not an image` |
| a 400×300 JPEG, cut off after 700 bytes | fails with `not an image` |
| a 400×300 HEIC, cut off after 700 bytes | fails with `not an image` |
| the whole JPEG, the whole HEIC | built |
| a wholly transparent PNG | built |
| a wholly black grayscale PNG | built |
| a 9000×6000 PNG | built |

### Requirement: Results are reported per file

A call that passed the checks SHALL return a JSON object with `chat_id` and `files`, one entry per input path in input order, each with `path`, `status` (`sent`, `failed`, `deleted` or `unconfirmed`), `sent_as` (`photo` or `document`), and, when present, `message_id`, `fallback_reason`, `waited_seconds` (how long the file waited for the rate limit before it was sent again), `error` (`code`, `message`) and `note`. The result SHALL NOT be an MCP error when the sends were issued, also when some files failed; the object SHALL include `summary` with the count of each status. When TDLib refuses to create a group and the request is not made again ("A request the rate limit refused is made again"), every file of that group SHALL be reported `failed` with TDLib's error, the files of the groups after it as "A file is failed only when it was not sent" says, and the files already sent SHALL keep their results.

#### Scenario: One failure in a group of three

- **WHEN** a group of three documents is sent and the second reports `updateMessageSendFailed`
- **THEN** `files` SHALL list the three in order as `sent`, `failed`, `sent`, and `summary` SHALL count 2 `sent` and 1 `failed`

##### Example: Mixed outcome report keeps input order

- **GIVEN** results `sent(5001)`, `failed(400, "FILE_PARTS_INVALID")`, `sent(5003)` for `a.txt`, `b.txt`, `c.txt`
- **WHEN** the report is built
- **THEN** `files` lists `a.txt sent 5001`, `b.txt failed 400`, `c.txt sent 5003`, and `summary` is `{"sent": 2, "failed": 1, "deleted": 0, "unconfirmed": 0}`

### Requirement: A file held back by the rate limit is sent again

When a file of `send_document` or `send_photo` fails and TDLib's failed state says that the message can be sent again after a wait (`can_retry` true and `retry_after` greater than 0), the tool SHALL wait until that time has passed, counted from when the failure was recorded, and then ask TDLib to send the message again with `resendMessages`, which replaces the failed message, provided that the wait ends before `timeout_seconds` passes. `timeout_seconds` SHALL cover the waits: it starts once, with the first request of the call. The results of the other files SHALL be taken while a file waits. The waiting files of one group SHALL be sent again in one request, once the longest of their waits has ended, so that an album stays an album. While a file of an album has no result yet, no file of that album SHALL be sent again, because TDLib can still fail that file for good. While several groups wait, a group SHALL NOT be sent again before an earlier group of the call that waits, also when the earlier one has just been sent again and has to wait once more. A file SHALL be sent again at most 5 times in one call, the repeated requests of "A request the rate limit refused is made again" included.

The file SHALL be reported `failed` with the code and message of its last failure, without a further request, in exactly these cases: (1) TDLib gives no wait or says the message cannot be sent again; (2) the wait does not end before `timeout_seconds` passes; (3) the file has been sent again 5 times; (4) TDLib refuses the request to send it again, other than for a rate limit with a wait ("A request the rate limit refused is made again"), or answers `null` for the message; (5) another file of its group failed and is not sent again, for example because TDLib failed the rest of the album with code 400 "Group send failed" when the upload of one file was limited, or the result of another file of its group cannot be known (see below). In case (5) no file of the group is sent again from then on. When the request to send again does not end with TDLib's refusal and its answer for the message cannot be read, the file SHALL be `unconfirmed`. Once `timeout_seconds` has passed, the tool SHALL NOT ask TDLib to send any file again, because the caller may send the files reported `failed` a second time. It SHALL NOT ask after the call was cancelled either; the files that are being sent are still waited for, and a cancelled call that only waits to send again SHALL end at once. A result recorded before `timeout_seconds` passed SHALL be reported, also when a request to send again was under way at that moment; a result recorded later SHALL change nothing. The state in TDLib's own answer to a request to send again counts whenever that answer comes.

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

- **GIVEN** a file that failed with `retry_after` 32, and results that are first read 40 seconds later, with 10 seconds of the timeout left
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

## ADDED Requirements

### Requirement: A file is failed only when it was not sent

A file of `send_document` or `send_photo` SHALL be reported `failed` only when it was not sent, in exactly these cases: TDLib refused the request or reported the message failed, TDLib answered `null` to a request to send it again, the request was not made because TDLib has closed the session, or the group of the file was not sent. When a request ends in any other way, for example with an answer that cannot be read, the files it was for SHALL be `unconfirmed`, and a file for which TDLib's answer to an accepted request has no message SHALL be `unconfirmed` too, because it may have been sent. The same SHALL hold for a request to send files again.

When the request for a group is refused and not made again, or its outcome is not known, the groups after it SHALL NOT be sent, and each of their files SHALL be `failed` with code 0 and the message "Not sent: sending stopped at an earlier file of this call.", not with the error of the group before it. A message missing from an accepted answer does not stop the groups after it.

Once a call has been cancelled, no further group SHALL be sent: the files of the next group SHALL be `failed` with code 0 and the message "Not sent: the call was cancelled.", and those of the groups after it with the message above. The files already sent are still waited for. A group whose request was refused and that waits when the call is cancelled SHALL keep TDLib's error.

#### Scenario: A request with an unclear answer

- **WHEN** a request that sends files, or sends them again, ends without TDLib's refusal and without a readable answer for a file
- **THEN** the file SHALL be reported `unconfirmed`, with the note to check the chat before sending again

##### Example: what becomes of an album and the file after it

An album `a`, `b` and then a single file `c`; `a` and `c` succeed as 5001 and 5003 when they are sent.

| How the first request ends | `a` | `b` | `c` | Requests |
| -------------------------- | --- | --- | --- | -------- |
| TDLib's error 400 "MEDIA_EMPTY" | `failed` 400 | `failed` 400 | `failed` 0 "Not sent: sending stopped …" | 1 |
| the session is closed and no request was made | `failed` 0 with that reason | `failed` 0 with that reason | `failed` 0 "Not sent: sending stopped …" | 1 |
| an answer that cannot be read | `unconfirmed` | `unconfirmed` | `failed` 0 "Not sent: sending stopped …" | 1 |
| a message for `a` only | `sent` 5001 | `unconfirmed` | `sent` 5003 | 2 |
| no message | `unconfirmed` | `unconfirmed` | `sent` 5003 | 2 |

##### Example: the request to send again has an unclear answer

- **GIVEN** a file that failed with 429 "Too Many Requests: retry after 32" and is sent again after the wait
- **WHEN** the request ends with an error that is not TDLib's, and, in a second run, is not made because the session is closed
- **THEN** the first run reports `unconfirmed` and the second `failed` 429, both with `waited_seconds` 33 and after one request

#### Scenario: A cancelled call sends no further group

- **WHEN** a call is cancelled while one of its groups is being accepted
- **THEN** that group keeps its result, and the groups after it are not sent and are reported as not sent

##### Example: cancelled at three moments

Three single files `a`, `b`, `c`; `a` succeeds as 5001 when it is sent.

| Cancelled | `a` | `b` | `c` | Requests |
| --------- | --- | --- | --- | -------- |
| before the first request | `failed` 0 "Not sent: the call was cancelled." | `failed` 0 "Not sent: sending stopped …" | the same as `b` | 0 |
| while `a` is accepted | `sent` 5001 | `failed` 0 "Not sent: the call was cancelled." | `failed` 0 "Not sent: sending stopped …" | 1 |
| while `a` is refused with "Too Many Requests: retry after 32" | `failed` 429 | `failed` 0 "Not sent: sending stopped …" | the same as `b` | 1 |

---
### Requirement: A request the rate limit refused is made again

When TDLib refuses a request that sends a group, or that sends files again, with code 429 and a message that gives the wait ("Too Many Requests: retry after N"), the tool SHALL make the same request again after that wait, by the rules of "A file held back by the rate limit is sent again": only when the wait ends before `timeout_seconds` passes, at most 5 times for a file in one call together with the times its message was sent again, and neither after the timeout nor after a cancellation. No group after it SHALL be sent before the request is accepted, so that the files keep their order. When the request is not made again, its files SHALL be `failed` with the code and message of the last refusal. The files SHALL carry `waited_seconds` as if their messages had failed and been sent again.

#### Scenario: A refused request is made again after the wait

- **WHEN** TDLib refuses the request for a group with a wait that ends before the timeout
- **THEN** the request SHALL be made again after the wait, and the next group SHALL be sent only after it

##### Example: what follows a refusal

Two single files `a` and `b`, timeout 300 seconds; both succeed when they are sent.

| Refusals of the request for `a` | Requests for `a` at (s) | `a` | `b` |
| ------------------------------- | ----------------------- | --- | --- |
| 429, retry after 32 | 0, 33 | `sent`, `waited_seconds` 33 | `sent`, requested at 33 |
| 429, retry after 400 | 0 | `failed` 429 | `failed` 0 "Not sent: sending stopped …" |
| 429, retry after 32, then retry after 290 | 0, 33 | `failed` 429 "Too Many Requests: retry after 290", `waited_seconds` 33 | `failed` 0 "Not sent: sending stopped …" |
| 429, retry after 9 each time | 0, 10, 20, 30, 40, 50 | `failed` 429, `waited_seconds` 50 | `failed` 0 "Not sent: sending stopped …" |
| 429 "Too Many Requests" without a time | 0 | `failed` 429 | `failed` 0 "Not sent: sending stopped …" |
| 400 "Wait: retry after 5" | 0 | `failed` 400 | `failed` 0 "Not sent: sending stopped …" |

##### Example: one timeout and one limit for the whole call

| Case | Result |
| ---- | ------ |
| timeout 60; refused with a wait of 32, then accepted, and the upload never gets a result | `unconfirmed` with `waited_seconds` 33, 60 seconds after the first request |
| timeout 300; refused three times with a wait of 9, then the message fails each time with a wait of 9 | sent again at 40 and 50 seconds, then `failed` 429 with `waited_seconds` 50 |
| timeout 60; refused with a wait of 32 that returns only after 100 seconds; another file follows | no second request; `failed` 429 without `waited_seconds`; the other file is not sent |

##### Example: the request to send again is refused

- **GIVEN** a file whose message failed with a wait of 32 seconds, as the failed message 301
- **WHEN** the request to send 301 again is refused with 429 "Too Many Requests: retry after 10", and the next one is accepted and succeeds as 5001
- **THEN** 301 is requested at 33 and at 44 seconds, and the file is `sent` 5001 with `waited_seconds` 44
