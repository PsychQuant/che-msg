import XCTest
@testable import TelegramAllLib

/// Capability telegram-chat-cache (PsychQuant/che-msg#100): which fetched messages `since_last_read`
/// returns, and when the last-read mark may move.
final class LastReadWindowTests: XCTestCase {
    private typealias Row = (mark: Int64?, fetched: [Int64], source: LastReadWindow.Source,
                             returned: [Int64], after: Int64?, held: LastReadWindow.Held?)

    // spectra-scenario: telegram-chat-cache / Answered from the local cache / mark transitions with a cap of 3
    func testMarkTransitions() {
        let page: [Int64] = [105, 104, 103, 102]
        let synced = LastReadWindow.Source.tdlib(synced: true), behind = LastReadWindow.Source.tdlib(synced: false)
        let table: [Row] = [
            (nil, page, synced, [105, 104, 103], 105, nil),
            (103, page, synced, [105, 104], 105, nil),
            (102, page, synced, [105, 104, 103], 105, nil),
            (105, page, synced, [], 105, nil),
            (101, page, synced, [105, 104, 103], 101, .incomplete),
            (101, [105, 104], synced, [105, 104], 105, nil),
            (103, page, behind, [105, 104], 103, .notSynced),
            (103, page, .localCache, [105, 104], 103, .localCache),
            (101, page, .localCache, [105, 104, 103], 101, .incomplete),
            (nil, [], synced, [], nil, nil),
            // Nothing newer was read, but it can be missing.
            (103, [103, 102], behind, [], 103, .notSynced),
            (103, [103, 102], .localCache, [], 103, .localCache),
        ]
        for row in table {
            let window = LastReadWindow(fetched: row.fetched, mark: row.mark, cap: 3)
            XCTAssertEqual(window.returned, row.returned, "\(row)")
            let outcome = window.outcome(answeredBy: row.source)
            XCTAssertEqual(outcome.mark, row.after, "\(row)")
            XCTAssertEqual(outcome.held, row.held, "\(row)")
        }
    }

    func testOneMessageMoreThanTheCapIsAskedForUpToWhatOneCallReads() {
        XCTAssertEqual(LastReadWindow.fetchLimit(cap: 3), 4)
        XCTAssertEqual(LastReadWindow.fetchLimit(cap: 9_999), 10_000)
        XCTAssertEqual(LastReadWindow.fetchLimit(cap: 10_000), 10_000)
    }

    /// At the largest cap there is no extra message, so a full page of new messages does not prove that
    /// nothing was left out, while one that holds the mark does.
    func testAtTheLargestCapAFullPageOfNewMessagesHoldsTheMark() {
        let page = (1...10_000).reversed().map { Int64($0) + 100 }
        let full = LastReadWindow(fetched: page, mark: 50, cap: 10_000)
        XCTAssertEqual(full.returned.count, 10_000)
        XCTAssertEqual(full.outcome(answeredBy: .tdlib(synced: true)).held, .incomplete)
        let reached = LastReadWindow(fetched: page, mark: 101, cap: 10_000)
        XCTAssertEqual(reached.returned.count, 9_999)
        XCTAssertEqual(reached.outcome(answeredBy: .tdlib(synced: true)).mark, 10_100)
    }

    /// What every message after it is among the returned ones: the next older message fetched, or the one
    /// just before the oldest returned when there is none.
    func testWhereTheReturnedMessagesBegin() {
        XCTAssertEqual(LastReadWindow(fetched: [105, 104, 103, 102], mark: nil, cap: 3).coveredAfter, 102)
        XCTAssertEqual(LastReadWindow(fetched: [105, 104, 103, 102], mark: 103, cap: 3).coveredAfter, 103)
        XCTAssertEqual(LastReadWindow(fetched: [105, 104], mark: 101, cap: 3).coveredAfter, .min, "the whole chat")
        let page = (1...10_000).reversed().map { Int64($0) + 100 }
        XCTAssertEqual(LastReadWindow(fetched: page, mark: 50, cap: 10_000).coveredAfter, 100)
    }

    /// The caller's own choice to leave a gap behind; every other reason still holds the mark.
    func testAGapIsAcceptedOnlyWhenAskedFor() {
        let window = LastReadWindow(fetched: [105, 104, 103, 102], mark: 101, cap: 3)
        XCTAssertEqual(window.outcome(answeredBy: .tdlib(synced: true), allowGap: true).mark, 105)
        XCTAssertEqual(window.outcome(answeredBy: .tdlib(synced: false), allowGap: true).held, .notSynced)
        XCTAssertEqual(window.outcome(answeredBy: .localCache, allowGap: true).held, .localCache)
    }

    func testTheReasonsAreThoseOfTheArchiveBookmark() {
        XCTAssertEqual([LastReadWindow.Held.incomplete, .localCache, .notSynced].map(\.rawValue),
                       ["incomplete", "local-cache", "not-synced"])
    }
}
