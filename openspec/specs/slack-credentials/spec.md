# slack-credentials Specification

## Purpose

How che-slack-mcp stores, reads, imports and removes the per-workspace Slack session credentials in the macOS Keychain. It exists so that a credential that is equivalent to the user's signed-in session never passes through MCP tool arguments, tool results, environment variables or process arguments. Programs running as the same user can still read the items back with `security` without a prompt; the plugin README says so.

## Requirements

### Requirement: Keychain credential layout

All items SHALL use the Keychain account `che-slack-mcp`. The service `SLACK_WORKSPACES` SHALL hold a JSON array of objects with the keys `team_id`, `domain`, `name` and `user_id`, and no credential, stored as the standard base64 encoding (RFC 4648, with padding) of its UTF-8 bytes so that the stored value contains only characters the write path accepts. A missing `SLACK_WORKSPACES` item SHALL be read as an empty list; a value that is not valid base64 or does not decode to such an array SHALL be reported as an error naming `SLACK_WORKSPACES`. For each workspace in that array the service `SLACK_TOKEN_<team_id>` SHALL hold its `xoxc` token and the service `SLACK_COOKIE_<team_id>` SHALL hold its `d` cookie value. Before an import writes any token or cookie, it SHALL check that the merged `SLACK_WORKSPACES` value can be written in a single write as defined by "Keychain write keeps values off argv"; when it cannot, the import SHALL write nothing and stop with an error that gives the number of workspaces, says the index would not fit, and suggests removing workspaces with `slack-all auth remove`. The import SHALL make this check before it calls `auth.test`, with the workspaces as the browser or the Slack desktop app describes them, and SHALL make it again after every workspace has been verified, with the identities `auth.test` gave, because those can be longer.

#### Scenario: Index lists workspaces without credentials

- **WHEN** workspaces `T01` (domain `alpha`) and `T02` (domain `beta`) have been imported
- **THEN** the `SLACK_WORKSPACES` item base64-decodes to a JSON array of two objects with those team ids and domains, and the items `SLACK_TOKEN_T01`, `SLACK_COOKIE_T01`, `SLACK_TOKEN_T02` and `SLACK_COOKIE_T02` exist

#### Scenario: Index that would not fit is refused before any write

- **WHEN** an import would merge 40 workspaces into an index longer than one write accepts
- **THEN** no `SLACK_TOKEN_*`, `SLACK_COOKIE_*` or `SLACK_WORKSPACES` item is created or changed, and the error names 40 and `slack-all auth remove`

#### Scenario: Index that fits only before verification

- **WHEN** the merged index would fit with the domains the browser gave, and `auth.test` answers with longer domains with which it would not
- **THEN** no Keychain item is created or changed, and the error gives the number of workspaces and suggests `slack-all auth remove`

##### Example: a longer domain from auth.test no longer fits

- **GIVEN** as many workspaces as one index write holds, none imported yet
- **WHEN** they are imported, and `auth.test` gives the first one a domain 60 characters longer
- **THEN** every workspace was verified, nothing is written, and the error says `Nothing was imported` and names `slack-all auth remove`

---
### Requirement: Credential lookup is bounded

Reading an item SHALL run `/usr/bin/security find-generic-password -g` with the account `che-slack-mcp`, the item's service name, and the standard input connected to the null device. A lookup still running after 10 seconds SHALL be terminated and reported as timed out. The read value SHALL NOT be cached by the reader. A missing item SHALL be reported as absent, naming the service, not the value.

#### Scenario: Missing token is reported by name

- **WHEN** `SLACK_WORKSPACES` lists `T01` but `SLACK_TOKEN_T01` does not exist
- **THEN** the lookup result is absent and the message names `SLACK_TOKEN_T01`


<!-- @trace
source: add-che-slack-mcp
updated: 2026-10-31
code:
  - .agents/skills/spectra-ingest/SKILL.md
  - .agents/skills/spectra-drift/SKILL.md
  - .agents/skills/spectra-archive/SKILL.md
  - AGENTS.md
  - .agents/skills/spectra-commit/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - CLAUDE.md
  - .agents/skills/spectra-review/SKILL.md
  - che-msg.code-workspace
  - .agents/skills/spectra-propose/SKILL.md
  - .agents/skills/spectra-audit/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-analyze/SKILL.md
  - .agents/skills/spectra-verify/SKILL.md
-->

---
### Requirement: Keychain write keeps values off argv

Writing an item SHALL start `/usr/bin/security -i` and send the line `add-generic-password -U -a che-slack-mcp -s <service> -w "<value>"` on its standard input, so that the value never appears in any process argument list. Before writing, the value SHALL be checked to contain only the characters `A-Z a-z 0-9 - _ . % + / =`, and the team id inside the service name SHALL be checked to consist of 1 to 32 characters from `A-Z 0-9`; a value or team id that fails its check SHALL be refused with an error naming the service, and nothing SHALL be written.

#### Scenario: Team id with a quote is refused

- **WHEN** a token is about to be written for team id `T01"x`
- **THEN** the write is refused with an error naming the service and no Keychain item is created or changed

#### Scenario: Value with a quote is refused

- **WHEN** a cookie value containing `"` is about to be written for `T01`
- **THEN** the write is refused with an error naming `SLACK_COOKIE_T01` and no Keychain item is created or changed


<!-- @trace
source: add-che-slack-mcp
updated: 2026-10-31
code:
  - .agents/skills/spectra-ingest/SKILL.md
  - .agents/skills/spectra-drift/SKILL.md
  - .agents/skills/spectra-archive/SKILL.md
  - AGENTS.md
  - .agents/skills/spectra-commit/SKILL.md
  - .agents/skills/spectra-discuss/SKILL.md
  - .agents/skills/spectra-debug/SKILL.md
  - CLAUDE.md
  - .agents/skills/spectra-review/SKILL.md
  - che-msg.code-workspace
  - .agents/skills/spectra-propose/SKILL.md
  - .agents/skills/spectra-audit/SKILL.md
  - .agents/skills/spectra-apply/SKILL.md
  - .agents/skills/spectra-analyze/SKILL.md
  - .agents/skills/spectra-verify/SKILL.md
-->

---
### Requirement: Clipboard import

`slack-all auth import` SHALL print a one-line browser console command that copies, as JSON, the `id`, `domain`, `name`, `token` and `user_id` of every workspace in `localStorage.localConfig_v2` of `app.slack.com`, wait for the user to press Enter, and read the clipboard. Before that command it SHALL say that the line goes into the browser's JavaScript console and not into the terminal, and that a user who is signed in only in the Slack desktop app can run `slack-all auth import --from-desktop` instead. It SHALL then ask the user to copy the `d` cookie value, wait for Enter, and read the clipboard again. For each workspace it SHALL call `auth.test` with that token and cookie; once every workspace has been checked, it SHALL store only those whose call succeeded, update `SLACK_WORKSPACES`, and print one line per workspace with its name and the result. The `user_id` in `SLACK_WORKSPACES` SHALL be the one `auth.test` answered. The `domain` SHALL be the first label of the host in the `url` that `auth.test` answered, in lower case, when that host is exactly one label of ASCII letters, digits and hyphens followed by `.slack.com`, percent escapes decoded; for any other host, or without a `url`, it SHALL be the domain in the copied list. The `name` SHALL be the one in the copied list. The update SHALL merge the stored workspaces into `SLACK_WORKSPACES` as read immediately before it is written, not as read when the import started, so that a workspace another import added, or `slack-all auth remove` removed, while this import waited is kept, or stays removed. When `SLACK_WORKSPACES` cannot be read at that point, the error SHALL name the problem with the index and say that the credentials were written, and SHALL NOT tell the user to run the import again, since that would stop at the same problem; when it cannot be written, the error SHALL name both ways on: running the import again, and `slack-all auth remove <team id>`. It SHALL clear the clipboard after the second read. It SHALL NOT print any token or cookie value.

When the first clipboard read gives no workspace to import, it SHALL stop with an error before asking for the cookie. The error SHALL be a different fixed phrase for each of these cases, and SHALL NOT quote the clipboard: the clipboard holds no text; the text is not JSON; the JSON is not an array; the array is empty; no element of the array is complete. An element is complete when it is an object whose `id`, `domain`, `name` and `token` are all strings; a `user_id` that is missing or not a string SHALL NOT make it incomplete, because the one stored comes from `auth.test`. When some elements are complete and others are not, the import SHALL go on with the complete ones and print how many it skipped and which of those four fields were missing or not a string among them; it SHALL NOT print any value of a skipped element.

#### Scenario: One of two workspaces fails verification

- **WHEN** the clipboard holds workspaces `alpha` and `beta`, the cookie is valid for `alpha`, and `auth.test` for `beta` returns `invalid_auth`
- **THEN** only `alpha` is stored, the output reports `alpha` as imported and `beta` as rejected with `invalid_auth`, and no line contains a token or cookie value

##### Example: beta is rejected and alpha is imported

- **GIVEN** the clipboard holds `T01` (`alpha`) and `T02` (`beta`), and `auth.test` accepts alpha's token and answers `invalid_auth` for beta's
- **WHEN** the import runs
- **THEN** the lines `Alpha (alpha, T01): imported` and `Beta (beta, T02): rejected, session invalid (invalid_auth)` are printed, and only `SLACK_TOKEN_T01` and `SLACK_COOKIE_T01` exist

#### Scenario: Index changed while the import waits

- **WHEN** `SLACK_WORKSPACES` lists `gamma` and `delta` when the import starts, and while it waits for the cookie another process removes `gamma` and adds `epsilon`
- **THEN** after `alpha` is imported the index lists `delta`, `epsilon` and `alpha`, and not `gamma`

##### Example: gamma stays removed and epsilon is kept

- **GIVEN** the index lists `T03` and `T04`, and is changed to `T04` and `T05` at the second Enter
- **WHEN** `T01` is imported
- **THEN** the index lists `T04`, `T05`, `T01` in that order

#### Scenario: The first step says where the line goes

- **WHEN** the import prints its first step
- **THEN** the text before the console command says to paste it into the browser's JavaScript console and not into this terminal, and names `slack-all auth import --from-desktop`

##### Example: the first step names the console and the desktop import

- **GIVEN** an import whose input ends at the first prompt
- **WHEN** the printed lines before the console command are read
- **THEN** they contain `JavaScript console`, `not in this terminal` and `slack-all auth import --from-desktop`

#### Scenario: Each kind of unusable first read has its own message

- **WHEN** the first clipboard read holds no workspace to import
- **THEN** the import stops before the cookie step with the message for that case, and nothing from the clipboard is quoted

##### Example: what the first read holds decides the message

| First read | The message says |
| ---------- | ---------------- |
| nothing, or only spaces | the clipboard holds no text |
| `hello` | the text is not JSON |
| `{"teams":{}}` | the JSON is not a list of workspaces |
| `[]` | the workspace list is empty |
| `[{"id":"T01","domain":"alpha","name":"Alpha","user_id":"U01"}]` | no workspace is complete, and `token` is missing |

#### Scenario: An incomplete workspace is skipped

- **WHEN** the clipboard holds one complete workspace and others that lack a field
- **THEN** the complete one is verified and stored, and the output gives the number skipped and the missing fields, and no value of a skipped workspace

##### Example: two of three workspaces are incomplete

- **GIVEN** the clipboard holds `alpha` complete, a workspace whose `domain` is `null`, and one without `token` whose `name` is a number
- **WHEN** the import runs and `auth.test` accepts alpha's token
- **THEN** `alpha` is imported, the output says 2 workspaces were skipped and names `domain`, `name` and `token`, and it contains neither the id, the user id nor the token of a skipped workspace

#### Scenario: A workspace without a user id is imported

- **WHEN** a workspace in the copied list has an id, a domain, a name and a token, and no string `user_id`
- **THEN** it is verified and stored like the others, with the user id from `auth.test`

##### Example: alpha's user_id is missing or not a string

- **GIVEN** the copied `alpha` has no `user_id`, or one that is `null` or the number 7
- **WHEN** the import runs and `auth.test` answers user `U01`
- **THEN** the index entry of `T01` has user id `U01`, and no workspace is reported as skipped

#### Scenario: Index unreadable after the credentials are written

- **WHEN** an import has written a workspace's credentials and `SLACK_WORKSPACES` can then no longer be read
- **THEN** the error says what is wrong with `SLACK_WORKSPACES` and that the credentials are written, and does not suggest running the import again

##### Example: the index turns invalid during an import

- **GIVEN** `SLACK_WORKSPACES` becomes a value that is not base64 while `T01`'s cookie is written
- **WHEN** the import reads it again
- **THEN** the error contains `SLACK_WORKSPACES is not valid base64` and `The credentials of Alpha (alpha, T01) were written`, and not the word `again`

#### Scenario: Identity comes from auth.test

- **WHEN** the copied list gives a workspace a user id or a domain that `auth.test` does not confirm
- **THEN** the index holds the user id and the domain from `auth.test`, and the name from the copied list

##### Example: a stale user id and domain are replaced

- **GIVEN** the copied list says `T01` has domain `alpha`, name `Alpha` and user `U01`
- **WHEN** `auth.test` answers team `T01`, user `U99` and url `https://alpha-renamed.slack.com/`
- **THEN** the index entry is `T01`, `alpha-renamed`, `Alpha`, `U99`

##### Example: which url gives a domain

| `url` in the answer | Domain in the index |
| ------------------- | ------------------- |
| `https://alpha.slack.com/` | `alpha` |
| `https://Alpha.slack.com/` | `alpha` |
| `https://acme.enterprise.slack.com/` | the one in the copied list |
| `https://alpha.slack.com.example.org/` | the one in the copied list |
| `https://slack.com/` | the one in the copied list |
| `https://a%0Ab.slack.com/` | the one in the copied list |
| `https://a%2Fb.slack.com/` | the one in the copied list |
| none | the one in the copied list |

---
### Requirement: Desktop import

`slack-all auth import --from-desktop` SHALL look for the Slack desktop app's data under `~/Library/Containers/com.tinyspeck.slackmacgap/Data/Library/Application Support/Slack` and then under `~/Library/Application Support/Slack`, read the `d` cookie for host `.slack.com` from its `Cookies` database decrypted with the Keychain item `Slack Safe Storage`, read `localConfig_v2` from its `Local Storage/leveldb`, and then verify and store the workspaces exactly as the clipboard import does. A team entry that the clipboard import would skip as incomplete SHALL be skipped here too, and its token SHALL NOT appear in the output. Before reading `Slack Safe Storage` it SHALL tell the user to answer the macOS prompt with Allow and not Always Allow. It SHALL read the databases from temporary copies and delete the copies before exiting, whether or not the import succeeded. When neither data folder exists, or the cookie or `localConfig_v2` cannot be read or decrypted, it SHALL stop with an error that names the step that failed and suggests `slack-all auth import`.

#### Scenario: Slack desktop app is not installed

- **WHEN** neither Slack data folder exists
- **THEN** the command exits non-zero with a message saying no Slack desktop data was found and suggesting `slack-all auth import`, and no Keychain item is changed

#### Scenario: A skipped team's token is not printed

- **WHEN** `localConfig_v2` holds a team entry that is skipped, and its token occurs in the name of a workspace that is imported
- **THEN** the token is redacted in every line printed

##### Example: a name holds a skipped team's token

- **GIVEN** `T03` has only an id and a token, and the name of `T01` is `Alpha ` followed by that token
- **WHEN** the desktop import runs and `auth.test` accepts `T01`'s token
- **THEN** the line `Alpha <redacted> (alpha, T01): imported` is printed, one team entry is reported as skipped, and no line contains `T03`'s token

---
### Requirement: Workspace removal

`slack-all auth remove <workspace>` SHALL accept a team id or a domain, delete that workspace's `SLACK_TOKEN_<team_id>` and `SLACK_COOKIE_<team_id>` items, and remove its entry from `SLACK_WORKSPACES` as read after those items are deleted, not as read when the command started, so that a workspace another `slack-all` imported or removed meanwhile is kept, or stays removed. When no listed workspace matches and the argument, in upper case, is a team id whose token or cookie item is in the Keychain or cannot be read, the command SHALL delete both of those items and say which it deleted; an import that could not write `SLACK_WORKSPACES`, or was killed, leaves such items. Any other argument that does not match SHALL produce an error listing the imported workspaces and SHALL change nothing. When `SLACK_WORKSPACES` cannot be read after the items are deleted, the error SHALL name the problem with the index, say that both items are deleted and that the index entry was not removed, and SHALL NOT tell the user to run the command again, since that would stop at the same problem.

#### Scenario: Remove by domain

- **WHEN** `alpha` (`T01`) and `beta` (`T02`) are imported and the user runs `slack-all auth remove alpha`
- **THEN** the `T01` token and cookie items no longer exist, `SLACK_WORKSPACES` lists only `T02`, and the `T02` items are unchanged

#### Scenario: Index changed during removal

- **WHEN** `SLACK_WORKSPACES` lists `alpha` and `beta` when `slack-all auth remove alpha` starts, and another process adds `gamma` while alpha's items are deleted
- **THEN** the index afterwards lists `beta` and `gamma`

#### Scenario: Index unreadable after the items are deleted

- **WHEN** `slack-all auth remove alpha` has deleted alpha's items and `SLACK_WORKSPACES` can then no longer be read
- **THEN** the error says what is wrong with `SLACK_WORKSPACES` and that alpha's items are deleted, and does not suggest running the command again

##### Example: the index turns invalid during a removal

- **GIVEN** `SLACK_WORKSPACES` becomes a value that is not base64 while alpha's items are deleted
- **WHEN** the removal reads it again
- **THEN** the error contains `SLACK_WORKSPACES is not valid base64` and `Deleted SLACK_TOKEN_T01 and SLACK_COOKIE_T01`, and not `auth remove T01 again`

#### Scenario: Credentials the index does not list

- **WHEN** the Keychain holds a token or a cookie of `T09`, `SLACK_WORKSPACES` does not list `T09`, and the user runs `slack-all auth remove T09`
- **THEN** neither item of `T09` exists afterwards, and `SLACK_WORKSPACES` and every other item are unchanged

##### Example: the items an import left without an entry

- **GIVEN** both items of `T09`, or only its cookie, are in the Keychain, and the index lists `T01` and `T02` or does not exist
- **WHEN** `slack-all auth remove T09` or `slack-all auth remove t09` runs
- **THEN** it prints `Deleted SLACK_TOKEN_T09 and SLACK_COOKIE_T09. SLACK_WORKSPACES listed no workspace T09.`, and the index is not written

---
### Requirement: A token and its cookie are stored as a pair

Before an import writes a workspace's `SLACK_TOKEN_<team_id>` and `SLACK_COOKIE_<team_id>`, it SHALL read the values both items hold. When either write fails or may have failed, it SHALL write both earlier values back, trying the second also when the first fails. When writing one back fails, it SHALL read both items again and keep them when both hold the earlier values, because a write that keeps failing may have changed nothing. When the workspace did not have both items, or when after a failed write back the items do not hold the earlier values or cannot be read, it SHALL delete both items. The workspace SHALL be reported as not stored, and the report SHALL say which of these the two items now are: holding the earlier session, or both deleted; or that deleting failed too and they may not belong together. When an earlier value cannot be read before the first write, the import SHALL write neither item, say that nothing was changed for that workspace, and name both ways to clear the item: `slack-all auth remove <team_id>`, and, for when that fails too, deleting it in Keychain Access. No report SHALL contain an earlier or a new value. A process that is killed between the two writes is not covered: the Keychain has no transaction across two items.

#### Scenario: Cookie write fails for a workspace that was imported before

- **WHEN** `T01` is imported again, its token is written, and the write of its cookie fails
- **THEN** both `T01` items hold their earlier values, and `T01` is reported as not stored with its earlier session still stored

##### Example: the earlier pair is put back

- **GIVEN** `SLACK_TOKEN_T01` and `SLACK_COOKIE_T01` hold an earlier pair
- **WHEN** a new pair is saved and the cookie write times out although it took place
- **THEN** both items hold the earlier pair, and the error says the earlier session is still stored

#### Scenario: Cookie write fails for a new workspace

- **WHEN** `T01` is imported for the first time and the write of its cookie fails
- **THEN** neither `T01` item exists, and `T01` is reported as not stored with both items deleted

##### Example: a new pair is deleted

- **GIVEN** no `T01` item exists
- **WHEN** a pair is saved and the cookie write fails
- **THEN** neither item exists, and the error says both were deleted

#### Scenario: Writing back fails although the earlier pair is there

- **WHEN** a write fails, writing an earlier value back fails as well, and both items hold their earlier values
- **THEN** neither item is deleted, and the workspace is reported as not stored with its earlier session still stored

##### Example: every write of one item fails

- **GIVEN** `SLACK_TOKEN_T01` and `SLACK_COOKIE_T01` hold an earlier pair
- **WHEN** a new pair is saved and every write of the token, or every write of the cookie, fails without storing anything
- **THEN** both items hold the earlier pair, nothing was deleted, and the error says the earlier session is still stored

#### Scenario: The earlier pair cannot be put back

- **WHEN** a write fails, writing the earlier values back fails as well, and the items do not both hold them
- **THEN** both items are deleted, and the report says that the earlier session was lost and the workspace has to be imported again

##### Example: the new token stays in place

- **GIVEN** `SLACK_TOKEN_T01` and `SLACK_COOKIE_T01` hold an earlier pair
- **WHEN** a new pair is saved, the token is written, the cookie write fails, and writing the earlier token back fails
- **THEN** neither item exists, and the error says the earlier session could not be put back

#### Scenario: The earlier pair cannot be read

- **WHEN** one of a workspace's items exists but cannot be read
- **THEN** neither item is written, and the report says that nothing was changed and how to clear the item

##### Example: an unreadable cookie stops the save

- **GIVEN** `SLACK_TOKEN_T01` holds a value and reading `SLACK_COOKIE_T01` fails
- **WHEN** a new pair is saved
- **THEN** no item is written or deleted, and the error names `SLACK_COOKIE_T01`, says nothing was changed, and names `slack-all auth remove T01` and Keychain Access

---
### Requirement: One slack-all changes the stored workspaces at a time

`slack-all auth import`, with or without `--from-desktop`, and `slack-all auth remove` SHALL hold one exclusive lock, shared by every `slack-all` process of the user, from before their first write or delete of a Keychain item until they have written `SLACK_WORKSPACES`. They SHALL NOT hold it while waiting for the user to press Enter, for a macOS prompt for `Slack Safe Storage`, or for `auth.test`. The lock SHALL be a file of its own, readable and writable only by the user, and SHALL be released when the process ends however it ends. A command that does not get the lock within 30 seconds, or cannot use the lock file, SHALL stop with an error saying that nothing was changed.

#### Scenario: Two removals at once

- **WHEN** `alpha` and `beta` are imported, and a second process removes `beta` while the first is removing `alpha`
- **THEN** the index afterwards lists neither

##### Example: a removal that starts during another one

- **GIVEN** the index lists `T01` and `T02`
- **WHEN** the removal of `T02` starts after the removal of `T01` has read the index and before it writes it
- **THEN** both removals succeed, no `T01` or `T02` item exists, and the index is empty

#### Scenario: Import and removal of the same workspace

- **WHEN** a second process removes `alpha` while the first is storing it again
- **THEN** the index lists `alpha` exactly when both of its items exist

##### Example: a removal that starts between the token and the cookie

- **GIVEN** `T01` is imported
- **WHEN** it is imported again, and its removal starts after the new token is written and before the cookie is
- **THEN** the import succeeds, the removal then succeeds, and neither a `T01` item nor an index entry for it is left

#### Scenario: The lock stays taken

- **WHEN** another process keeps the lock for longer than the command waits
- **THEN** the command stops with an error saying that another `slack-all` is changing the stored workspaces and that nothing was changed, and no Keychain item is written or deleted

##### Example: import and removal give up while the lock is held

- **GIVEN** the lock is held and the wait is set to 0.2 seconds
- **WHEN** `alpha` is imported, and when it is removed
- **THEN** each stops with an error containing `Nothing was changed`, and the Keychain is as it was
