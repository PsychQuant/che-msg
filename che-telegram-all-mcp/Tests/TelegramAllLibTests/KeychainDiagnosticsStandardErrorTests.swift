import XCTest
@testable import TelegramAllLib

/// #176: a Keychain lookup that times out, fails or cannot be read writes one
/// diagnostic line and counts as "not stored". `write(_:)` raises an Objective-C
/// exception Swift cannot catch when standard error cannot be written, which ended
/// the MCP server instead; the line is now written with `try? write(contentsOf:)`.
final class KeychainDiagnosticsStandardErrorTests: XCTestCase {
    struct SwapFailed: Error { let step: String }

    // While descriptor 2 is swapped, tests running in parallel and child processes started meanwhile also lose what they write to standard error.
    func testADiagnosticToAnUnwritableStandardErrorIsLost() throws {
        let saved = dup(STDERR_FILENO)
        guard saved >= 0 else { throw SwapFailed(step: "dup(2)") }
        defer { close(saved) }
        let readOnly = open("/dev/null", O_RDONLY)
        guard readOnly >= 0 else { throw SwapFailed(step: "open(/dev/null)") }
        let swapped = dup2(readOnly, STDERR_FILENO)
        close(readOnly)
        guard swapped == STDERR_FILENO else { throw SwapFailed(step: "dup2 onto 2") }
        // Descriptor 2 is process-wide: put it back right after the one call.
        SecurityCLICredentialSource.writeToStandardError("che-telegram-all-mcp: diagnostic lost")
        XCTAssertEqual(dup2(saved, STDERR_FILENO), STDERR_FILENO)
    }
}
