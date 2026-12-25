import Foundation
import Testing
@testable import SlackWebLib

/// #176: the pacing warning is written with `try? write(contentsOf:)`. `write(_:)`
/// raises an Objective-C exception (a trap on Linux) when standard error cannot be
/// written, and Swift cannot catch it, so a bad `SLACK_MCP_*` value ended the process
/// that only meant to warn and go on with the default.
@Suite("Request pacing: the warning when standard error cannot be written")
struct PacingWarningStandardErrorTests {
    @Test("a warning to an unwritable standard error is lost and the process goes on")
    func unwritableStandardError() throws {
        let config = try withUnwritableStandardError {
            SlackPacingConfig.writeToStandardError("warning: lost")
            return SlackPacingConfig.fromEnvironment([SlackPacingConfig.maxConcurrencyVariable: "50"])
        }
        #expect(config == .default)
    }
}

/// Runs `body` with standard error replaced by the null device opened read-only, so a
/// write to descriptor 2 fails (EBADF), as with `2</dev/null`; then puts it back.
/// Descriptor 2 is process-wide, so this window is kept as short as the call.
/// For that moment, tests running in parallel and child processes started meanwhile also lose what they write to standard error.
func withUnwritableStandardError<T>(_ body: () throws -> T) throws -> T {
    let saved = dup(STDERR_FILENO)
    try #require(saved >= 0)
    defer { close(saved) }
    let readOnly = open("/dev/null", O_RDONLY)
    try #require(readOnly >= 0)
    try #require(dup2(readOnly, STDERR_FILENO) == STDERR_FILENO)
    close(readOnly)
    defer { dup2(saved, STDERR_FILENO) }
    return try body()
}
