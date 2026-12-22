# release-status Specification

## Purpose

Defines how a maintainer finds out that a release build made on this Mac has not been published as a GitHub release.

## Requirements

### Requirement: Builds without a release are listed on request

`make release-status` SHALL compare the release builds of one checkout with the GitHub releases of `PsychQuant/che-msg`. A release build is a directory `.build/dist/v<x.y.z>/`; `.build/dist/v<x.y.z>-sign-only/`, `.build/dist/v<x.y.z>-unsigned/` and every other name SHALL be left out. The command SHALL look only at the checkout it runs in, or at the one given with `--root DIR`, and SHALL name that directory, because a build made in another clone is not visible here.

When there is no release build, the command SHALL print one line saying so and exit 0 without asking GitHub. Otherwise it SHALL ask GitHub once and print one line per version, in version order. A version SHALL count as released only when a release with its tag exists and is not a draft; a prerelease counts. For a version that is not released the line SHALL give the time the directory was last changed and its path, and the output SHALL point to `RELEASING.md`. The command SHALL exit 1 when at least one version is not released and 0 when all are.

The command SHALL only read: it SHALL NOT create, change or delete a release, a tag, a branch or a file.

#### Scenario: Nothing was built here

- **WHEN** the checkout has no directory `.build/dist/v<x.y.z>/`
- **THEN** the command prints one line `no built version in this checkout (<directory>)`, does not run `gh`, and exits 0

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

#### Scenario: A newer version is already released

- **WHEN** a built version is not released and a version with a higher number is
- **THEN** the version is still listed as not released, and the output adds that the newer one is released and that the directory can be deleted if the version is not meant to be released

##### Example: numeric order

| Built | GitHub's releases | Added |
| ----- | ----------------- | ----- |
| `v0.9.1` | `v0.10.0`, `v0.9.0` | `The newer v0.10.0 is released` |
| `v0.11.0` | `v0.12.0` as a draft, `v0.10.0` | nothing |

---
### Requirement: An unanswered question is not an answer

When there is at least one release build and GitHub's releases cannot be read, the command SHALL say that it cannot tell, name the versions and the reason, and exit 2. It SHALL NOT say that nothing was built, that a version is released, or that it is not.

#### Scenario: GitHub cannot be asked

- **WHEN** `gh` is not installed, ends with an error (not logged in, offline), or prints anything but lists of releases that each have a text `tag_name` and a true or false `draft`
- **THEN** the command prints `cannot tell` with the reason and exits 2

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
