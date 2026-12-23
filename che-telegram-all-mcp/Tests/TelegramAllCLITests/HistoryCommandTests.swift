import XCTest
import TelegramAllLib
@testable import telegram_all

/// `telegram-all history --dump-markdown` looks at the path before anything else (PsychQuant/che-msg#157): a
/// user who is logged out, or has no API credentials set, is told about a path that is refused either way.
final class HistoryCommandTests: XCTestCase {
    private static let credentials = ["TELEGRAM_API_ID", "TELEGRAM_API_HASH"]

    /// Without credentials the command stops before it takes the TDLib lock or opens TDLib, whatever the
    /// order of its checks: this test never reaches a real session.
    override func setUp() {
        for name in Self.credentials {
            guard let value = ProcessInfo.processInfo.environment[name] else { continue }
            unsetenv(name)
            addTeardownBlock { setenv(name, value, 1) }
        }
    }

    private func historyError(_ arguments: [String]) async throws -> String {
        var command = try TelegramAll.History.parse(["42"] + arguments)
        do {
            try await command.run()
        } catch { return TelegramAll.message(for: error) }
        return "no error"
    }

    // spectra-scenario: telegram-history-export / Dump from the command line inside a .claude directory / the path is checked before the credentials and the login
    func testARefusedDumpPathIsReportedBeforeMissingCredentials() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory.appendingPathComponent(".claude"),
                                                withIntermediateDirectories: true)

        for (name, words) in [(".claude/x.md", "inside a .claude directory"), ("CLAUDE.md", "load as instructions"),
                              ("missing/x.md", "not writable")] {
            let error = try await historyError(["--dump-markdown", directory.appendingPathComponent(name).path])
            XCTAssertTrue(error.contains(words), "\(name): \(error)")
        }
        for arguments in [["--dump-markdown", directory.appendingPathComponent("x.md").path], []] {
            let error = try await historyError(arguments)
            XCTAssertTrue(error.contains("TELEGRAM_API_ID"), "\(arguments): \(error)")
        }
    }
}
