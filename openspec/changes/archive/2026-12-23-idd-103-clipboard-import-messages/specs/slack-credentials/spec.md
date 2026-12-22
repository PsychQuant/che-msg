## MODIFIED Requirements

### Requirement: Clipboard import

`slack-all auth import` SHALL print a one-line browser console command that copies, as JSON, the `id`, `domain`, `name`, `token` and `user_id` of every workspace in `localStorage.localConfig_v2` of `app.slack.com`, wait for the user to press Enter, and read the clipboard. Before that command it SHALL say that the line goes into the browser's JavaScript console and not into the terminal, and that a user who is signed in only in the Slack desktop app can run `slack-all auth import --from-desktop` instead. It SHALL then ask the user to copy the `d` cookie value, wait for Enter, and read the clipboard again. For each workspace it SHALL call `auth.test` with that token and cookie, store only the workspaces whose call succeeds, update `SLACK_WORKSPACES`, and print one line per workspace with its name and the result. The update SHALL merge the stored workspaces into `SLACK_WORKSPACES` as read immediately before it is written, not as read when the import started, so that a workspace another import added, or `slack-all auth remove` removed, while this import waited is kept, or stays removed. It SHALL clear the clipboard after the second read. It SHALL NOT print any token or cookie value.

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
