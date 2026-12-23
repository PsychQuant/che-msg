# release-status Specification

## Purpose

Defines how a maintainer finds out that a release build made on this Mac has not been published as a GitHub release.

## Requirements

### Requirement: Builds without a release are listed on request

`scripts/release/release-status.sh` SHALL compare the release builds of one checkout with the GitHub releases of `PsychQuant/che-msg`. A release build is a directory `.build/dist/v<x.y.z>/`; `.build/dist/v<x.y.z>-sign-only/`, `.build/dist/v<x.y.z>-unsigned/` and every other name SHALL be left out. The script SHALL look only at the checkout it belongs to, or at the one given with `--root DIR`, whatever `CDPATH` holds, and SHALL name that directory, because a build made in another clone is not visible here.

When there is no release build, the script SHALL print one line saying so and exit 0 without asking GitHub. Otherwise it SHALL ask GitHub once and print one line per version, in version order. A version SHALL count as released only when a release with its tag exists and is not a draft; a prerelease counts. For a version that is not released the line SHALL give the time the directory was last changed and its path, and the output SHALL point to `RELEASING.md`. The script SHALL exit 1 when at least one version is not released and 0 when all are.

`make release-status` SHALL run the script without printing the command it runs. The exit codes in this specification are the script's own: make ends with 2 whenever the script does not exit 0, so through make the output, not the exit code, tells a version that is not released from a question that was not answered.

The script SHALL only read: it SHALL NOT create, change or delete a release, a tag, a branch or a file.

#### Scenario: Nothing was built here

- **WHEN** the checkout has no directory `.build/dist/v<x.y.z>/`
- **THEN** the script prints one line `no built version in this checkout (<directory>)`, does not run `gh`, and exits 0

##### Example: directories that are not release builds

| `.build/dist/` | Output |
| -------------- | ------ |
| does not exist | the one line, exit 0 |
| is empty | the same |
| holds `v0.11.0-sign-only/`, `v0.11.0-unsigned/`, `v0.11/`, `notes/` and a file named `v0.11.0` | the same |

#### Scenario: Built versions are compared with the releases

- **WHEN** the checkout has at least one release build and GitHub answers with its releases
- **THEN** each version gets one line saying whether it is released, and the exit code is 1 if any is not

##### Example: one line per built version

| Built | GitHub's releases | Said about it | Exit |
| ----- | ----------------- | ------------- | ---- |
| `v0.10.0` | `v0.10.0`, `v0.9.0` | `v0.10.0: released` | 0 |
| `v0.11.0`, changed 2026-12-20 10:30 | `v0.10.0`, `v0.9.0` | `v0.11.0: built 2026-12-20 10:30 …, not released` | 1 |
| `v0.11.0` | `v0.11.0` as a draft, `v0.10.0` | not released, GitHub has only a draft | 1 |
| `v0.11.0` | `v0.11.0` as a prerelease | released | 0 |
| `v0.1.0` | none | not released | 1 |
| `v0.10.0` and `v0.11.0` | `v0.10.0`, `v0.9.0` | the first released, the second not; `gh` ran once | 1 |

##### Example: a relative directory with CDPATH set

- **GIVEN** `v0.11.0` is built in `repo/` and not released
- **WHEN** the script is started in `repo/` as `scripts/release/release-status.sh` with `CDPATH=.`, or next to it with `--root repo` and a `CDPATH` entry that holds another directory `repo`
- **THEN** both times it lists `v0.11.0` of this `repo/` as not released and exits 1

#### Scenario: A newer version is already released

- **WHEN** a built version is not released and a version with a higher number is
- **THEN** the version is still listed as not released, and the output adds that the newer one is released and that the directory can be deleted if the version is not meant to be released

##### Example: numeric order

| Built | GitHub's releases | Added |
| ----- | ----------------- | ----- |
| `v0.9.1` | `v0.10.0`, `v0.9.0` | `The newer v0.10.0 is released` |
| `v0.11.0` | `v0.12.0` as a draft, `v0.10.0` | nothing |

#### Scenario: The script is run through make

- **WHEN** `make release-status` is run
- **THEN** it prints what the script prints, and ends with 0 when the script does and with 2 otherwise

##### Example: exit codes through make

| Checkout | Script | make | Output |
| -------- | ------ | ---- | ------ |
| nothing built | 0 | 0 | the one line and nothing else |
| `v0.10.0` built and released | 0 | 0 | `v0.10.0: released` |
| `v0.11.0` built and not released | 1 | 2 | `not released` |
| `v0.11.0` built, `gh` fails | 2 | 2 | `cannot tell` |

---
### Requirement: An unanswered question is not an answer

When there is at least one release build and GitHub's releases cannot be read, the script SHALL say that it cannot tell, name the versions and the reason, and exit 2. When `.build` or `.build/dist` exists and cannot be read, a build can be there unseen: the script SHALL say that it cannot tell whether a version is built, name that directory, and exit 2 without asking GitHub. In both cases it SHALL NOT say that nothing was built, that a version is released, or that it is not.

#### Scenario: GitHub cannot be asked

- **WHEN** `gh` is not installed, ends with an error (not logged in, offline), or prints anything but lists of releases that each have a text `tag_name` and a true or false `draft`
- **THEN** the script prints `cannot tell` with the reason and exits 2

##### Example: answers that are not an answer

| `gh` | Result |
| ---- | ------ |
| not on PATH | cannot tell, exit 2 |
| exits 1 and prints nothing | the same |
| exits 1 after printing a list that has the version | the same |
| exits 0 and prints nothing | the same |
| exits 0 and prints an HTML page | the same |
| exits 0 and prints `{"message":"Not Found"}` | the same |
| exits 0 and prints `[{"name":"v0.10.0"}]` | the same |
| exits 0 and prints `[{"tag_name":"v0.10.0","draft":"false"}]` | the same |

#### Scenario: GitHub's answer cannot be read here

- **WHEN** at least one version is built and `python3`, which reads the answer, is not installed or does not run
- **THEN** the script gives that as the reason, not GitHub's answer, and exits 2

##### Example: python3 missing or not running

| `gh` | `python3` | Result |
| ---- | --------- | ------ |
| answers with its releases | not on PATH | cannot tell, `python3 is not installed or does not run`, exit 2 |
| answers with its releases | exits 1 | the same |

#### Scenario: The build directory cannot be read

- **WHEN** `.build` cannot be entered, or `.build/dist` cannot be entered or listed
- **THEN** the script prints `cannot tell whether a version is built` with that directory, does not run `gh`, and exits 2

##### Example: directories without permission and a broken link

| Directory | State | Result |
| --------- | ----- | ------ |
| `.build/dist` | mode 000, 111 or 444 | cannot tell, exit 2 |
| `.build` | mode 000 | the same |
| `.build` | a link to a directory that is gone | the same |
| `.build` | mode 111, with `v0.11.0` in a readable `.build/dist` | `v0.11.0` is listed as usual |

---
### Requirement: The release build says that it is not a release

When the signed and notarized build finishes, its last line SHALL say that the version is not released yet and name `make release-status`. A build with `--sign-only` or an unsigned one SHALL NOT say this, because its files are never released.

#### Scenario: The release build finishes

- **WHEN** `scripts/release/build-release.sh` has written its files
- **THEN** its last line says what the files are for

##### Example: the last line of each build mode

| Mode | Last line |
| ---- | --------- |
| signed and notarized, version X | contains `vX is not released yet` and `make release-status` |
| `--sign-only` | contains `Do not release these files.` and not `not released yet` |
