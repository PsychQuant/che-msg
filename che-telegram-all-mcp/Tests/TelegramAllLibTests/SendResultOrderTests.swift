import XCTest
@testable import TelegramAllLib

/// Which result a message ends up with when updates come early, late, twice or
/// in quick succession (PsychQuant/che-msg#141, #142, #143, #144, #146).
final class SendResultOrderTests: XCTestCase {
    private func key(_ id: Int64) -> SendKey { SendKey(chatId: 42, messageId: id) }

    private func update(_ json: String, to waiter: SendResultWaiter) {
        TDLibClient.recordSendResults(in: Data(json.utf8), to: waiter)
    }

    /// Waits until `condition` holds; fails after five seconds.
    private func until(_ what: String, _ condition: () -> Bool) async {
        let start = Date()
        while !condition() {
            if Date().timeIntervalSince(start) > 5 { return XCTFail("still waiting until \(what)") }
            await Task.yield()
        }
    }

    // spectra-scenario: telegram-file-sending / The first final result stays / A deletion after a failure does not replace it
    func testADeletionAfterAFailureDoesNotReplaceIt() async {
        let failed = #"{"@type":"updateMessageSendFailed","old_message_id":107,"message":{"id":107,"chat_id":42},"error":{"@type":"error","code":400,"message":"PEER_ID_INVALID"}}"#
        let deleted = #"{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[107],"is_permanent":true,"from_cache":false}"#
        let expected = [key(107): SendOutcome.failed(code: 400, message: "PEER_ID_INVALID")]

        let early = SendResultWaiter()
        update(failed, to: early)
        update(deleted, to: early)
        let afterBoth = await early.results(for: [key(107)], timeout: .seconds(1))
        XCTAssertEqual(afterBoth, expected, "asked for after both updates")

        let waiting = SendResultWaiter()
        async let answer = waiting.results(for: [key(107)], timeout: .seconds(5))
        await until("the wait has begun") { waiting.waitingCount == 1 }
        update(failed, to: waiting)
        update(deleted, to: waiting)
        let beforeBoth = await answer
        XCTAssertEqual(beforeBoth, expected, "asked for before both updates")
    }

    // spectra-scenario: telegram-file-sending / The first final result stays / The update step has recorded the result when it returns
    func testTheUpdateStepHasRecordedTheResultWhenItReturns() {
        let sent = #"{"@type":"updateMessageSendSucceeded","old_message_id":108,"message":{"id":5108,"chat_id":42}}"#
        let waiter = SendResultWaiter()
        update(sent, to: waiter)
        XCTAssertEqual(waiter.unclaimedCount, 1)
    }

    // spectra-scenario: telegram-file-sending / The deadline decides all files together / A result recorded after the deadline is not used
    func testAResultRecordedAfterTheDeadlineIsNotUsed() async {
        // Many rounds: the fault this guards against depended on scheduling.
        for round in 0..<200 {
            let deadline = Gate()
            let waiter = SendResultWaiter(sleep: { _ in await deadline.wait() })
            async let answer = waiter.results(for: [key(109), key(110)], timeout: .seconds(300))
            await until("the wait has begun") { waiter.waitingCount == 1 }
            deadline.open()
            await until("the deadline has passed") { waiter.waitingCount == 0 }
            waiter.record(.sent(messageId: 5110), for: key(110))
            let results = await answer
            XCTAssertEqual(results, [key(109): .unconfirmed, key(110): .unconfirmed], "round \(round)")
            let later = await waiter.results(for: [key(110)], timeout: .seconds(1))
            XCTAssertEqual(later, [key(110): .sent(messageId: 5110)], "round \(round)")
        }
    }

    // spectra-scenario: telegram-file-sending / Every wait gets the result / One key waited for twice
    func testOneKeyWaitedForTwice() async {
        let one = SendResultWaiter()
        one.record(.sent(messageId: 5111), for: key(111))
        let twiceInOneWait = await one.results(for: [key(111), key(111)], timeout: .milliseconds(200))
        XCTAssertEqual(twiceInOneWait, [key(111): .sent(messageId: 5111)])
        let waitedForAgain = await one.results(for: [key(111)], timeout: .milliseconds(200))
        XCTAssertEqual(waitedForAgain, [key(111): .sent(messageId: 5111)])

        let two = SendResultWaiter()
        let returned = expectation(description: "both waits return")
        returned.expectedFulfillmentCount = 2
        for _ in 0..<2 {
            Task {
                let results = await two.results(for: [key(111)], timeout: .seconds(2))
                XCTAssertEqual(results, [key(111): .sent(messageId: 5111)])
                returned.fulfill()
            }
        }
        await until("both waits have begun") { two.waitingCount == 2 }
        two.record(.sent(messageId: 5111), for: key(111))
        await fulfillment(of: [returned], timeout: 5)
    }

    // spectra-scenario: telegram-file-sending / A long send keeps its early results / Results older than an hour during a send
    func testResultsOlderThanAnHourDuringASend() async {
        for ended in [false, true] {
            let clock = TestClock()
            let waiter = SendResultWaiter(now: { clock.now })
            let send = waiter.beginSend()
            waiter.record(.sent(messageId: 5112), for: key(112))
            clock.now += 3601
            waiter.record(.sent(messageId: 5113), for: key(113))
            if ended {
                waiter.endSend(send)
                waiter.record(.sent(messageId: 5114), for: key(114))
            }
            let results = await waiter.results(for: [key(112)], timeout: .milliseconds(100))
            XCTAssertEqual(results, [key(112): ended ? .unconfirmed : .sent(messageId: 5112)], "send ended: \(ended)")
        }
    }

    /// What a send in progress keeps does not depend on the clock, which can be
    /// set back while files upload.
    func testAClockSetBackDuringASendLosesNoResult() async {
        let clock = TestClock()
        let waiter = SendResultWaiter(now: { clock.now })
        let send = waiter.beginSend()
        clock.now -= 5
        waiter.record(.sent(messageId: 5112), for: key(112))
        clock.now += 3700
        waiter.record(.sent(messageId: 5113), for: key(113))
        let results = await waiter.results(for: [key(112)], timeout: .milliseconds(100))
        XCTAssertEqual(results, [key(112): .sent(messageId: 5112)])
        waiter.endSend(send)
    }

    /// One deletion can name thousands of messages, and TDLib's other answers
    /// wait until it is recorded: the old results are looked for once, which
    /// is when the waiter reads the clock.
    func testALargeDeletionLooksForOldResultsOnce() {
        let clock = TestClock()
        let waiter = SendResultWaiter(now: { clock.reads += 1; return clock.now })
        let ids = (1...3000).map(String.init).joined(separator: ",")
        update(#"{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[\#(ids)],"is_permanent":true,"from_cache":false}"#, to: waiter)
        XCTAssertEqual(waiter.unclaimedCount, 3000)
        XCTAssertEqual(clock.reads, 1)
    }

    /// TDLib's update handler records before it returns; a task there would
    /// lose the order (#146). Without TDLib that can only be read in the source.
    func testTheUpdateHandlerRecordsWithoutATask() throws {
        let client = try source("TDLibClient.swift")
        let handler = try XCTUnwrap(client.range(of: "createClient {"))
        let call = try XCTUnwrap(client.range(of: "\n            Self.recordSendResults(in: data, to: sendResults)\n"))
        XCTAssertLessThan(handler.lowerBound, call.lowerBound)
        XCTAssertFalse(client[handler.lowerBound..<call.lowerBound].contains("Task"))
    }

    /// `sendFiles` is a send in progress from before its first request until it
    /// has read its results; without TDLib that can only be read in the source.
    func testSendFilesIsASendInProgressUntilItHasReadItsResults() throws {
        let source = try source("TDLibClient+SendFiles.swift")
        let begin = try XCTUnwrap(source.range(of: "let sending = sendResults.beginSend()\n        defer { sendResults.endSend(sending) }"))
        let firstGroup = try XCTUnwrap(source.range(of: "}.send(groups, timeout: timeout) { group in"))
        XCTAssertLessThan(begin.lowerBound, firstGroup.lowerBound)
    }

    private func source(_ file: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TelegramAllLib/\(file)"), encoding: .utf8)
    }
}

/// Holds whoever waits until it is opened.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        await withCheckedContinuation { continuation in
            let open = lock.withLock { () -> Bool in
                if !isOpen { waiting.append(continuation) }
                return isOpen
            }
            if open { continuation.resume() }
        }
    }

    func open() {
        let released = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        released.forEach { $0.resume() }
    }
}
