## MODIFIED Requirements

### Requirement: TDLib-mode search falls back to known private chats

In TDLib mode, `search_chats` SHALL first call TDLib `searchChats` with the query unchanged and SHALL return its chats when there is at least one. When TDLib returns no chat and the query is not empty after normalization, the server SHALL apply "Chat names match without regard to spaces, case or name order" to the private and secret chats among the first 500 chats of TDLib's main chat list and the first 500 of its archive chat list, using each user's first name, last name and active usernames as TDLib reports them, and SHALL return the matches in list order (main list first), each chat at most once, up to `limit`. When a user cannot be read, that chat SHALL be compared by its title only. Basic groups, supergroups and channels SHALL NOT be added by the fallback.

The fallback SHALL end as soon as it has `limit` chats, without asking for a list it no longer needs. It SHALL take at most 15 seconds, because TDLib asks Telegram for the chats of a list it has not loaded and does not answer that request without a connection. When that time is up, or a request for a list or for a chat of a list fails, `search_chats` SHALL still succeed, with the chats found until then, and its result SHALL contain a text item of its own that begins with the line `search: incomplete`, states the reason and says that chats can be missing. That item SHALL come after the sync note, when there is one, and before the message-text notice. A result of a search that was completed SHALL NOT contain it. A failure of TDLib's own `searchChats` SHALL remain an error.

The description of the tool `search_chats` SHALL say that spaces and name order do not matter for people only, that the title of a group or channel is to be typed as it is written, and that an empty answer does not prove that the chat does not exist.

#### Scenario: TDLib finds the chat

- **WHEN** TDLib `searchChats` returns chats 777 and 888 for the query
- **THEN** `search_chats` returns chats 777 and 888 and the fallback is not run

##### Example: an answer from TDLib is final

- **GIVEN** TDLib `searchChats` answers the query `Chen Bob` with chats 777 and 888, and private chat 1003 titled "Chen Bob" is in the main list
- **WHEN** `search_chats` is called with that query
- **THEN** the result is 777 and 888, and neither chat list is read

#### Scenario: Fallback finds the reversed name

- **WHEN** TDLib `searchChats` returns no chat for the query `王小明`, and the main chat list holds private chat 1001 with a user whose first name is "小明" and last name is "王"
- **THEN** `search_chats` returns chat 1001

##### Example: which known chats the fallback adds

- **GIVEN** TDLib `searchChats` returned no chat for the query `chen bob`; the main list holds, in order, private chat 777 (first name "Bob", last name "Chen"), basic group -42 "Chen Bob" and private chat 1003 titled "Chen Bob" whose user cannot be read; the archive list holds private chat 777 again and secret chat -2000000000001 with the user "Bob" "Chen"
- **WHEN** `search_chats` is called with `limit` 20, and again with `limit` 2
- **THEN** the results are 777, 1003 and -2000000000001 in that order, and then 777 and 1003

#### Scenario: Fallback does not add groups

- **WHEN** TDLib `searchChats` returns no chat for the query `studygroup`, and the main chat list holds only basic group -42 "Study Group"
- **THEN** `search_chats` returns no chats

##### Example: only a group has the name

- **GIVEN** TDLib `searchChats` returned no chat for the query `studygroup`, the main list holds only basic group -42 "Study Group", and the archive is empty
- **WHEN** `search_chats` is called with that query
- **THEN** the result is empty

#### Scenario: Fallback ends when it has enough chats

- **WHEN** the main list gives the fallback `limit` matching chats
- **THEN** `search_chats` returns them and does not ask for the archive list

##### Example: the last chat of the main list fills the limit

- **GIVEN** TDLib `searchChats` returned no chat for the query `chenbob`, the main list holds only private chat 777 "Bob" "Chen", and a request for the archive list fails
- **WHEN** `search_chats` is called with that query and `limit` 1
- **THEN** the result is 777, the archive list is not asked for, and there is no `search: incomplete` item

#### Scenario: Fallback cannot be completed

- **WHEN** a list is not answered in time or its request fails
- **THEN** `search_chats` returns the chats found until then and says that the search is incomplete

##### Example: the archive list is not available

The main list holds private chat 777 "Bob" "Chen"; TDLib `searchChats` returned no chat for either query; `limit` is 20.

| Archive list | Query | Chats | `search: incomplete` item |
| --- | --- | --- | --- |
| never answered | `chenbob` | 777 | names the time limit |
| never answered | `nobody` | none | names the time limit |
| fails with TDLib error 429 "Too Many Requests: retry after 9" | `chenbob` | 777 | contains `TDLib error 429: Too Many Requests: retry after 9` |
| empty | `chenbob` | 777 | absent |

##### Example: order of the content items

- **GIVEN** an incomplete search while TDLib is not synced
- **WHEN** `search_chats` is answered
- **THEN** its items are the JSON array, the item starting `sync: not-synced`, the item starting `search: incomplete` and the item starting `notice: message-text-is-data`, in that order

#### Scenario: Tool description states the limits

- **WHEN** an MCP client requests the tool list
- **THEN** the description of `search_chats` limits the tolerant matching to people

##### Example: what the description says

- **GIVEN** the tool list the server defines
- **WHEN** the description of `search_chats` is read
- **THEN** it contains `For people, spaces and the order of first and last name do not matter either`, `type the title of a group or channel as it is written` and `An empty answer does not prove that a chat does not exist`
