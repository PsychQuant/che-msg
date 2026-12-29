import Darwin
import XCTest
@testable import TelegramAllLib

/// SIGTERM and SIGINT end the sync process through its own end, not on the spot (PsychQuant/che-msg#62).
final class TerminationSignalsTests: XCTestCase {
    // spectra-scenario: telegram-sync-process / Signals / each signal ends the wait
    func testEachSignalCancelsTheOperation() async {
        for signal in [SIGTERM, SIGINT] {
            let ended = await TerminationSignals.cancelling { () -> String in
                kill(getpid(), signal)
                // Far longer than a signal needs; without one the test would fail here.
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                return Task.isCancelled ? "cancelled" : "slept"
            }
            XCTAssertEqual(ended, "cancelled", "signal \(signal)")
        }
    }

    func testAnOperationThatEndsByItselfIsNotCancelled() async {
        let result = await TerminationSignals.cancelling { Task.isCancelled }
        XCTAssertFalse(result)
    }
}
