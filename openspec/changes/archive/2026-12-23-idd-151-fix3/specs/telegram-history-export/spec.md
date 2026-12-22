## ADDED Requirements

### Requirement: A dump is not written to an agent instruction file

`dump_chat_to_markdown` SHALL refuse an `output_path` whose final component is `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `GEMINI.md`, compared by Unicode case folding, so without regard to letter case, in the path as given or in the path its existing part leads to with symbolic links resolved. The four names are a closed list: no other file name is refused by this rule. The refusal SHALL apply in every directory, in TDLib mode and in the local-cache reader alike, and whether or not `CHE_TELEGRAM_ALL_EXPORT_ROOT` is set, after the checks of the root and of `.claude` directories. It SHALL come before any TDLib call or local-cache read for the dump, and SHALL NOT write, change or create any file. The error SHALL name the four file names, say that AI agents load them as instructions, and say that nothing was written, before it quotes the path. The `telegram-all history --dump-markdown` CLI flag SHALL refuse the same paths, reading a relative path from the current directory.

#### Scenario: Dump path names an agent instruction file

- **WHEN** `dump_chat_to_markdown` is called with an `output_path` whose file name is one of the four, or that is a symbolic link to such a file
- **THEN** the result has `isError: true` and names the reason, no message is read, and nothing is written

##### Example: which file names are refused

Paths under a scratch directory in which every parent directory exists, `kept/CLAUDE.md` is an existing file, `project/chat.md` is a symbolic link to it, and `notes/CLAUDE.md` is a directory. The outcome is the same in TDLib mode and from the local cache, and with `CHE_TELEGRAM_ALL_EXPORT_ROOT` unset or set to the scratch directory:

| `output_path` | Outcome |
| --- | --- |
| `project/CLAUDE.md` | refused |
| `project/CLAUDE.local.md` | refused |
| `project/AGENTS.md` | refused |
| `project/GEMINI.md` | refused |
| `project/claude.md` | refused |
| `project/Agents.md` | refused |
| `project/AGENT` U+017F `.md` | refused |
| `kept/CLAUDE.md` | refused, the file is unchanged |
| `project/chat.md` | refused, the link and its target are unchanged |
| `project/_CLAUDE.md` | not refused |
| `project/CLAUDE-notes.md` | not refused |
| `project/SKILL.md` | not refused |
| `notes/CLAUDE.md/x.md` | not refused |

#### Scenario: Dump from the command line to an agent instruction file

- **WHEN** `telegram-all history --dump-markdown` is given a path whose file name is one of the four
- **THEN** the command fails with the same error and writes no file

##### Example: bare and relative names

- **WHEN** the dump path is `CLAUDE.md`, `./agents.md` or `CLAUDE.md/`
- **THEN** it is refused
