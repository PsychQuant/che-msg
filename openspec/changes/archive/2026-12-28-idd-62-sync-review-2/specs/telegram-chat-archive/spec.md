## MODIFIED Requirements

### Requirement: A cancelled archive writes no further file

When the task that runs an archive is cancelled, as the sync process does before it gives up TDLib, the archive SHALL write no further day file and save no further media file, and SHALL end with an error instead of a manifest. This includes a file whose content is already prepared under a temporary name: it SHALL be removed instead of being given its name. Files it has written stay, each complete.

#### Scenario: An archive that is cancelled

- **WHEN** an archive is cancelled while it waits for TDLib, and TDLib answers all the same
- **THEN** what TDLib answered is not written

##### Example: cancelled before a day file and before a media file

| Cancelled while it waits for | Day files | Media files | Result |
| --- | --- | --- | --- |
| the first page, which has a photo | none | none | an error |
| the photo of that page | the one of that day | none | an error |

##### Example: cancelled while a file is prepared

| Cancelled | Afterwards |
| --- | --- |
| after the media file was copied under a temporary name | no media file and no temporary file |
| while a new day file is prepared | no day file and no temporary file |
| while a day file that exists is written again | the day file as it was, and no temporary file |
