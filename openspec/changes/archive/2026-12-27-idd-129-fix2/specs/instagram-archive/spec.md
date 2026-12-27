## MODIFIED Requirements

### Requirement: The page is read by structure

The page script SHALL find the message area as the one `div` that scrolls vertically (`overflow-y` `auto` or `scroll`), has `flex-direction: column-reverse` and holds an element with `dir="auto"`; when several match, only those whose content is higher than the box SHALL count. It SHALL NOT use class names or the text of a message. The partner SHALL be the only profile that a link above the message area and within its width leads to. When the page is not the requested conversation on `instagram.com`, when there is not exactly one message area, or when there is not exactly one such profile, the script SHALL report which, and the tool SHALL stop with an error instead of treating the page as empty.

Every request but the one for the partner SHALL carry the account the user confirmed. When the title bar links to another account, the script SHALL report that before it scrolls and before it reads anything inside the message area. To find the partner it SHALL read nothing inside the message area either.

The card with the partner's profile SHALL be the smallest element around a link or button with the text `查看個人檔案` that also holds a link to the partner and a further text, link or picture, and in which the control itself, its text, and every link, text and picture at least 90 pixels wide is centred. The control SHALL take up room on the page and its text SHALL be visible; links and pictures that are not visible SHALL NOT count. A link to the partner outside such an element SHALL NOT count as the card, whatever its place or text. An item above the card SHALL make the start unconfirmed, also when it has no speaker.

The script SHALL change nothing in the page but the scroll position of the message area.

#### Scenario: The message area and the partner are found

- **WHEN** the page script runs on a page
- **THEN** it reports the state of the one message area and the partner, or the reason why it cannot

##### Example: pages and what is found

| Page | Result |
| ---- | ------ |
| the synthetic page | the partner, and `scrollTop` 0 |
| another conversation id in the address | error `other-page` |
| another host | error `other-page` |
| the message area is not `column-reverse` | error `no-message-area` |
| two message areas | error `several-message-areas` |
| no profile link in the title bar | error `no-partner` |
| links to two profiles in the title bar | error `several-partners` |

#### Scenario: The start is proven by the profile card

- **WHEN** a conversation of 60 messages has been read from the top
- **THEN** its start counts as read only when the card is there, and what only looks like a part of the card is kept as an item

##### Example: what is at the top

| At the top of the conversation | Start |
| ------------------------------ | ----- |
| the card | read |
| a centred link to the partner with the text `Example Partner` | not read; the link is in the archive |
| a centred link to the partner with the text `查看個人檔案` | not read; the link is in the archive |
| a centred text `查看個人檔案` | not read |
| a name with a link `查看個人檔案` to the partner, at the left edge | not read |
| a name with a link `查看個人檔案` to another account, centred | not read |
| a centred link to the partner with a name, and below it a button `查看個人檔案` at the left edge | not read |
| the same, with the button centred | read |
| the same, with the button as wide as the area and its text at the left edge | not read |
| the same, with a button that has no width | not read |

##### Example: something above the card

A section at the top of the conversation holds an item 60 pixels above the card, and one below it:

| Distance of the upper item from the left and the right edge | Start |
| ----------------------------------------------------------- | ----- |
| 60 and 500 pixels | not read; both items are in the archive |
| 20 and 20 pixels | not read; both items are in the archive |
| 300 and 310 pixels | not read; both items are in the archive |

#### Scenario: A section is read

- **WHEN** the script reads a section
- **THEN** it gives one item for each innermost `dir="auto"` element with text, each visible `img` at least 90 pixels wide and each visible link, with its position, size and distance from both edges; a link that is not visible itself but holds something visible counts as visible; the place of an element with `display: contents`, which has no box of its own, is that of its visible texts and pictures; a `dir="auto"` element that has visible text of its own next to a nested one is given whole; block elements and `br` give new lines; hidden text is not given; an emoji that is an image narrower than 90 pixels is given as its `alt` text, in its place; such an image outside every `dir="auto"` element is an item of its own when its `alt` text is made of emoji only; and white space at the start and the end of a text is given when the page shows it, while a text of white space only is no item

##### Example: elements of one screen

| In the message area | Given |
| ------------------- | ----- |
| text `hello` | text `hello` |
| text `see `, a nested `dir="auto"` element `this`, text ` now` | text `see this now` |
| text `ok `, an image 16 pixels wide with `alt` `👍` | text `ok 👍` |
| an image 200 pixels wide | an image |
| an avatar 28 pixels wide | no image |
| a link `https://example.com/a` with the text `Example` | the text and the link |

##### Example: the text of an element

| Element with `dir="auto"` | Texts given |
| ------------------------- | ----------- |
| a `span` with `see `, a nested `dir="auto"` element `this`, a `span` with ` now` | `see this now` |
| two nested `dir="auto"` elements `one` and `two`, no text of its own | `one`; `two` |
| `first`, a block with the emoji `👍` and `second`, a hidden `span` | `first`, new line, `👍second` |
| the emoji `👍`, a `span` that is not visible, `a`, white space with a line break, `b`, `br`, and `c`, a line break, `  d` in a `pre-wrap` element | `👍a b`, new line, `c`, new line, `  d` |
| the emoji `👍`, a nested `dir="auto"` element `ok` | `👍ok` |
| a hidden `span`, a nested `dir="auto"` element `ok` | `ok` |
| two spaces, `one`, a line break, ` two`, two spaces, all `pre-wrap` | the same |
| white space only, `pre-wrap` | none |
| ` one `, a block ` two `, `br`, without a style that keeps white space | `one`, new line, `two` |
| `see `, a nested `dir="auto"` element `this`, the outer element `display: contents` | `see this` |

##### Example: an element without a box

- **GIVEN** a `dir="auto"` element with `display: contents` that holds the text `see ` 60 to 160 pixels from the left edge and 100 to 120 below the top of the area, the text `this` 160 to 240 pixels from the left edge and 120 to 150 below the top, and a hidden text as large as the page
- **WHEN** the section is read
- **THEN** it gives one text `see this`, 100 pixels below the top, 60 pixels from the left and 560 from the right edge, 180 wide and 50 high

##### Example: what is not visible

| In the message area | Items |
| ------------------- | ----- |
| a link with `visibility: hidden` | none |
| the same link, visible | 1 |
| a link with `visibility: hidden` that holds a visible text | 2, the text and the link |
| an image 200 pixels wide with `visibility: hidden` | none |
| the same image, visible | 1 |
| the emoji `👍` as an image with `visibility: hidden` | none |

##### Example: a picture of an emoji

An image 16 pixels wide, outside every `dir="auto"` element:

| `alt` | Text given |
| ----- | ---------- |
| `👍` | `👍` |
| `❤️` | `❤️` |
| `🇯🇵👩‍👩‍👧` | `🇯🇵👩‍👩‍👧` |
| `1️⃣` | `1️⃣` |
| empty | none |
| `12` | none |
| `photo of someone 👍` | none |

##### Example: random elements

- **GIVEN** 400 random trees of block and inline elements, up to 4 deep, with and without `dir="auto"`, `hidden` and `display: contents`, that hold different words as text or as emoji
- **WHEN** each is read
- **THEN** every visible word is in the texts exactly once and no hidden word is

### Requirement: The conversation is read from its start to its end

The tool SHALL scroll the message area up until it was at the top with the same height as before in three readings in a row that all show the card with the partner's profile, or in ten in a row when they do not all show it. It SHALL stop with an error when the area does not move above its bottom position although its height did not change; when the height changed, it SHALL try again. After 20,000 steps without so many readings in a row it SHALL stop climbing; the start is then not confirmed and the result is not complete.

From there it SHALL read a section, scroll down by 40 % of the area's height, at most 450 pixels, and repeat until it is at the bottom. It SHALL read the first and the last section a second time, each after a wait, so that every part of the conversation is on the screen in at least two readings. Whether that is so SHALL be judged by where the area really was at each reading, not by where it was told to scroll: when a part more than 4 pixels high was on the screen in only one, the result is not complete. After every scroll it SHALL wait a random time between 1.6 and 3.2 seconds, and only then SHALL it judge whether the area moved. When it did not move down before the bottom, the reading ends there and the result is not complete.

#### Scenario: Older messages load on the way up

- **WHEN** the page holds only the newest messages of a longer conversation at first
- **THEN** every message is in the result once and in order, and the result is complete

##### Example: 120 messages that load 40 at a time

- **GIVEN** the synthetic page with 120 different messages, loading 40 at a time
- **WHEN** it is archived
- **THEN** the archive holds the 120 messages in order, each once, and is complete

##### Example: a conversation that fits on one screen

- **GIVEN** the synthetic page with 3 messages
- **WHEN** it is archived
- **THEN** the archive holds the 3 messages and is complete

##### Example: a first part smaller than the screen

- **GIVEN** the synthetic page with 60 messages, of which 3 are there at first and 30 more load at a time
- **WHEN** it is archived
- **THEN** the archive holds the 60 messages and is complete

##### Example: the card comes late

- **GIVEN** the synthetic page with 60 messages, whose card is there in the 4th state read, not in the 5th, and again from the 6th on
- **WHEN** it is archived
- **THEN** reading starts after the card was there in three states in a row, and the archive is complete

##### Example: a top that never settles

- **GIVEN** the synthetic page with 60 messages, whose height changes at every step of a climb of at most 50 steps and is the same from then on
- **WHEN** it is archived
- **THEN** the result is not complete, and the reason holds 開頭 and the 50 steps

#### Scenario: The page scrolls slowly

- **WHEN** a scroll takes effect only after the call that asked for it has returned
- **THEN** the conversation is read to its end all the same

##### Example: slow pages

- **GIVEN** the synthetic page with 60 messages, whose area moves only before the next call
- **WHEN** it is archived
- **THEN** the archive holds the 60 messages and is complete

#### Scenario: The ends are read twice

- **WHEN** a message in the first or the last section, where no other section shows it, is missing in one reading of that section
- **THEN** the result is not complete

##### Example: a message that is late

| Not rendered in the first of the two readings | Result |
| --------------------------------------------- | ------ |
| a message in the first section, 300 pixels below the top of the area | not complete, the reason holds 接不上 |
| a message in the last section, 760 pixels below the top of the area | not complete, the reason holds 接不上 |

#### Scenario: Everything is read twice

- **WHEN** the area is not where the reading expected it
- **THEN** a part that was on the screen in one reading only makes the result incomplete

##### Example: places of the readings

| The synthetic page with 60 messages | Result |
| ----------------------------------- | ------ |
| moves down by 200 pixels before the second reading of the first section | not complete, the reason holds 只讀到一次 |
| moves up by 200 pixels before the second reading of the last section | not complete, the reason holds 只讀到一次 |
| stops only at every 600th pixel, so that sections share 200 of 800 pixels | not complete, the reason holds 只讀到一次 |

#### Scenario: The area does not scroll up

- **WHEN** the area's content is higher than the area but `scrollTop` stays 0 after scrolling up
- **THEN** the tool stops with an error and writes nothing

##### Example: a page that ignores scrolling

- **GIVEN** the synthetic page with 40 messages, whose message area ignores a new `scrollTop`
- **WHEN** it is archived
- **THEN** the tool fails with the message that the page did not scroll up

#### Scenario: Waiting between steps

- **WHEN** the tool reads a conversation
- **THEN** it waits after each scroll, for a random time

##### Example: waits

- **GIVEN** the synthetic page with 60 messages
- **WHEN** it is archived
- **THEN** there is one wait for each scroll and one more for each of the two second readings, every read is preceded by a wait or by the state read after one, and 200 drawn waiting times lie between 1.6 and 3.2 seconds and are not all equal

### Requirement: A result that is not complete says so

A result SHALL be complete only when all of these hold: the climb to the start settled; the first section is at the top of the area, holds the card with the partner's profile, and nothing that was kept is above the card; the last section is at the bottom; the area had the same height in every section, from the first to the second reading of the last, and in the reply to every scroll between them; every part from the first to the last section was on the screen in at least two readings; no reading failed on the way; each section holds an item; each two sections that follow each other overlap, share an item that lies in the overlap by more than 4 pixels, and agree on every item that does; the time markers do not go back in time; at least one message was read; and every captured text that was not left out is found in the text to be written.

A complete result says no more than this. What the page did not show, and a change that leaves the height and the overlaps as they were, stays unnoticed. So can an item that changes its own height between two readings while the height of the area stays the same.

Otherwise the name of the file SHALL end with `-incomplete.md`, the file SHALL say at its start that it is not complete and why, the tool SHALL print the same, and its exit code SHALL be 3. The exit code SHALL be 0 only for a complete result, 1 for an error without a result, and 2 for a wrong command line.

#### Scenario: Something is missing

- **WHEN** a part of the conversation could not be read
- **THEN** what was read is written and marked as not complete, with the reason

##### Example: faults and the reason given

| Fault in the synthetic page with 60 messages | Reason names |
| -------------------------------------------- | ------------ |
| no profile card at the top | 開頭 |
| scrolling down stops working after the third section | 最底 |
| the page changes to another conversation after the third section | 中斷 |
| a section in which nothing is rendered | 中斷 |
| a section in which only its upper half is rendered | 接不上 |
| a section in which a band in its middle is not rendered | 接不上 |
| all messages move by 90 pixels after the third section | 接不上 |
| two time markers in the wrong order | 時間標記 |

##### Example: sections with a gap

- **GIVEN** two sections 800 pixels high whose tops are 900 pixels apart
- **WHEN** they are merged
- **THEN** the result is not complete and the reason names both sections

##### Example: evidence for a seam

Two sections 800 pixels high whose tops are 320 pixels apart, each read twice, both holding one item 40 pixels high; the upper one also holds an item above the overlap:

| The item is | Result |
| ----------- | ------ |
| 200 pixels below the top of the lower section | complete |
| 500 pixels below it, outside the overlap | not complete, the reason says that the overlap holds nothing in common |

##### Example: a call that hangs on the way

- **GIVEN** a stand-in for `safari-browser` that answers until the first section was read, then ignores the signal to end and does not finish
- **WHEN** the conversation is archived
- **THEN** the first section is written to a file that ends with `-incomplete.md`, the reason says that the call did not end, and the exit code is 3

#### Scenario: The conversation changes while it is read

- **WHEN** messages load above what was read, or arrive below it
- **THEN** the height of the area changes, and the result is not complete

##### Example: when the height changes

| The height grows by 500 pixels before | Result |
| ------------------------------------- | ------ |
| the 2nd reading | not complete, the reason holds 高度 |
| the 3rd reading | not complete, the reason holds 高度 |
| the 5th reading | not complete, the reason holds 高度 |
| the last reading | not complete, the reason holds 高度 |

##### Example: a height that only a scroll reports

- **GIVEN** the synthetic page with 60 messages, whose height is 500 pixels more in the reply to one scroll on the way down and as before in every reading
- **WHEN** it is archived
- **THEN** the result is not complete, and the only reason is the height

#### Scenario: Files and exit codes

- **WHEN** `archive` has read a conversation
- **THEN** the name of the file, its start, the printed text and the exit code agree on whether it is complete, and no printed line holds the text of a message

##### Example: a complete and an incomplete run

| Synthetic page | Exit code | File name ends with | File and output hold |
| -------------- | --------- | ------------------- | -------------------- |
| 60 messages | 0 | `.md`, not `-incomplete.md` | 完整, not 不完整 |
| 60 messages without the profile card | 3 | `-incomplete.md` | 不完整 |

### Requirement: The archive stays out of git and of agent instructions

Before anything is read, the tool SHALL refuse an output directory when a component of its path is `.claude`, compared without regard to letter case, or `..`, in the path as given or in the path its existing part leads to with links resolved. It SHALL refuse a path that is not a directory, or whose parent is not one, at once and without waiting for the other end of a pipe. It SHALL refuse one inside a git work tree, also when a disk mounted inside the work tree holds it, unless `git check-ignore` says that the file to be written is ignored there; when work trees are inside each other, each of them SHALL ignore it. Only git's answer that there is no repository in the directory or any of its parents SHALL count as being in no work tree; on any other failure of git the directory SHALL be refused. A refused directory SHALL NOT be created.

An accepted directory SHALL be opened before anything is read, and the file SHALL be written through that opening. Just before the file gets its name, the path SHALL still lead to the opened directory and the checks above SHALL be made again for the place where the system says that the opened directory is now; when one fails, nothing SHALL be written. The same SHALL be done right after the file got its name, because the directory can be moved in between; when it fails then, the file SHALL be removed and the exit code SHALL be 1. The text SHALL first be written whole to a file ending with `.partial.md` in the same directory, which git ignores as well, and SHALL get its name only then. On any error that file SHALL be removed. The file SHALL be readable by its owner only: its mode SHALL be set to 0600 and read back through the open file, whatever the umask is, and where it is not 0600 then, the directory SHALL be refused; access entries that the directory hands down SHALL be removed, and when they cannot be, the directory SHALL be refused. A disk for which macOS ignores ownership cannot keep the file private, and the tool does not notice that. An existing file SHALL NOT be replaced.

#### Scenario: Where the output goes

- **WHEN** an output directory is given
- **THEN** it is accepted only outside `.claude` and outside git work trees that would commit it

##### Example: output directories

| Directory | Result |
| --------- | ------ |
| `plain/out`, in no work tree | accepted |
| `repo/out`, not ignored | refused |
| `repo/ignored/out`, with `ignored/` in `.gitignore` | accepted |
| `link/out`, where `link` leads to `repo` | refused |
| `project/.claude/rules` | refused |
| `project/.Claude/out` | refused |
| `link2`, a link to `project/.claude` | refused |
| `plain/../repo/out` | refused |
| `project/.claude-archive` | accepted |

##### Example: what git answers

| Directory | Result |
| --------- | ------ |
| `broken/out`, where `broken/.git` names a repository that is not there | refused |
| `repo/inner/out`, ignored in the work tree `repo/inner` but not in `repo` | refused |
| the same, once `inner/` is in the `.gitignore` of `repo` | accepted |

##### Example: not a directory

| Path | Result |
| ---- | ------ |
| a named pipe that nobody writes to | refused within 4 seconds, the message says that it is not a directory |
| a link to it | the same |
| a file | the same |

##### Example: the mode of the file

- **GIVEN** a directory that was accepted, and a umask of 0777
- **WHEN** a file is written there
- **THEN** its mode is 0600

##### Example: the written file

- **GIVEN** an accepted directory that does not exist yet
- **WHEN** a file is written there twice under the same name
- **THEN** the first has the mode 0600 in a directory with the mode 0700, and the second fails and leaves the first unchanged

##### Example: a disk inside a work tree

- **GIVEN** a disk mounted at `repo/disk`
- **WHEN** the output directory is on that disk
- **THEN** it is refused, and accepted once `disk/` is in the `.gitignore` of `repo`

##### Example: a file that cannot be written whole

- **GIVEN** a disk of 1 MB and a conversation with a message of 3 MB
- **WHEN** it is archived onto the disk
- **THEN** the exit code is 1 and no file is left; a short conversation fits

##### Example: a directory whose files others may read

- **GIVEN** a directory whose access entries let everyone read new files
- **WHEN** a conversation is archived there
- **THEN** the file has no access entries

#### Scenario: The place changes while the conversation is read

- **WHEN** the output directory is not what it was when it was accepted
- **THEN** the exit code is 1 and no file is written anywhere

##### Example: what changes

| Change after the first section | Result |
| ------------------------------ | ------ |
| the path is a link that now leads into `.claude` | exit 1, no file |
| the path is a link that now leads to another directory | exit 1, no file |
| the directory was moved into `.claude`, and the link follows it | exit 1, no file |
| git no longer ignores the directory | exit 1, no file |

##### Example: at the last moment

The directory is moved after the last check before the file gets its name, and another directory takes its place:

| The directory is moved to | Result |
| ------------------------- | ------ |
| a place in `.claude` | an error, no file in either directory |
| a place in a work tree that does not ignore it | an error, no file in either directory |
| another place | an error, no file in either directory |
