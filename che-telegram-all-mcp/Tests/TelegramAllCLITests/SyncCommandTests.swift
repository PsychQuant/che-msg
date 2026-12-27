import ArgumentParser
import Darwin
import XCTest
import TelegramAllLib
@testable import telegram_all

/// `telegram-all sync run` (PsychQuant/che-msg#62). No test runs the command itself, which would open the real
/// TDLib: the parsing is looked at, and the end of the command with a fake TDLib in a private directory.
final class SyncCommandTests: XCTestCase {
    private final class FakeTDLib: SyncClient {
        let closes: Bool
        init(closes: Bool) { self.closes = closes }
        func getAuthState() -> TDLibClient.AuthState { .ready }
        func close(timeout: TimeInterval) async -> Bool { closes }
    }

    func testTheArgumentsOfSync() throws {
        XCTAssertTrue(try TelegramAll.parseAsRoot(["sync", "run"]) is TelegramAll.SyncRun)
        for (arguments, words) in [(["sync", "run", "--api-hash", "x"], "Unknown option '--api-hash'"),
                                   (["sync", "start"], "Unexpected argument 'start'")] {
            XCTAssertThrowsError(try TelegramAll.parseAsRoot(arguments), "\(arguments)") {
                XCTAssertTrue(TelegramAll.message(for: $0).contains(words), TelegramAll.message(for: $0))
            }
        }
        XCTAssertTrue(TelegramAll.helpMessage(for: TelegramAll.Sync.self).contains("run"))
        XCTAssertTrue(TelegramAll.helpMessage().contains("sync"))
    }

    /// The command ends with status 0 once SIGTERM has closed TDLib, and with status 1 when TDLib did not close.
    func testTheExitStatusSaysWhetherTDLibHasClosed() async throws {
        for closes in [true, false] {
            let cache = FileManager.default.temporaryDirectory.appendingPathComponent("sync-command-\(UUID().uuidString)")
            addTeardownBlock { try? FileManager.default.removeItem(at: cache) }
            do {
                try await TelegramAll.SyncRun.untilTerminated {
                    SyncProcess(lock: TDLibProcessLock(cacheDirectory: cache, log: { _ in }), tdlib: (version: "1.8.60", commit: "cb863c16"),
                                syncState: TDLibSyncState(), userVersion: { nil },
                                clock: SyncClock(sleep: { seconds in
                                    kill(getpid(), SIGTERM)
                                    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                                }),
                                log: { _ in }, open: { FakeTDLib(closes: closes) })
                }
                XCTAssertTrue(closes, "expected a failure")
            } catch {
                XCTAssertFalse(closes, "\(error)")
                XCTAssertEqual(error as? ExitCode, .failure)
            }
            XCTAssertEqual(SyncStateFile(cacheDirectory: cache).read()?.status, .stopped)
        }
    }
}
