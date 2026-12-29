## MODIFIED Requirements

### Requirement: Paths are checked before anything is sent

Before any upload, every entry of `paths` SHALL be checked. An entry SHALL be accepted only when it is an absolute path that, with every symlink resolved, names an existing regular file that is none of the protected locations below. The protected locations are three closed lists; nothing is added to them by similarity.

- Protected directories: the server's data directory (`~/Library/Application Support/che-telegram-all-mcp`, which holds the TDLib database), `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/.docker`, `~/Library/Keychains`, `~/.config`, `~/.config/gh` (on its own as well, since it can be a link to a place outside `~/.config`), `~/Library/Cookies`, `~/Library/Safari`, `~/Library/Application Support/Google/Chrome`, `~/Library/Application Support/Firefox`, `~/Library/Containers/com.apple.Safari`, `~/Library/Application Support/BraveSoftware`, `~/Library/Application Support/Microsoft Edge`, `~/Library/Application Support/Arc`, `~/Library/Application Support/Chromium`, `~/Library/Application Support/Vivaldi`, `~/Library/Application Support/com.operasoftware.Opera`, and the directory named by `GH_CONFIG_DIR` when that variable is set and not empty. An entry is in a protected directory when its resolved path is that directory or lies inside it, compared component by component and without regard to letter case, with each directory's own symlinks resolved when it exists, or when the entry or one of its ancestor directories has the same device and inode as an existing protected directory (which covers the same directory reached through an APFS firmlink such as `/System/Volumes/Data`).
- Protected files: `~/.netrc`, `~/.git-credentials`, `~/.npmrc`, `~/.pypirc`. An entry is a protected file when its resolved path equals one of them, compared as above, or when it has the same device and inode as an existing one.
- Protected file names: a file whose name is `.env` or begins with `.env.`, compared by Unicode scalar and without regard to letter case, wherever it is, when either the name in the given path or the name after resolving symlinks matches.

When any entry is not accepted, the call SHALL fail with an error naming that entry and the reason (`not absolute`, `not found`, `not a regular file`, `in a protected directory`, or `protected file` for a protected file or file name), and no file of the call SHALL be sent.

When the call is handed to the sync process, as the `telegram-tdlib-lifecycle` capability defines, the server SHALL check the entries before it hands the call over, and the sync process SHALL check the same entries, as they were given, again before it sends anything. The sync process does not have the environment of the session, so with every such call the server SHALL send the directory `GH_CONFIG_DIR` names, made absolute and with its symlinks resolved, or an empty list, in a field of its own. The sync process SHALL add these directories to its own protected directories for that call only; they can forbid a file and never allow one. A call without the field SHALL be refused. A program that uses the socket itself can leave the directory out; this rule does not cover it.

#### Scenario: A file inside a protected directory refuses the whole call

- **WHEN** `send_document` is called with two paths and the second resolves inside `~/.ssh`
- **THEN** the call SHALL fail naming the second path with reason `in a protected directory`, and neither file SHALL be sent

##### Example: A path under the ssh directory is refused

- **GIVEN** a home directory containing `.ssh/id_ed25519` and `notes.txt`
- **WHEN** paths `[<home>/notes.txt, <home>/.ssh/id_ed25519]` are checked
- **THEN** the check fails for `<home>/.ssh/id_ed25519` with reason `in a protected directory`

##### Example: A symlink into the server data directory is refused

- **GIVEN** `<home>/Desktop/db` is a symlink to `<home>/Library/Application Support/che-telegram-all-mcp/tdlib/td.binlog`
- **WHEN** path `<home>/Desktop/db` is checked
- **THEN** the check fails with reason `in a protected directory`

##### Example: Letter case does not get past the list

- **GIVEN** a file at `<home>/.SSH/key` on a case-insensitive volume
- **WHEN** path `<home>/.SSH/key` is checked
- **THEN** the check fails with reason `in a protected directory`

##### Example: Non-file entries are refused

| Entry | Reason |
| ----- | ------ |
| `relative/file.txt` | `not absolute` |
| `<tmp>/missing.txt` | `not found` |
| `<tmp>` (a directory) | `not a regular file` |

##### Example: Browser data directories are refused

| Entry | Reason |
| ----- | ------ |
| `<home>/Library/Cookies/Cookies.binarycookies` | `in a protected directory` |
| `<home>/Library/Safari/History.db` | `in a protected directory` |
| `<home>/Library/Application Support/Google/Chrome/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Firefox/Profiles/a.default/cookies.sqlite` | `in a protected directory` |

##### Example: Safari's container and the other listed browsers are refused

| Entry | Reason |
| ----- | ------ |
| `<home>/Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies` | `in a protected directory` |
| `<home>/Library/Application Support/BraveSoftware/Brave-Browser/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Microsoft Edge/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Arc/User Data/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Chromium/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/Vivaldi/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Application Support/com.operasoftware.Opera/Default/Cookies` | `in a protected directory` |
| `<home>/Library/Containers/com.example.notes/Data/notes.txt` | accepted |
| `<home>/Library/Application Support/Arcade/notes.txt` | accepted |

##### Example: Any tool's settings under the config directory are refused

| Entry | Reason |
| ----- | ------ |
| `<home>/.config/gh/hosts.yml` | `in a protected directory` |
| `<home>/.config/other-tool/settings.json` | `in a protected directory` |

#### Scenario: A credential file or env file refuses the whole call

- **WHEN** `send_document` is called with a report and `~/.netrc`
- **THEN** the call SHALL fail naming `~/.netrc` with reason `protected file`, and neither file SHALL be sent

##### Example: A credential file in the home directory is refused

| Entry | Reason |
| ----- | ------ |
| `<home>/.netrc` | `protected file` |
| `<home>/.git-credentials` | `protected file` |
| `<home>/.npmrc` | `protected file` |
| `<home>/.pypirc` | `protected file` |
| `<home>/Desktop/netrc-copy` (a symlink to `<home>/.netrc`) | `protected file` |
| `<home>/projects/.npmrc` | accepted |

##### Example: An env file anywhere is refused

| Entry | Reason |
| ----- | ------ |
| `<tmp>/project/.env` | `protected file` |
| `<tmp>/project/.env.local` | `protected file` |
| `<tmp>/project/.ENV` | `protected file` |
| `<tmp>/project/.env.` followed by the combining mark U+0301 and `x` | `protected file` |
| `<tmp>/link.txt` (a symlink to `<tmp>/project/.env`) | `protected file` |
| `<tmp>/.env` (a symlink to `<tmp>/project/notes.txt`) | `protected file` |
| `<tmp>/project/.environment` | accepted |
| `<tmp>/project/env.txt` | accepted |

#### Scenario: Files of a call that is handed over

- **WHEN** `send_document` is called while the sync process holds TDLib
- **THEN** the files are checked by the server and again by the sync process

##### Example: refused by the server and by the sync process

| The entry `report.txt` | Result |
| --- | --- |
| does not exist | the error `not found` from the server; the sync process is not asked |
| is a link to an accepted file for the server, and then a link into the directory that `GH_CONFIG_DIR` names for the server and not for the sync process | the error `in a protected directory` from the sync process, and nothing is sent |
