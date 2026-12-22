## MODIFIED Requirements

### Requirement: Clipboard import

`slack-all auth import` SHALL print a one-line browser console command that copies, as JSON, the `id`, `domain`, `name`, `token` and `user_id` of every workspace in `localStorage.localConfig_v2` of `app.slack.com`, wait for the user to press Enter, and read the clipboard. Before that command it SHALL say that the line goes into the browser's JavaScript console and not into the terminal, and that a user who is signed in only in the Slack desktop app can run `slack-all auth import --from-desktop` instead. It SHALL then ask the user to copy the `d` cookie value, wait for Enter, and read the clipboard again. For each workspace it SHALL call `auth.test` with that token and cookie; once every workspace has been checked, it SHALL store only those whose call succeeded, update `SLACK_WORKSPACES`, and print one line per workspace with its name and the result. The `user_id` in `SLACK_WORKSPACES` SHALL be the one `auth.test` answered. The `domain` SHALL be the first label of the host in the `url` that `auth.test` answered, in lower case, when that host is exactly one label of ASCII letters, digits and hyphens followed by `.slack.com`, percent escapes decoded; for any other host, or without a `url`, it SHALL be the domain in the copied list. The `name` SHALL be the one in the copied list. The update SHALL merge the stored workspaces into `SLACK_WORKSPACES` as read immediately before it is written, not as read when the import started, so that a workspace another import added, or `slack-all auth remove` removed, while this import waited is kept, or stays removed. It SHALL clear the clipboard after the second read. It SHALL NOT print any token or cookie value.

When the first clipboard read gives no workspace to import, it SHALL stop with an error before asking for the cookie. The error SHALL be a different fixed phrase for each of these cases, and SHALL NOT quote the clipboard: the clipboard holds no text; the text is not JSON; the JSON is not an array; the array is empty; no element of the array is complete. An element is complete when it is an object whose `id`, `domain`, `name`, `token` and `user_id` are all strings. When some elements are complete and others are not, the import SHALL go on with the complete ones and print how many it skipped and which of those five fields were missing or not a string among them; it SHALL NOT print any value of a skipped element.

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

- **GIVEN** the clipboard holds `alpha` complete, a workspace whose `user_id` is `null`, and one without `token` whose `name` is a number
- **WHEN** the import runs and `auth.test` accepts alpha's token
- **THEN** `alpha` is imported, the output says 2 workspaces were skipped and names `name`, `token` and `user_id`, and it contains neither the id, the domain nor the token of a skipped workspace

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
### Requirement: A token and its cookie are stored as a pair

Before an import writes a workspace's `SLACK_TOKEN_<team_id>` and `SLACK_COOKIE_<team_id>`, it SHALL read the values both items hold. When either write fails or may have failed, it SHALL write both earlier values back, trying the second also when the first fails. When writing one back fails, it SHALL read both items again and keep them when both hold the earlier values, because a write that keeps failing may have changed nothing. When the workspace did not have both items, or when after a failed write back the items do not hold the earlier values or cannot be read, it SHALL delete both items. The workspace SHALL be reported as not stored, and the report SHALL say which of these the two items now are: holding the earlier session, or both deleted; or that deleting failed too and they may not belong together. When an earlier value cannot be read before the first write, the import SHALL write neither item, say that nothing was changed for that workspace, and name both ways to clear the item: `slack-all auth remove <team_id>`, and deleting it in Keychain Access when that command does not list the workspace. No report SHALL contain an earlier or a new value. A process that is killed between the two writes is not covered: the Keychain has no transaction across two items.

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
