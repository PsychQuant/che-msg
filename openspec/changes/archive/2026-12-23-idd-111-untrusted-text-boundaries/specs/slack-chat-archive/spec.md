## MODIFIED Requirements

### Requirement: Slack archive tool parameters

The server SHALL expose an MCP tool `archive_conversation_to_markdown` with the workspace selection of the `slack-mcp-tools` capability, a required string `conversation_id`, a required string `output_dir`, an optional string `after_ts`, an optional string `since_date` in the form `YYYY-MM-DD`, an optional string `utc_offset` in the form `+HH:MM` or `-HH:MM` and at most 18:00 either way, and an optional integer `thread_lookback_days` from 0 to 365 with default 30. `output_dir` SHALL be an absolute path, and SHALL be refused, before Slack is called and before anything is created, when any component of it is `.claude`, compared without regard to letter case, in the path as given or in the path its existing part leads to with symbolic links resolved; no other directory name is refused. When the archive directory is inside a git work tree, which means that it or a directory above it, symbolic links resolved, holds a directory or file named `.git`, the archive SHALL be written as usual and every result that is not an error SHALL have a `warning` naming that work tree and asking to make sure that git ignores the archive; otherwise the result SHALL have no `warning`. When both `after_ts` and `since_date` are given, `after_ts` SHALL take precedence. When `utc_offset` is absent, the offset recorded in the conversation's existing day files under `output_dir` SHALL be used, and the server's local offset at the time of the call only when there is no day file; `since_date` SHALL start at midnight at the offset used, and the result SHALL report it. A given `utc_offset` that differs from the recorded one SHALL be refused with a message naming both. Without `utc_offset`, a first day file that is not a regular file, a day file without a readable offset, or day files recording different offsets SHALL be refused with a message naming the file. These refusals SHALL come before Slack is called. An invalid argument SHALL produce `isError: true` with a message naming the argument and SHALL NOT write any file.

#### Scenario: Relative output directory is refused

- **WHEN** the tool is called with `output_dir` `archives/slack`
- **THEN** the result has `isError: true`, the message names `output_dir`, and no file is written

#### Scenario: The clock changes after the first archive

- **WHEN** a conversation was archived without `utc_offset` while the server was at one offset, and the tool is called without `utc_offset` while the server is at another
- **THEN** the call succeeds at the offset the day files record

##### Example: archived in summer, called again in winter

- **GIVEN** a first call without `utc_offset` while the server is at `+02:00`, which wrote `2026-10-20.md`
- **WHEN** the tool is called without `utc_offset` while the server is at `+01:00`, and Slack has a new message `1793658600.000100` (00:30 on 2026-11-03 at `+02:00`)
- **THEN** the message is written to `2026-11-03.md` with the time `00:30` and `utc_offset` `+02:00`, and the result's `utc_offset` is `+02:00`

##### Example: which offset a call uses

| `utc_offset` given | Recorded in the day files | Server | Outcome |
| --- | --- | --- | --- |
| absent | `+08:00` | `+01:00` | archives at `+08:00` |
| absent | no day file | `+01:00` | archives at `+01:00` |
| `+08:00` | `+08:00` | `+01:00` | archives at `+08:00` |
| `+05:30` | no day file | `+01:00` | archives at `+05:30` |
| `+01:00` | `+08:00` | `+01:00` | refused, naming `utc_offset`, `+01:00` and `+08:00` |

##### Example: a since_date range continued in winter

- **GIVEN** a call with `since_date` `2026-10-20` and no `utc_offset` while the server is at `+02:00`, stopped by the page limit after writing down to `1792503600.000100`
- **WHEN** the same call is made while the server is at `+01:00`
- **THEN** the history is requested with `oldest` `1792447200` (midnight at `+02:00`) and `latest` `1792503600.000100`, so the range continues

#### Scenario: Day files whose offset cannot be used

- **WHEN** the tool is called without `utc_offset` and the existing day files do not all record one same readable offset
- **THEN** the result has `isError: true`, names the day file, Slack is not called, and no file is written

##### Example: day files refused without utc_offset

| Day files | Refused naming |
| --- | --- |
| `2026-10-20.md` without `utc_offset` | `2026-10-20.md`, no readable `utc_offset` |
| `2026-10-20.md` at `+02:00`, `2026-10-21.md` without `utc_offset` | `2026-10-21.md`, no readable `utc_offset` |
| `2026-10-20.md` at `+02:00`, `2026-10-30.md` at `+01:00` | both files and both offsets |

#### Scenario: Output directory inside a .claude directory

- **WHEN** the tool is called with an `output_dir` that is, is inside or leads into a directory named `.claude`
- **THEN** the result has `isError: true`, the message names `output_dir` and `.claude`, Slack is not called, and nothing is created

##### Example: which output directories are refused

| `output_dir` under a scratch directory | Outcome |
| --- | --- |
| `project/.claude` | refused |
| `project/.claude/rules/slack` | refused |
| `project/.Claude/slack` | refused |
| `link/slack`, where `link` is a symbolic link to `project/.claude/rules` | refused |
| `project/.claude-archive/slack` | archived |
| `project/claude/slack` | archived |

#### Scenario: Output directory inside a git work tree

- **WHEN** the tool is called with an `output_dir` inside a git work tree
- **THEN** the day files are written, and the result has a `warning` that names the work tree

##### Example: which archives get a warning

| Under a scratch directory | `output_dir` | `warning` |
| --- | --- | --- |
| `project/.git` is a directory | `project/notes/slack` | names `project` |
| `project/.git` is a file, as in a linked work tree | `project/notes/slack` | names `project` |
| `project/.git` is a directory, `link` is a symbolic link to `project/notes` | `link/slack` | names `project` |
| there is no `.git` | `project/notes/slack` | absent |
