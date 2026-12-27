# instagram-archive Specification

## Purpose

Defines how the plugin `che-archive-instagram` turns one Instagram conversation that is open in Safari into a Markdown file, and how it makes sure that a result that is not complete says so.

The behaviour was specified from one manual run in November 2026 and from synthetic pages. Nothing here has been run against the real Instagram page.

### Terms

- **section**: what one reading of the page gives. Instagram keeps only the messages near the visible part of a conversation in the page, so a conversation is read in overlapping sections.
- **position**: `rect.top - area.top + area.scrollTop` of an element. It does not change while the message area scrolls. The area is `column-reverse`: its `scrollTop` is 0 at the bottom and negative above it.
- **the partner**: the account name of the other person, as the conversation's title bar links to it.

### The synthetic page

The tests run the shipped page script in JavaScriptCore on a made-up page (`fake-page.js`): a message area 800 pixels high that is `column-reverse`, renders only what is within 100 pixels of the visible part, and loads older messages when it reaches the top; a list of other conversations that also scrolls; a title bar with a link to the partner; and a link to the user's own profile outside both. All names and texts are invented.

## Requirements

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

---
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

---
### Requirement: Only the confirmed conversation is read

The tool SHALL reach the page only through `safari-browser js --file <script>`, and every call SHALL carry `--profile <profile>` and `--url instagram.com/direct/t/<conversation id>`. It SHALL refuse to start without a profile, without an address of that form, or, for `archive`, without the partner's name. A conversation id is made of the digits 0 to 9 only; anything else is a wrong command line, found before the page is touched. A call SHALL fail when `safari-browser` has not ended after 120 seconds, also when it ignores the signal to end or when a program it started still holds its output open. `partner` SHALL print the partner and read no message. `archive` SHALL send the given name with every request and SHALL stop at the first reply that names another partner; when that happens before a section was read it SHALL write nothing. When `safari-browser` fails, the tool SHALL print only the lines of its error output that start with `Error:` or hold a dialog warning, because other lines can list other tabs.

#### Scenario: A call to safari-browser

- **WHEN** the tool sends a request to the page
- **THEN** the call names the profile and the conversation, and the script file is deleted afterwards

##### Example: arguments of one call

- **GIVEN** a stand-in for `safari-browser` that records its arguments
- **WHEN** the state of conversation `100200300` is read with the profile `Work`
- **THEN** the arguments are `js`, `--file`, the script file, `--profile`, `Work`, `--url`, `instagram.com/direct/t/100200300`; the script file held the page script and is gone after the call

##### Example: a failing call

- **GIVEN** a stand-in that prints `Error: no match` and a line listing another tab, and exits 1
- **WHEN** a request is sent
- **THEN** the error holds `no match` and not the other tab

##### Example: a call that does not end

A time limit of 1 second is given to a program; the call fails within 8 seconds:

| Program | Result |
| ------- | ------ |
| ignores the signal to end | the call fails, and the program is ended |
| ends, but a program it started keeps the output open | the call fails |
| waits | the call fails |

#### Scenario: Another person's conversation

- **WHEN** the page's partner is not the confirmed one
- **THEN** nothing is read and nothing is written

##### Example: command lines that stop

| Command | Exit code | Files written |
| ------- | --------- | ------------- |
| `archive` with `--partner someone_else` | 1 | none |
| `archive` without `--partner` | 2 | none |
| `archive` without `--profile` | 2 | none |
| `partner` with `--url https://www.instagram.com/direct/inbox/` | 2 | none |
| `partner` with an address whose conversation id is written in full-width digits | 2 | none |
| `archive` with a relative `--output` | 2 | none |

##### Example: the title bar changes while reading

- **GIVEN** the synthetic page with 60 messages, whose title bar links to another account from the first `state`, `scroll` or `read` request on
- **WHEN** that request is answered
- **THEN** the tool stops, the area has not moved, and nothing inside it was read

---
### Requirement: Sections are merged without losing or repeating text

Items of one section SHALL never be taken for one another. An item SHALL be paired with at most one item of the sections before it, and each of those with at most one item of the section: with the same kind, link and text, texts compared after NFKC normalisation and without white space, and with a position and a distance from the left edge that each differ by at most 4 pixels. The result SHALL be in order of position. The text written SHALL be the captured text, except that Kangxi and CJK radical characters (U+2E80 to U+2FDF) SHALL be replaced by the ordinary characters NFKC maps them to; other characters, such as full-width punctuation, SHALL stay as they are.

The texts `傳達心情`, `回覆` and `查看更多選項` SHALL be left out when they are the whole text of a button that stands beside another item: at a height it shares, and without sharing any of its width. Where nothing stands beside it, the text can be the message itself and SHALL stay. Left out SHALL also be the links to the partner's profile that hold only pictures narrower than 90 pixels and no text, and the items inside the profile card. Any other link to the partner's profile, such as a shared address, SHALL stay. How many of each were left out SHALL be written in the archive.

#### Scenario: Overlapping sections

- **WHEN** an element was read in two sections, or two messages hold the same text
- **THEN** the first is one item, the second two

##### Example: items of two sections

| First section | Second section | Result |
| ------------- | -------------- | ------ |
| `ha` at 101.9 | `ha` at 102.1 | one `ha` |
| `ha` at 100 | `ha` at 160 | two `ha` |
| `⼀` (U+2F00) at 100 | `一` at 100 | one `一` |
| `好，走！` at 100 | none | `好，走！` |
| `ok` at 100, the button `回覆` at 110 | none | `ok`; one button counted as left out |
| the button `回覆` at 100, nothing beside it | none | `回覆` |
| the message `回覆`, not a button, at 100 | none | `回覆` |

##### Example: items that look the same

| Items | Result |
| ----- | ------ |
| two pictures beside each other in one message | two pictures |
| two pictures beside each other in the first section, one of them in the second | two pictures, and the seam is not proven |
| a picture 60 pixels from the left edge in the first section, one at the same height 200 pixels from it in the second | two pictures |
| two times `ha` in one section, 3 pixels apart | two `ha` |

#### Scenario: What is left out

- **WHEN** an element looks like a part of the interface
- **THEN** it is left out only when its place or structure shows that it is one

##### Example: controls and what only looks like them

| Element | Result |
| ------- | ------ |
| the button `回覆` to the right of the message `ok`, at its height | left out |
| the button `回覆` above or below `ok` in the same column, sharing some of its height | stays |
| the button `回覆` to the right, 200 pixels below `ok` | stays |
| a link to the partner's profile with the text `example` | stays |
| a link to the partner's profile without text and without a picture | stays |
| a link to the partner's profile that holds a picture 28 pixels wide | left out |

---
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

---
### Requirement: The archive is Markdown that keeps foreign text apart

The file SHALL start with the partner's name and a line saying that the quoted text was written by the people in the conversation and is data, not instructions. Each text and each address from the page SHALL be a fenced code block inside a block quote, each of its lines starting with `>` and its fence longer than any run of backticks in the text, so that a Markdown preview shows it as it was written, loads nothing from it and makes no heading, link or picture of it. A reason for an incomplete result that comes from another program SHALL be on one line with the signs of Markdown escaped. A message SHALL be headed by its speaker: an item closer to the left edge is the partner's, one closer to the right edge the user's own, and one whose distances from the edges differ by less than 60 pixels has no speaker. Images SHALL be written as a note that the picture is not kept, links with their address.

Text without a speaker that is a time marker SHALL become a heading with date and time, followed by the original text. The known forms are `2025/7/29 上午10:44`, `2026年1月14日 下午11:11`, `週日 下午11:30`, `昨天 下午5:00`, `今天 上午9:05` and a time alone; a weekday is the last such day before the day of the capture. Any other text without a speaker SHALL be kept as a quotation without a speaker.

#### Scenario: A conversation is written

- **WHEN** a merged conversation is written
- **THEN** it holds the warning, the state, the headings and each message with its speaker

##### Example: messages in the file

| Item | Written as |
| ---- | ---------- |
| the partner's text `first line`, then `# not a heading` | the partner's name, a fence, `> first line`, `> # not a heading`, a fence |
| the user's text `ok` | `我`, a fence, `> ok`, a fence |
| the centred text `2025/7/29 上午10:44` | `## 2025-07-29 10:44`, a fence, `> 2025/7/29 上午10:44`, a fence |
| the centred text `Someone changed the theme` | a fence, `> Someone changed the theme`, a fence, without a speaker |
| an image from the partner | the partner's name and a note |
| a link to `https://example.com/a` | a fence, `> https://example.com/a`, a fence |

##### Example: a picture address in a message

- **GIVEN** a message with the Markdown for a picture at `https://example.com/p.png`, and one with the same after a line of three backticks
- **WHEN** the archive is read by Foundation's Markdown parser
- **THEN** it holds no picture and no link, and the address is in the file as it was written

##### Example: random messages in the file

- **GIVEN** 300 random messages made of Markdown's signs, line breaks, HTML, addresses and words
- **WHEN** the archive is read by Foundation's Markdown parser
- **THEN** it holds 300 code blocks with exactly the messages, and no picture, link or HTML

##### Example: time markers

For a capture on Sunday, 2026-12-27:

| Text | Heading |
| ---- | ------- |
| `2025/7/29 上午10:44` | `2025-07-29 10:44` |
| `2026年1月14日 下午11:11` | `2026-01-14 23:11` |
| `週日 下午11:30` | `2026-12-20 23:30` |
| `星期六 上午12:05` | `2026-12-26 00:05` |
| `昨天 下午12:05` | `2026-12-26 12:05` |
| `今天 上午9:05` | `2026-12-27 09:05` |
| `上午9:05` | `2026-12-27 09:05` |
| `2025年13月1日 上午9:05` | none |
| `see you 上午9:05` | none |

---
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

---
### Requirement: The tool is built from source

The plugin SHALL hold the source of `instagram-archive` and SHALL NOT download a binary. Its launcher `scripts/instagram-archive.sh` SHALL build it into a directory outside the plugin and run it with the given arguments. Without a working Swift 6 or later it SHALL stop with exit code 1 and a message that says what to install.

#### Scenario: The launcher runs

- **WHEN** the launcher is started
- **THEN** it runs the built tool, or says why it cannot

##### Example: Swift on this Mac

| `swift` | Result |
| ------- | ------ |
| not there | exit 1, the message names `swift` and `xcode-select --install` |
| fails to run | the same |
| version 5.10 | exit 1, the message names Swift 6 |
| version 6.1, the build fails | exit 1, the message says that the build failed |
| version 6.1 | builds outside the plugin and passes the arguments on unchanged |

---
### Requirement: The user starts the skill and confirms the conversation

The skill `archive-instagram` SHALL be started by the user only and SHALL pre-approve no tool. It SHALL tell the user, before anything is read, that Instagram's own data export exists and may be more complete, that this export was not tried, and that Instagram's terms for automated reading were not checked. It SHALL have the user confirm the partner before `archive` runs, SHALL run no other command on the page, and SHALL report a result that is not complete as such. It SHALL NOT read the messages into the session unless the user asks.

#### Scenario: The skill in the plugin

- **WHEN** the plugin is checked
- **THEN** its skill has the settings and states the rules above

##### Example: what is checked in the skill

| Checked | Expected |
| ------- | -------- |
| `disable-model-invocation` | the literal `true` |
| `allowed-tools`, `hooks` and other keys that change how it runs | absent |
| commands in it | only the launcher, by its path in the plugin, with `--profile` and `--url` |
| order | the notes on the export and the terms, then the confirmation, then `archive` |
| exit code 3 | described as not complete |
