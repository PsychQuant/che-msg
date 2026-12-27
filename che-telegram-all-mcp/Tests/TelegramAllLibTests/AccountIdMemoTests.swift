import XCTest
@testable import TelegramAllLib

/// Capability telegram-chat-cache (PsychQuant/che-msg#100): TDLib is asked once per client which account it
/// is logged in to.
final class AccountIdMemoTests: XCTestCase {
    private actor Source {
        private(set) var calls = 0
        private var answers: [Int64?]
        init(_ answers: [Int64?]) { self.answers = answers }
        func next() -> Int64? {
            calls += 1
            return answers.isEmpty ? nil : answers.removeFirst()
        }
    }

    func testAKnownAccountIsAskedForOnce() async {
        let source = Source([1_234_567]), memo = AccountIdMemo()
        for _ in 0..<2 {
            let id = await memo.value { await source.next() }
            XCTAssertEqual(id, 1_234_567)
        }
        let calls = await source.calls
        XCTAssertEqual(calls, 1)
    }

    func testAFailureIsNotRemembered() async {
        let source = Source([nil, 1_234_567]), memo = AccountIdMemo()
        let first = await memo.value { await source.next() }
        let second = await memo.value { await source.next() }
        XCTAssertNil(first)
        XCTAssertEqual(second, 1_234_567)
    }

    func testCallsAtTheSameTimeShareOneRequest() async {
        let source = Source([1_234_567]), memo = AccountIdMemo()
        let ids = await withTaskGroup(of: Int64?.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    await memo.value {
                        try? await Task.sleep(nanoseconds: 50_000_000)
                        return await source.next()
                    }
                }
            }
            return await group.reduce(into: [Int64?]()) { $0.append($1) }
        }
        XCTAssertEqual(ids, Array(repeating: 1_234_567, count: 8))
        let calls = await source.calls
        XCTAssertEqual(calls, 1)
    }
}
