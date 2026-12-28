@preconcurrency import TDLibKit
import XCTest
@testable import TelegramAllLib

/// Files the rate limit held back are sent again within the timeout (PsychQuant/che-msg#181).
/// Time is virtual: waiting moves the clock, and TDLib's answers come from a script.
final class FileSendsTests: XCTestCase {
    /// A clock that waiting moves. `drift` is added to every wait of the loop itself.
    private final class Time: @unchecked Sendable {
        private let lock = NSLock()
        private var elapsed: Duration = .zero
        private let start = ContinuousClock.now
        var drift: Duration = .zero
        var now: ContinuousClock.Instant { lock.withLock { start + elapsed } }
        var seconds: Int { lock.withLock { Int(elapsed / .seconds(1)) } }
        func pass(_ time: Duration) { lock.withLock { elapsed += time } }
    }

    /// TDLib's side: what it was asked to send again and when, and its scripted answers.
    private final class Telegram: @unchecked Sendable {
        let time = Time()
        private(set) lazy var waiter = SendResultWaiter(sleep: { [time] in time.pass($0) }, clock: { [time] in time.now })
        var requests: [(ids: [Int64], at: Int)] = []
        /// What happens at each request, in order: updates to deliver, and the answer (nil: refused).
        var script: [(updates: [String], answer: String?)] = []
        /// Errors for the next requests to send again, before the script's answers count.
        var refusals: [Swift.Error] = []
        /// How long TDLib takes to answer a request, after its updates.
        var requestTime: Duration = .zero
        /// Updates that come at the end of the first request.
        var lateUpdates: [String] = []

        func deliver(_ update: String) { TDLibClient.recordSendResults(in: Data(update.utf8), to: waiter) }

        /// The requests that create a group: the indices of its files, and when.
        var creations: [(files: [Int], at: Int)] = []
        /// What TDLib does with each of them, in order; it refuses what no test expects.
        var creationScript: [() throws -> [FileSends.Created]] = []

        /// Sends one group per element of `groups`, which has the indices of its files.
        func send(_ groups: [[Int]], timeout: Int = 300) async -> [Int: FileSends.Result] {
            let planned = groups.map { indices in
                SendGroup(form: .document, files: indices.map { index in
                    PlannedFile(index: index, path: "/\(index)", resolvedPath: "/\(index)", form: .document,
                                image: nil, caption: nil, fallbackReason: nil)
                }, replyToMessageId: nil)
            }
            return await sends().send(planned, timeout: .seconds(timeout)) { [self] group in
                creations.append((group.files.map(\.index), time.seconds))
                guard !creationScript.isEmpty else { throw TDLibClient.TDError.tdlibError(code: 400, message: "not expected") }
                return try creationScript.removeFirst()()
            }
        }

        func settle(_ files: [FileSends.File], timeout: Int = 300) async -> [Int: FileSends.Result] {
            await sends().settle(files, timeout: .seconds(timeout))
        }

        private func sends() -> FileSends {
            var sends = FileSends(waiter: waiter) { [self] chatId, ids in
                XCTAssertEqual(chatId, 42)
                requests.append((ids, time.seconds))
                let step = script.isEmpty ? (updates: [], answer: nil) : script.removeFirst()   // refuses what no test expects
                step.updates.forEach(deliver)
                time.pass(requestTime)
                lateUpdates.forEach(deliver)
                lateUpdates = []
                if !refusals.isEmpty { throw refusals.removeFirst() }
                guard let answer = step.answer else { throw TDLibClient.TDError.tdlibError(code: 400, message: "Message not found") }
                return Data(answer.utf8)
            }
            sends.now = { [time] in time.now }
            sends.sleep = { [time] in time.pass($0 + time.drift) }
            return sends
        }
    }

    private func pending(_ index: Int, _ id: Int64, group: Int = 0) -> FileSends.File {
        FileSends.File(index: index, group: group, key: SendKey(chatId: 42, messageId: id), state: .pending, resendable: nil)
    }

    private func sent(_ id: Int, as new: Int) -> String {
        #"{"@type":"updateMessageSendSucceeded","old_message_id":\#(id),"message":{"id":\#(new),"chat_id":42}}"#
    }

    private func limited(_ id: Int, as failed: Int, after seconds: Int, canRetry: Bool = true) -> String {
        failure(id, as: failed, code: 429, text: tooMany(seconds), canRetry: canRetry, retryAfter: Double(seconds))
    }

    private func failure(_ id: Int, as failed: Int, code: Int, text: String, canRetry: Bool, retryAfter: Double) -> String {
        #"{"@type":"updateMessageSendFailed","old_message_id":\#(id),"message":{"id":\#(failed),"chat_id":42,"sending_state":"#
            + #"{"@type":"messageSendingStateFailed","can_retry":\#(canRetry),"retry_after":\#(retryAfter)}},"#
            + #""error":{"@type":"error","code":\#(code),"message":"\#(text)"}}"#
    }

    private func tooMany(_ seconds: Int) -> String { "Too Many Requests: retry after \(seconds)" }

    private func answer(_ ids: Int?...) -> String {
        let items = ids.map { id in
            id.map { #"{"@type":"message","id":\#($0),"chat_id":42,"sending_state":{"@type":"messageSendingStatePending"}}"# } ?? "null"
        }
        return #"{"@type":"messages","total_count":\#(ids.count),"messages":[\#(items.joined(separator: ","))]}"#
    }

    // spectra-scenario: telegram-file-sending / A rate-limited album is sent again after the wait / two of three files wait 32 seconds
    func testALimitedAlbumIsSentAgainInOneRequest() async {
        let telegram = Telegram()
        telegram.deliver(sent(201, as: 5001))
        // Out of order, as updates can come; TDLib wants the ids in increasing order.
        telegram.deliver(limited(203, as: 303, after: 32))
        telegram.deliver(limited(202, as: 302, after: 32))
        telegram.script = [([sent(401, as: 5002), sent(402, as: 5003)], answer(401, 402))]
        let got = await telegram.settle([pending(0, 201), pending(1, 203), pending(2, 202)].map { file in
            // `b` is 202 and `c` is 203.
            FileSends.File(index: [201: 0, 202: 1, 203: 2][file.key.messageId]!, group: 0, key: file.key, state: .pending, resendable: nil)
        })
        XCTAssertEqual(got, [0: .init(outcome: .sent(messageId: 5001), waitedSeconds: nil),
                             1: .init(outcome: .sent(messageId: 5002), waitedSeconds: 33),
                             2: .init(outcome: .sent(messageId: 5003), waitedSeconds: 33)])
        XCTAssertEqual(telegram.requests.map(\.ids), [[302, 303]])
        XCTAssertEqual(telegram.requests.map(\.at), [33])
    }

    // spectra-scenario: telegram-file-sending / A file that is not sent again stays failed / what happens after a failure
    func testWhatHappensAfterAFailure() async throws {
        typealias Step = (updates: [String], answer: String?)
        let limit32 = SendOutcome.failed(code: 429, message: tooMany(32))
        let rows: [(name: String, first: String, script: [Step], result: FileSends.Result, passed: Int)] = [
            ("another error", failure(201, as: 301, code: 400, text: "PEER_ID_INVALID", canRetry: false, retryAfter: 0), [],
             .init(outcome: .failed(code: 400, message: "PEER_ID_INVALID")), 0),
            ("cannot retry", limited(201, as: 301, after: 32, canRetry: false), [], .init(outcome: limit32), 0),
            ("the wait does not fit", limited(201, as: 301, after: 400), [],
             .init(outcome: .failed(code: 429, message: tooMany(400))), 0),
            ("refused", limited(201, as: 301, after: 32), [([], nil)], .init(outcome: limit32, waitedSeconds: 33), 33),
            ("null", limited(201, as: 301, after: 32), [([], answer(nil))], .init(outcome: limit32, waitedSeconds: 33), 33),
            ("no list", limited(201, as: 301, after: 32), [([], #"{"@type":"messages","total_count":1}"#)],
             .init(outcome: .unconfirmed, waitedSeconds: 33), 33),
            ("a second wait that does not fit", limited(201, as: 301, after: 32),
             [([limited(401, as: 302, after: 290)], answer(401))],
             .init(outcome: .failed(code: 429, message: tooMany(290)), waitedSeconds: 33), 33),
            ("limited each time", limited(201, as: 301, after: 9),
             (1...5).map { ([limited(400 + $0, as: 301 + $0, after: 9)], answer(400 + $0)) },
             .init(outcome: .failed(code: 429, message: tooMany(9)), waitedSeconds: 50), 50),
        ]
        for row in rows {
            let telegram = Telegram()
            telegram.deliver(row.first)
            telegram.script = row.script
            let got = await telegram.settle([pending(0, 201)])
            XCTAssertEqual(got, [0: row.result], row.name)
            XCTAssertEqual(telegram.requests.count, row.script.count, row.name)
            XCTAssertEqual(telegram.time.seconds, row.passed, "\(row.name): the answer comes at once")
        }

        // Returned failed by the request that created it: its own id is the failed message's.
        let telegram = Telegram()
        telegram.script = [([sent(401, as: 5002)], answer(401))]
        let failed = FileSends.File(index: 0, group: 0, key: SendKey(chatId: 42, messageId: 301),
                                    state: .failed(code: 429, message: tooMany(32)),
                                    resendable: ResendableMessage(messageId: 301, canRetry: true, retryAfter: 32))
        let got = await telegram.settle([failed])
        XCTAssertEqual(got, [0: .init(outcome: .sent(messageId: 5002), waitedSeconds: 33)])
        XCTAssertEqual(telegram.requests.map(\.ids), [[301]])
    }

    /// When the upload of one file is limited, TDLib fails the others of its album with an error of
    /// their own; sent again alone, the file would leave the album and the caption behind.
    // spectra-scenario: telegram-file-sending / An album is sent again whole or not at all / one file of the album cannot be sent again
    func testAnAlbumThatCannotBeWholeIsNotSentAgain() async {
        let groupFailed = SendOutcome.failed(code: 400, message: "Group send failed")
        let rows: [(name: String, other: String?, outcome: SendOutcome)] = [
            ("the upload of `b` was limited",
             failure(201, as: 301, code: 400, text: "Group send failed", canRetry: false, retryAfter: 0), groupFailed),
            ("TDLib returned no message for `a`", nil, .unconfirmed),
            ("the wait of `a` does not fit", limited(201, as: 301, after: 400), .failed(code: 429, message: tooMany(400))),
        ]
        for row in rows {
            for otherFirst in [true, false] {
                let telegram = Telegram()
                let updates = [row.other, limited(202, as: 302, after: 32)].compactMap { $0 }
                (otherFirst ? updates : updates.reversed()).forEach(telegram.deliver)
                let first = row.other != nil ? pending(0, 201) : FileSends.File(
                    index: 0, group: 0, key: SendKey(chatId: 42, messageId: 0), state: nil, resendable: nil)
                let got = await telegram.settle([first, pending(1, 202)])
                XCTAssertEqual(got, [0: .init(outcome: row.outcome), 1: .init(outcome: .failed(code: 429, message: tooMany(32)))], row.name)
                XCTAssertEqual(telegram.requests.count, 0, row.name)
                XCTAssertEqual(telegram.time.seconds, 0, "\(row.name): the answer comes at once")
            }
        }
    }

    // spectra-scenario: telegram-file-sending / Waiting groups keep their order / the second group's wait ends first
    func testWaitingGroupsAreSentAgainInOrder() async {
        let telegram = Telegram()
        telegram.deliver(limited(201, as: 301, after: 32))
        telegram.deliver(limited(202, as: 302, after: 20))
        telegram.script = [([sent(401, as: 5001)], answer(401)), ([sent(402, as: 5002)], answer(402))]
        let got = await telegram.settle([pending(0, 201), pending(1, 202, group: 1)])
        XCTAssertEqual(telegram.requests.map(\.ids), [[301], [302]])
        XCTAssertEqual(telegram.requests.map(\.at), [33, 33])
        XCTAssertEqual(got[1], .init(outcome: .sent(messageId: 5002), waitedSeconds: 33))
    }

    /// Both results came before the timeout; TDLib's answer to the request came after it.
    // spectra-scenario: telegram-file-sending / A result that came in time is reported / a request crosses the timeout
    func testAResultThatCameInTimeIsReported() async {
        let telegram = Telegram()
        telegram.requestTime = .seconds(2)
        telegram.deliver(limited(202, as: 302, after: 58))
        telegram.script = [([sent(201, as: 5001), sent(401, as: 5002)], answer(401))]
        let got = await telegram.settle([pending(0, 201), pending(1, 202, group: 1)], timeout: 60)
        XCTAssertEqual(got, [0: .init(outcome: .sent(messageId: 5001)),
                             1: .init(outcome: .sent(messageId: 5002), waitedSeconds: 59)])
    }

    // spectra-scenario: telegram-file-sending / Nothing is sent again after the timeout / the wait takes longer than planned
    func testNothingIsSentAgainAfterTheTimeout() async {
        let telegram = Telegram()
        telegram.time.drift = .seconds(67)
        telegram.deliver(limited(201, as: 301, after: 32))
        let got = await telegram.settle([pending(0, 201)], timeout: 60)
        XCTAssertEqual(got, [0: .init(outcome: .failed(code: 429, message: tooMany(32)))])
        XCTAssertEqual(telegram.requests.count, 0)
        XCTAssertEqual(telegram.time.seconds, 100)
    }

    // spectra-scenario: telegram-file-sending / Other files are not held up / a slow upload beside a rate-limited file
    func testASlowUploadDoesNotHoldUpAnotherGroup() async {
        let telegram = Telegram()
        telegram.deliver(limited(202, as: 302, after: 10))
        telegram.script = [([sent(401, as: 5002)], answer(401))]
        let got = await telegram.settle([pending(0, 201), pending(1, 202, group: 1)], timeout: 60)
        XCTAssertEqual(got, [0: .init(outcome: .unconfirmed), 1: .init(outcome: .sent(messageId: 5002), waitedSeconds: 11)])
        XCTAssertEqual(telegram.requests.map(\.at), [11])
        XCTAssertEqual(telegram.time.seconds, 60)
    }

    /// TDLib refuses the whole request while one message's wait is not over.
    func testAGroupWaitsForItsLongestWait() async {
        let telegram = Telegram()
        telegram.deliver(limited(201, as: 301, after: 10))
        telegram.deliver(limited(202, as: 302, after: 20))
        telegram.script = [([sent(401, as: 5001), sent(402, as: 5002)], answer(401, 402))]
        let got = await telegram.settle([pending(0, 201), pending(1, 202)])
        XCTAssertEqual(telegram.requests.map(\.ids), [[301, 302]])
        XCTAssertEqual(telegram.requests.map(\.at), [21])
        XCTAssertEqual(got[1], .init(outcome: .sent(messageId: 5002), waitedSeconds: 21))
    }

    /// The uploads under way are still waited for, so that TDLib is not closed under them.
    func testACancelledCallSendsNothingAgain() async {
        let telegram = Telegram()
        telegram.deliver(limited(201, as: 301, after: 32))
        let files = [pending(0, 201), pending(1, 202, group: 1)]
        let call = Task {
            while !Task.isCancelled { await Task.yield() }
            return await telegram.settle(files)
        }
        call.cancel()
        let got = await call.value
        XCTAssertEqual(got, [0: .init(outcome: .failed(code: 429, message: tooMany(32))), 1: .init(outcome: .unconfirmed)])
        XCTAssertEqual(telegram.time.seconds, 300)
        XCTAssertEqual(telegram.requests.count, 0)
    }

    /// The limited file alone would leave the album, and TDLib can still fail the rest of it.
    // spectra-scenario: telegram-file-sending / An album is sent again whole or not at all / the other file has no result yet
    func testAnAlbumWaitsForTheResultsOfItsOtherFiles() async {
        let telegram = Telegram()
        telegram.deliver(limited(202, as: 302, after: 10))
        // A later group with its own wait does not go ahead of the album.
        telegram.deliver(limited(203, as: 303, after: 10))
        let got = await telegram.settle([pending(0, 201), pending(1, 202), pending(2, 203, group: 1)], timeout: 60)
        XCTAssertEqual(got, [0: .init(outcome: .unconfirmed), 1: .init(outcome: .failed(code: 429, message: tooMany(10))),
                             2: .init(outcome: .failed(code: 429, message: tooMany(10)))])
        XCTAssertEqual(telegram.requests.count, 0)
    }

    // spectra-scenario: telegram-file-sending / An album is sent again whole or not at all / the answer for one file cannot be read
    func testAnUnknownResultKeepsTheAlbumBack() async {
        let telegram = Telegram()
        telegram.deliver(limited(201, as: 301, after: 32))
        telegram.deliver(limited(202, as: 302, after: 32))
        telegram.script = [([limited(402, as: 303, after: 20)], #"{"@type":"messages","total_count":2,"messages":["#
            + #"{"@type":"message"},{"@type":"message","id":402,"chat_id":42,"sending_state":{"@type":"messageSendingStatePending"}}]}"#)]
        let got = await telegram.settle([pending(0, 201), pending(1, 202)])
        XCTAssertEqual(got, [0: .init(outcome: .unconfirmed, waitedSeconds: 33),
                             1: .init(outcome: .failed(code: 429, message: tooMany(20)), waitedSeconds: 33)])
        XCTAssertEqual(telegram.requests.map(\.ids), [[301, 302]])
    }

    /// Sending the other groups can take longer than the wait of the first one.
    // spectra-scenario: telegram-file-sending / The wait counts from the failure / the wait is over before the results are read
    func testTheWaitCountsFromTheFailure() async {
        let telegram = Telegram()
        telegram.deliver(limited(201, as: 301, after: 32))
        telegram.time.pass(.seconds(40))
        telegram.script = [([sent(401, as: 5001)], answer(401))]
        let got = await telegram.settle([pending(0, 201)], timeout: 10)
        XCTAssertEqual(got, [0: .init(outcome: .sent(messageId: 5001), waitedSeconds: 40)])
        XCTAssertEqual(telegram.requests.map(\.at), [40])
    }

    // spectra-scenario: telegram-file-sending / Waiting groups keep their order / the first group has to wait again
    func testALaterGroupWaitsWhenTheFirstHasToWaitAgain() async {
        let telegram = Telegram()
        telegram.deliver(limited(201, as: 301, after: 32))
        telegram.deliver(limited(202, as: 302, after: 32))
        telegram.script = [([limited(401, as: 303, after: 20)], answer(401)), ([sent(402, as: 5001)], answer(402)),
                           ([sent(403, as: 5002)], answer(403))]
        let got = await telegram.settle([pending(0, 201), pending(1, 202, group: 1)])
        XCTAssertEqual(telegram.requests.map(\.ids), [[301], [303], [302]])
        XCTAssertEqual(telegram.requests.map(\.at), [33, 54, 54])
        XCTAssertEqual(got, [0: .init(outcome: .sent(messageId: 5001), waitedSeconds: 54),
                             1: .init(outcome: .sent(messageId: 5002), waitedSeconds: 54)])
    }

    // spectra-scenario: telegram-file-sending / A result that came in time is reported / one result comes after the timeout
    func testAResultAfterTheTimeoutChangesNothing() async {
        let telegram = Telegram()
        telegram.deliver(limited(202, as: 302, after: 58))
        telegram.requestTime = .seconds(2)
        telegram.lateUpdates = [sent(201, as: 5001)]   // at 61 seconds
        telegram.script = [([sent(401, as: 5002)], answer(401))]
        let got = await telegram.settle([pending(0, 201), pending(1, 202, group: 1)], timeout: 60)
        XCTAssertEqual(got, [0: .init(outcome: .unconfirmed), 1: .init(outcome: .sent(messageId: 5002), waitedSeconds: 59)])
    }

    /// Nothing is under way, so there is nothing to wait for.
    func testACancelledCallThatOnlyWaitsEndsAtOnce() async {
        let telegram = Telegram()
        telegram.deliver(limited(201, as: 301, after: 32))
        let files = [pending(0, 201)]
        let call = Task {
            while !Task.isCancelled { await Task.yield() }
            return await telegram.settle(files)
        }
        call.cancel()
        let got = await call.value
        XCTAssertEqual(got, [0: .init(outcome: .failed(code: 429, message: tooMany(32)))])
        XCTAssertEqual(telegram.time.seconds, 0)
    }

    func testAWaitNoClockCanHoldIsNotWaitedFor() async {
        let telegram = Telegram()
        telegram.deliver(failure(201, as: 301, code: 429, text: "Too Many Requests", canRetry: true, retryAfter: 1e300))
        let got = await telegram.settle([pending(0, 201)])
        XCTAssertEqual(got, [0: .init(outcome: .failed(code: 429, message: "Too Many Requests"))])
    }

    // MARK: - The requests that create the groups (PsychQuant/che-msg#205)

    private func created(_ ids: Int64...) -> [FileSends.Created] {
        ids.map { FileSends.Created(key: SendKey(chatId: 42, messageId: $0), state: .pending, resendable: nil) }
    }

    private func tdlib(_ code: Int, _ message: String) -> Swift.Error { TDLibClient.TDError.tdlibError(code: code, message: message) }

    private let unreadable = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "not a message"))
    private let notSent = SendOutcome.failed(code: 0, message: "Not sent: sending stopped at an earlier file of this call.")
    private let cancelled = SendOutcome.failed(code: 0, message: "Not sent: the call was cancelled.")

    // spectra-scenario: telegram-file-sending / A request with an unclear answer / what becomes of an album and the file after it
    func testOnlyARefusalMakesAFileFailed() async {
        let closed = TDLibClient.TDError.sessionClosed
        let refused = SendOutcome.failed(code: 400, message: "MEDIA_EMPTY")
        let noRequest = SendOutcome.failed(code: 0, message: closed.localizedDescription)
        let rows: [(name: String, first: () throws -> [FileSends.Created], outcomes: [SendOutcome], requests: Int)] = [
            ("TDLib's error", { throw self.tdlib(400, "MEDIA_EMPTY") }, [refused, refused, notSent], 1),
            ("TDLibKit's error", { throw TDLibKit.Error(code: 400, message: "MEDIA_EMPTY") }, [refused, refused, notSent], 1),
            ("no request was made", { throw closed }, [noRequest, noRequest, notSent], 1),
            ("an answer that cannot be read", { throw self.unreadable }, [.unconfirmed, .unconfirmed, notSent], 1),
            ("one message", { self.created(201) }, [.sent(messageId: 5001), .unconfirmed, .sent(messageId: 5003)], 2),
            ("no message", { [] }, [.unconfirmed, .unconfirmed, .sent(messageId: 5003)], 2),
        ]
        for row in rows {
            let telegram = Telegram()
            [sent(201, as: 5001), sent(203, as: 5003)].forEach(telegram.deliver)
            telegram.creationScript = [row.first, { self.created(203) }]
            let got = await telegram.send([[0, 1], [2]])
            XCTAssertEqual((0...2).map { got[$0]?.outcome }, row.outcomes, row.name)
            XCTAssertEqual(telegram.creations.count, row.requests, row.name)
            XCTAssertEqual(telegram.time.seconds, 0, "\(row.name): the answer comes at once")
        }
    }

    // spectra-scenario: telegram-file-sending / A request with an unclear answer / the request to send again has an unclear answer
    func testAResendWithAnUnclearAnswerIsUnconfirmed() async {
        let rows: [(name: String, error: Swift.Error, outcome: SendOutcome)] = [
            ("an answer that cannot be read", unreadable, .unconfirmed),
            ("no request was made", TDLibClient.TDError.sessionClosed, .failed(code: 429, message: tooMany(32))),
        ]
        for row in rows {
            let telegram = Telegram()
            telegram.deliver(limited(201, as: 301, after: 32))
            telegram.refusals = [row.error]
            let got = await telegram.settle([pending(0, 201)])
            XCTAssertEqual(got, [0: .init(outcome: row.outcome, waitedSeconds: 33)], row.name)
            XCTAssertEqual(telegram.requests.count, 1, row.name)
        }
    }

    // spectra-scenario: telegram-file-sending / A cancelled call sends no further group / cancelled at three moments
    func testACancelledCallSendsNoFurtherGroup() async {
        let limit = SendOutcome.failed(code: 429, message: tooMany(32))
        let accept: () -> [FileSends.Created] = { withUnsafeCurrentTask { $0?.cancel() }; return self.created(201) }
        let rows: [(name: String, before: Bool, first: () throws -> [FileSends.Created], outcomes: [SendOutcome], requests: Int)] = [
            ("before the first request", true, accept, [cancelled, notSent, notSent], 0),
            ("while the first is accepted", false, accept, [.sent(messageId: 5001), cancelled, notSent], 1),
            ("while the first waits", false, { withUnsafeCurrentTask { $0?.cancel() }; throw self.tdlib(429, self.tooMany(32)) },
             [limit, notSent, notSent], 1),
        ]
        for row in rows {
            let telegram = Telegram()
            telegram.deliver(sent(201, as: 5001))
            telegram.creationScript = [row.first, { self.created(202) }, { self.created(203) }]
            let before = row.before
            let call = Task {
                if before { withUnsafeCurrentTask { $0?.cancel() } }
                return await telegram.send([[0], [1], [2]])
            }
            let got = await call.value
            XCTAssertEqual((0...2).map { got[$0]?.outcome }, row.outcomes, row.name)
            XCTAssertEqual(telegram.creations.count, row.requests, row.name)
        }
    }

    // spectra-scenario: telegram-file-sending / A refused request is made again after the wait / what follows a refusal
    func testARequestTheRateLimitRefusedIsMadeAgain() async {
        func limit(_ seconds: Int) -> () throws -> [FileSends.Created] { { throw self.tdlib(429, self.tooMany(seconds)) } }
        func failed(_ seconds: Int) -> SendOutcome { .failed(code: 429, message: tooMany(seconds)) }
        let a = { self.created(201) }, b = { self.created(202) }
        let rows: [(name: String, script: [() throws -> [FileSends.Created]], at: [Int], a: FileSends.Result, b: SendOutcome)] = [
            ("accepted after the wait", [limit(32), a, b], [0, 33, 33],
             .init(outcome: .sent(messageId: 5001), waitedSeconds: 33), .sent(messageId: 5002)),
            ("the wait does not fit", [limit(400)], [0], .init(outcome: failed(400)), notSent),
            ("the second wait does not fit", [limit(32), limit(290)], [0, 33], .init(outcome: failed(290), waitedSeconds: 33), notSent),
            ("refused each time", (1...6).map { _ in limit(9) }, [0, 10, 20, 30, 40, 50],
             .init(outcome: failed(9), waitedSeconds: 50), notSent),
            ("no time given", [{ throw self.tdlib(429, "Too Many Requests") }], [0],
             .init(outcome: .failed(code: 429, message: "Too Many Requests")), notSent),
            ("another code", [{ throw self.tdlib(400, "Wait: retry after 5") }], [0],
             .init(outcome: .failed(code: 400, message: "Wait: retry after 5")), notSent),
        ]
        for row in rows {
            let telegram = Telegram()
            [sent(201, as: 5001), sent(202, as: 5002)].forEach(telegram.deliver)
            telegram.creationScript = row.script
            let got = await telegram.send([[0], [1]])
            XCTAssertEqual(got, [0: row.a, 1: .init(outcome: row.b)], row.name)
            XCTAssertEqual(telegram.creations.map(\.at), row.at, row.name)
            XCTAssertEqual(telegram.creations.map(\.files), row.at.indices.map { $0 == 2 && row.at.count == 3 ? [1] : [0] }, row.name)
        }
    }

    // spectra-scenario: telegram-file-sending / A refused request is made again after the wait / one timeout and one limit for the whole call
    func testTheWaitOfARequestCountsTowardTheTimeoutAndTheLimit() async {
        let limit: (Int) -> () throws -> [FileSends.Created] = { seconds in { throw self.tdlib(429, self.tooMany(seconds)) } }
        // The upload never gets a result: the call ends 60 seconds after it began.
        let slow = Telegram()
        slow.creationScript = [limit(32), { self.created(201) }]
        let unconfirmed = await slow.send([[0]], timeout: 60)
        XCTAssertEqual(unconfirmed, [0: .init(outcome: .unconfirmed, waitedSeconds: 33)])
        XCTAssertEqual(slow.time.seconds, 60)

        // Three refused requests and two failed messages are five.
        let limitedOften = Telegram()
        limitedOften.creationScript = [limit(9), limit(9), limit(9), {
            limitedOften.deliver(self.limited(201, as: 301, after: 9))
            return self.created(201)
        }]
        limitedOften.script = (1...2).map { ([limited(400 + $0, as: 301 + $0, after: 9)], answer(400 + $0)) }
        let failed = await limitedOften.send([[0]])
        XCTAssertEqual(failed, [0: .init(outcome: .failed(code: 429, message: tooMany(9)), waitedSeconds: 50)])
        XCTAssertEqual(limitedOften.requests.map(\.at), [40, 50])

        // The wait took longer than planned, for example because the computer slept.
        let slept = Telegram()
        slept.time.drift = .seconds(67)
        slept.creationScript = [limit(32), { self.created(201) }]
        let late = await slept.send([[0], [1]], timeout: 60)
        XCTAssertEqual(late, [0: .init(outcome: .failed(code: 429, message: tooMany(32))), 1: .init(outcome: notSent)])
        XCTAssertEqual(slept.creations.count, 1)
    }

    // spectra-scenario: telegram-file-sending / A refused request is made again after the wait / the request to send again is refused
    func testARequestToSendAgainThatTheRateLimitRefusedIsMadeAgain() async {
        let telegram = Telegram()
        telegram.deliver(limited(201, as: 301, after: 32))
        telegram.script = [([], nil), ([sent(401, as: 5001)], answer(401))]
        telegram.refusals = [tdlib(429, tooMany(10))]
        let got = await telegram.settle([pending(0, 201)])
        XCTAssertEqual(got, [0: .init(outcome: .sent(messageId: 5001), waitedSeconds: 44)])
        XCTAssertEqual(telegram.requests.map(\.ids), [[301], [301]])
        XCTAssertEqual(telegram.requests.map(\.at), [33, 44])
    }

    func testTheReportSaysHowLongAFileWaited() throws {
        let file = PlannedFile(index: 0, path: "/a.pdf", resolvedPath: "/a.pdf", form: .document,
                               image: nil, caption: nil, fallbackReason: nil)
        let waited = SendReport.make(chatId: 42, files: [file], outcomes: [0: .sent(messageId: 5002)], waited: [0: 33]).json()
        XCTAssertTrue(waited.contains(#""waited_seconds":33"#), waited)
        let direct = SendReport.make(chatId: 42, files: [file], outcomes: [0: .sent(messageId: 5002)]).json()
        XCTAssertFalse(direct.contains("waited_seconds"), direct)
    }

    /// Without TDLib, that `sendFiles` resends through TDLib's own request can only be read in the source.
    func testSendFilesSendsAgainWithResendMessages() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TelegramAllLib/TDLibClient+SendFiles.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("FileSends(waiter: sendResults)"))
        XCTAssertTrue(source.contains("ResendMessages(chatId: chatId, messageIds: messageIds, paidMessageStarCount: 0, quote: nil)"))
        XCTAssertTrue(source.contains("resendable: ResendableMessage(message)"))
        XCTAssertTrue(source.contains(".send(groups, timeout: timeout) { group in"), "one timeout for the whole call")
    }
}
