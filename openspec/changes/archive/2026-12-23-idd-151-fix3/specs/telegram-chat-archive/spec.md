## MODIFIED Requirements

### Requirement: Media download into the archive

On the TDLib path, for each archived message whose type carries a file, the tool SHALL ensure the directory `<output_dir>/<chat_id>/media/<message_id>/` holds the file: when the directory already holds a regular file it SHALL do nothing; otherwise it SHALL download the file through TDLib, wait for the download to finish, and copy it into that directory. The file name SHALL be `photo.jpg` for photos, the original file name for files that have one (with path separators removed and a leading dot stripped), and otherwise the message type followed by the extension of TDLib's downloaded file. When `max_media_bytes` is given and the file's size exceeds it, the tool SHALL not download it and SHALL list it in `media_skipped`. A failed download SHALL add the message id to `media_failed_ids`, SHALL NOT fail the call, and SHALL NOT change `bookmark_safe`. The original file name SHALL be filtered by Unicode scalar (removing `/`, `\`, control and format characters — Unicode categories Cc and Cf, which include the bidirectional formatting characters such as U+202E, U+2066 and U+061C — and line and paragraph separators) and, like any saved name, kept within 255 bytes, preserving a short extension. When the name left after these rules is `CLAUDE.md`, `CLAUDE.local.md`, `AGENTS.md` or `GEMINI.md`, compared as in "A dump is not written to an agent instruction file" of the `telegram-history-export` capability, the file SHALL be saved with an underscore in front of that name, because AI agents load a file with such a name as instructions when they read its directory; the four names are a closed list, and no other name is changed. A symbolic link in the media directory SHALL NOT count as a downloaded file; replacing it SHALL remove only the link. A download SHALL be copied through a hidden temporary file that is removed when saving fails. Before the temporary file is renamed into place, the tool SHALL give it the macOS quarantine attribute (`com.apple.quarantine`, set through Foundation's quarantine properties with the type `LSQuarantineTypeInstantMessageAttachment`), so that the file is treated as received from someone else when it is opened from Finder; when the attribute cannot be set, the file SHALL NOT be saved and the download SHALL count as failed. A file already in the media directory SHALL be left as it is, so files saved before this rule have no quarantine attribute, and a file an earlier version saved under one of the four names keeps it: whatever its name, it counts as the message's file, is not downloaded again, and is what the day file's link to the directory leads to. Media directories SHALL be accessible by the owner only (0700) and media files SHALL be readable and writable by the owner only (0600).

#### Scenario: Photo downloaded once

- **WHEN** archived message 5243904 is a photo and `777/media/5243904/` does not exist
- **THEN** the file `777/media/5243904/photo.jpg` exists after the call and `media_downloaded` counts it; a second call with the same messages downloads nothing

#### Scenario: File over the size cap

- **WHEN** `max_media_bytes` is 10000000 and archived message 7000 is a 52000000-byte video
- **THEN** no file is saved for 7000 and `media_skipped` contains `{"message_id":7000,"size":52000000}`

#### Scenario: Download failure does not stop archiving

- **WHEN** the download for message 7100 fails while the other messages archive normally
- **THEN** `media_failed_ids` is `[7100]`, the day files hold every message, and `bookmark_safe` is decided as if no media existed

#### Scenario: Saved media is quarantined

- **WHEN** archived message 7000 is a document named `report.pdf` and `777/media/7000/` does not exist
- **THEN** `777/media/7000/report.pdf` exists after the call and has the `com.apple.quarantine` attribute

#### Scenario: Bidirectional formatting characters in a file name

- **WHEN** archived message 7000 is a document whose original name is `invoice` U+202E `fdp.exe`
- **THEN** the saved file is `777/media/7000/invoicefdp.exe`

#### Scenario: Media named like an agent instruction file

- **WHEN** archived message 7000 is a document whose original name is one that AI agents load as instructions
- **THEN** the file is saved in `777/media/7000/` under that name with an underscore in front, and the day file's link `media/7000/` leads to it

##### Example: saved names

| Original name | Saved as |
| --- | --- |
| `CLAUDE.md` | `_CLAUDE.md` |
| `CLAUDE.local.md` | `_CLAUDE.local.md` |
| `AGENTS.md` | `_AGENTS.md` |
| `GEMINI.md` | `_GEMINI.md` |
| `claude.MD` | `_claude.MD` |
| `AGENT` U+017F `.md` | `_AGENT` U+017F `.md` |
| `.CLAUDE.md` | `_CLAUDE.md` |
| `CLAUDE` U+200D `.md` | `_CLAUDE.md` |
| `/AGENTS.md` | `_AGENTS.md` |
| `_CLAUDE.md` | `_CLAUDE.md` |
| `CLAUDE.md.pdf` | `CLAUDE.md.pdf` |
| `README.md` | `README.md` |

##### Example: a new download

- **GIVEN** message 7000 of chat 777, a document named `CLAUDE.md`, and no `777/media/7000/`
- **WHEN** the chat is archived twice, and then `download_message_media` is called for the message
- **THEN** the file is downloaded once, `777/media/7000/` holds only `_CLAUDE.md`, and the last result's `path` ends in `_CLAUDE.md`

##### Example: an earlier archive

- **GIVEN** the same message, and `777/media/7000/CLAUDE.md` saved by an earlier version
- **WHEN** the chat is archived twice with `retry_media_message_ids` `[7000]`, and then `download_message_media` is called for the message
- **THEN** nothing is downloaded, `777/media/7000/` holds only `CLAUDE.md` with its content unchanged, `media_retried_ids` is `[7000]`, and the last result's `path` ends in `/CLAUDE.md`
