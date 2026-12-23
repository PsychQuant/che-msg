# telegram-chat-search Specification

## Purpose

Defines how `search_chats` matches a query against chat names, in TDLib mode and while another process holds TDLib (local-cache mode), so that a name typed without its spaces, in the other name order, or as a username still finds the chat.

## Requirements

### Requirement: Chat names match without regard to spaces, case or name order

The server SHALL decide whether a chat matches a query by one rule, used wherever this capability applies it. The query and every compared name SHALL be normalized by removing every Unicode whitespace character; comparison SHALL be case-insensitive. A chat SHALL match a query whose normalized form is not empty when at least one of the following holds:

- the normalized chat title contains the normalized query;
- the chat is a private or secret chat, the user's first and last name are known, and the normalized concatenation of the last name followed by the first name contains the normalized query;
- one of the chat's active usernames, when known, contains the normalized query after one leading `@` is removed from the query; when nothing is left, no username matches.

A name that is not known SHALL NOT be guessed; the chat is then compared by the names that are known.

#### Scenario: Name typed without the space

- **WHEN** the query is `AdaKim` and a private chat is titled "Ada Kim"
- **THEN** the chat matches

#### Scenario: Name in the other order

- **WHEN** the query is `王小明` and a private chat with a user whose first name is "小明" and last name is "王" is titled "小明 王"
- **THEN** the chat matches

##### Example: matching table

| Query | Chat | Known names | Matches |
| --- | --- | --- | --- |
| `CHEN` | private "Bob Chen" | first "Bob", last "Chen" | yes |
| `bobchen` | private "Bob Chen" | first "Bob", last "Chen" | yes |
| `Chen Bob` | private "Bob Chen" | first "Bob", last "Chen" | yes |
| `chenbob` | basic group "Bob Chen" | none | no |
| `study group` | basic group "Study Group" | none | yes |
| `@quietfox` | private "Ada Kim" | username `quietfox_example` | yes |
| `QuietFox` | private "Ada Kim" | username `quietfox_example` | yes |
| `quietfox` | private "Ada Kim" | username not known | no |
| `@` | private "Ada Kim" | username `quietfox_example` | no |
| `   ` | any chat | any | not decided by this rule (empty after normalization) |

---
### Requirement: Local-cache search applies the matching rule

While another process holds TDLib, `search_chats` SHALL return the chats the local cache knows, archived ones included, that match the query by "Chat names match without regard to spaces, case or name order", in the order the cache lists chats, up to `limit`. The first and last names SHALL come from the user record of a private chat or of a secret chat's user. Active usernames SHALL be compared only as "Local-cache search matches usernames" defines. A query that is empty after normalization SHALL list the main chat list, as an empty query does.

#### Scenario: Name in the other order from the local cache

- **WHEN** `search_chats` is called with query `Chen Bob` while another process holds TDLib, and the cache holds private chat 777 whose user record has first name "Bob" and last name "Chen"
- **THEN** the result contains chat 777

#### Scenario: Existing title matches still found

- **WHEN** `search_chats` is called with query `CHEN`, `study` or `news` while another process holds TDLib, and the cache holds private chat 777 "Bob Chen", basic group -42 "Study Group" and archived channel -1000000000043 "Daily News"
- **THEN** the results are [777], [-42] and [-1000000000043] respectively

##### Example: queries against the cache

- **GIVEN** the cache holds private chat 777 whose user record has first name "Bob" and last name "Chen", basic group -42 "Study Group", and archived channel -1000000000043 "Daily News"
- **WHEN** `search_chats` is called with each of the queries below while another process holds TDLib
- **THEN** it returns these chats

| Query | Chats |
| --- | --- |
| `CHEN`, `bobchen`, `Chen Bob`, `chenbob` | 777 |
| `studygroup` | -42 |
| `news` | -1000000000043 |
| `groupstudy` | none |

#### Scenario: Whitespace-only query

- **WHEN** `search_chats` is called with query `"  "` while another process holds TDLib
- **THEN** the result lists the main chat list, as for an empty query

##### Example: spaces list the main list

- **GIVEN** the cache of "queries against the cache", whose main chat list is 777, -42 and 888 in that order, and whose archive holds -1000000000043
- **WHEN** `search_chats` is called with the empty query, with two spaces, and with an ideographic space followed by a tab, while another process holds TDLib
- **THEN** each result is 777, -42 and 888 in that order

---
### Requirement: Local-cache search matches usernames

While another process holds TDLib, the active usernames that `search_chats` compares SHALL come from the user record of a private chat or of a secret chat's user, and from the channel record of a supergroup or channel, decoded in the TDLib 1.8.60 record format. A record that keeps a single username the way older TDLib versions stored it SHALL have that username. A record whose flags say it has no usernames SHALL have none, without decoding past its name. A record that cannot be decoded as far as its usernames, or whose decoded username is not 1 to 32 ASCII letters, digits and underscores, SHALL leave the chat compared by title and name only, and SHALL be counted among the undecodable records in the source note, once per search however many chats it belongs to.

#### Scenario: Username found in the local cache

- **WHEN** `search_chats` is called with query `@quietfox` while another process holds TDLib, and the cache holds private chat 1001 titled "Ada Lovelace" whose user record has the active username `quietfox_example`
- **THEN** the result contains chat 1001

##### Example: usernames after a profile photo, and of a supergroup

- **GIVEN** the cache holds private chat 1001 whose user record "Ada" "Lovelace" has a profile photo stored on Telegram's servers and the active usernames `quietfox_example` and `second_fox`; and supergroup -1000000000044 "Reading Club" whose channel record has a photo, default permissions and the active username `pagefox_example`
- **WHEN** `search_chats` is called with queries `@quietfox`, `second_fox`, `pagefox` and `fox_` while another process holds TDLib
- **THEN** the results are [1001], [1001], [-1000000000044], and both chats, and each source note counts zero undecodable records

#### Scenario: Record without usernames needs no further decoding

- **WHEN** the flags of a user or channel record say it has no usernames
- **THEN** the chat has no active usernames and the record is not counted as undecodable, whatever follows its name

##### Example: user record with the usernames flag clear

- **GIVEN** the cache holds private chat 777 whose user record is version 57 with a first flag word that has bit 8 set and bit 28 clear, a zero second flag word, names "Bob" and "Chen", followed by the bytes `FF FF FF`
- **WHEN** `search_chats` is called with query `chen` while another process holds TDLib, and no other record is undecodable
- **THEN** the result contains chat 777 and the source note counts zero undecodable records

#### Scenario: Username part not decodable

- **WHEN** `search_chats` is called with query `bob` while another process holds TDLib, the user record of private chat 777 ("Bob Chen") has the usernames flag set and decodes up to its name but not as far as its usernames, and no other record is undecodable
- **THEN** the result contains chat 777, and the source note counts one undecodable record

##### Example: a profile photo in a form the reader does not decode

- **GIVEN** the cache holds private chat 777 and a secret chat with the same user 777, whose record "Bob" "Chen" has the usernames flag set and a profile photo stored as a local file
- **WHEN** `search_chats` is called with query `bob`, and then with query `quietfox`, while another process holds TDLib, and no other record is undecodable
- **THEN** the first result contains both chats and the second none, and each source note counts one undecodable record

---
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
