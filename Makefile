# Release tooling for the che-telegram binaries (PsychQuant/che-msg#40).
# Run from the repository root; RELEASING.md walks through a release.

.PHONY: help check-build-versions check-pins check-versions check-sha256 release-signed release-status sign-check test-release
.DEFAULT_GOAL := help

help:
	@echo "make check-build-versions  before the build: the binary's places agree, tag vX unused"
	@echo "make check-pins      every place that pins the binary or plugin version agrees"
	@echo "make check-versions  the same, and tag vX is still unused (locally and on origin)"
	@echo "make sign-check      full build, signed, not notarized (.build/dist/vX-sign-only/)"
	@echo "make release-signed  the release build: signed and notarized (.build/dist/vX/)"
	@echo "make check-sha256    after the release build: the three wrappers pin the build's sha256"
	@echo "make release-status  which builds in .build/dist/ have no GitHub release yet (only reads)"
	@echo "make test-release    the release-tooling tests (fake tools; nothing is signed)"

# Before the build: the binary's places agree and tag vX is unused. The plugins
# are bumped to vX and pinned after the build (PsychQuant/che-msg#50, #107).
check-build-versions:
	./scripts/release/check-versions.sh --before-build

# Consistency only; passes on a tree whose version is already released.
check-pins:
	./scripts/release/check-versions.sh --no-tag-check

# Every place that pins the binary or plugin version agrees, and tag vX is unused.
check-versions:
	./scripts/release/check-versions.sh

# After the release build: the three wrappers' SHA256_PIN_VERSION / SHA256_PIN are
# set and equal .build/dist/vX/<Binary>.sha256 (PsychQuant/che-msg#50). No tag
# check: it also runs after the release is created.
check-sha256:
	./scripts/release/check-versions.sh --no-tag-check --require-sha256

# Builds in .build/dist/vX/ with no published GitHub release: a release that
# stopped after the build (PsychQuant/che-msg#135). Asks GitHub; changes nothing.
# make ends with 2 both when a version waits and when the script cannot tell; the
# output says which, and the script run directly exits 1 and 2.
release-status:
	@./scripts/release/release-status.sh

# The release build: universal, signed, notarized, packed, with .sha256 files,
# in .build/dist/vX/. Refuses to start unless signing and notarizing are set up
# and every tracked file is committed.
release-signed:
	@: $${DEVELOPER_ID:?DEVELOPER_ID not set. See RELEASING.md.}
	@: $${NOTARY_PROFILE:?NOTARY_PROFILE not set. See RELEASING.md.}
	REQUIRE_CODESIGN=1 ./scripts/release/build-release.sh

# The same build, signed but not notarized, in .build/dist/vX-sign-only/.
# Nothing is submitted to Apple; codesign still fetches a secure timestamp
# from Apple's timestamp service, so this needs the network.
sign-check:
	@: $${DEVELOPER_ID:?DEVELOPER_ID not set. See RELEASING.md.}
	REQUIRE_CODESIGN=1 ./scripts/release/build-release.sh --sign-only

test-release:
	bash tests/release/test-check-versions.sh
	bash tests/release/test-release-preflight.sh
	bash tests/release/test-release-status.sh
	bash tests/release/test-build-release.sh
