## MODIFIED Requirements

### Requirement: A dump is not written inside a .claude directory

`dump_chat_to_markdown` SHALL refuse an `output_path` when any of its components is `.claude`, compared without regard to letter case, in the path as given or in the path its existing part leads to with symbolic links resolved; no other directory name is refused. A path that names an item by inode, `/.vol/<device>/<inode>`, SHALL be judged by the path of the item it names, in this check, in the check for agent instruction files and in the check of the root. The refusal SHALL apply in TDLib mode and in the local-cache reader alike, and whether or not `CHE_TELEGRAM_ALL_EXPORT_ROOT` is set. When the root is set, its own checks SHALL come first. The refusal SHALL come before any TDLib call or local-cache read for the dump, and SHALL NOT write, change or create any file. The error SHALL say that the path is inside, or leads into, a `.claude` directory, that Claude Code loads `.md` files there as instructions, and that nothing was written, before it quotes the path. The `telegram-all history --dump-markdown` CLI flag SHALL refuse the same paths, reading a relative path from the current directory, and SHALL check the path before it reads the API credentials, takes the TDLib lock or waits for the login.

#### Scenario: Dump path inside a .claude directory

- **WHEN** `dump_chat_to_markdown` is called with an `output_path` that is inside or leads into a directory named `.claude`
- **THEN** the result has `isError: true` and names the `.claude` directory and the reason, no message is read, and nothing is written

##### Example: which dump paths are refused

Paths under a scratch directory in which every parent directory exists, `link` is a symbolic link to `project/.claude/rules`, and `project/.claude/rules/kept.md` is an existing file. The outcome is the same in TDLib mode and from the local cache, and with `CHE_TELEGRAM_ALL_EXPORT_ROOT` unset or set to the scratch directory:

| `output_path` | Outcome |
| --- | --- |
| `project/.claude/x.md` | refused |
| `project/.claude/rules/x.md` | refused |
| `project/.claude/rules/kept.md` | refused, the file is unchanged |
| `other/.Claude/rules/x.md` | refused |
| `link/x.md` | refused |
| `project/x.md` | not refused |
| `project/.claude-notes/x.md` | not refused |
| `project/claude/x.md` | not refused |

#### Scenario: Dump path that names a directory by its inode

- **WHEN** the dump path goes through `/.vol/<device>/<inode>`
- **THEN** it is refused or accepted as the path of the item with that inode would be

##### Example: which inode paths are refused

Under a scratch directory, `project/link` is a symbolic link to `project/.claude/rules`, `project/chat.md` one to `project/AGENTS.md`, and `inode(d)` stands for `/.vol/<device>/<inode>` of the directory `d`:

| Dump path | `CHE_TELEGRAM_ALL_EXPORT_ROOT` | Outcome |
| --- | --- | --- |
| `inode(project/.claude/rules)/x.md` | unset | refused, names the `.claude` directory |
| `inode(project)/link/x.md` | unset | refused, names the `.claude` directory |
| `/.nofollow` + `inode(project/.claude/rules)/x.md` | unset | refused, names the `.claude` directory |
| `inode(project)/chat.md` | unset | refused as an agent instruction file |
| `inode(project)/x.md` | unset, or `project` | not refused |
| `inode(outside)/x.md` | `project` | refused as outside the root |

#### Scenario: Dump from the command line inside a .claude directory

- **WHEN** `telegram-all history --dump-markdown` is given a path that is inside a directory named `.claude`
- **THEN** the command fails with the same error and writes no file

##### Example: a relative path

- **GIVEN** a directory `project/.claude/rules`
- **WHEN** the dump path is `x.md` and the current directory is `project/.claude/rules`, and then `project`
- **THEN** the path is refused in the first and accepted in the second

##### Example: the path is checked before the credentials and the login

`TELEGRAM_API_ID` and `TELEGRAM_API_HASH` are not set; the paths are under a scratch directory that holds `.claude/`:

| `--dump-markdown` | Error |
| --- | --- |
| `.claude/x.md` | the `.claude` directory |
| `CLAUDE.md` | a file AI agents load as instructions |
| `missing/x.md`, where `missing` does not exist | the path is not writable |
| `x.md`, or no `--dump-markdown` | the credentials are not set |
