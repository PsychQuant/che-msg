import XCTest
@testable import TelegramAllLib

/// Waiting for each file's send result (PsychQuant/che-msg#116): results are
/// matched by chat id and temporary message id, a result that arrives before
/// anyone waits is kept, and a missing one becomes `unconfirmed` at the timeout.
final class SendResultWaiterTests: XCTestCase {
    private let chat: Int64 = 42

    // spec-example: telegram-file-sending / Result before registration is matched
    func testResultBeforeRegistrationIsMatched() async {
        let waiter = SendResultWaiter()
        waiter.record(.sent(messageId: 5001), for: SendKey(chatId: chat, messageId: 101))
        let start = Date()
        let results = await waiter.results(for: [SendKey(chatId: chat, messageId: 101)], timeout: .seconds(5))
        XCTAssertEqual(results, [SendKey(chatId: chat, messageId: 101): .sent(messageId: 5001)])
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    // spec-example: telegram-file-sending / Missing result becomes unconfirmed at the timeout
    func testMissingResultBecomesUnconfirmedAtTheTimeout() async {
        let waiter = SendResultWaiter()
        let start = Date()
        let results = await waiter.results(for: [SendKey(chatId: chat, messageId: 102)], timeout: .seconds(1))
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(results, [SendKey(chatId: chat, messageId: 102): .unconfirmed])
        XCTAssertGreaterThanOrEqual(elapsed, 0.9)
        XCTAssertLessThan(elapsed, 5)
    }

    // spec-example: telegram-file-sending / Failure and deletion are matched to their files
    func testFailureAndDeletionAreMatchedToTheirFiles() async throws {
        let waiter = SendResultWaiter()
        let failed = #"{"@type":"updateMessageSendFailed","old_message_id":103,"message":{"id":103,"chat_id":42},"error":{"@type":"error","code":400,"message":"PEER_ID_INVALID"}}"#
        let deleted = #"{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[104],"is_permanent":true,"from_cache":false}"#
        let keys = [SendKey(chatId: chat, messageId: 103), SendKey(chatId: chat, messageId: 104)]
        async let results = waiter.results(for: keys, timeout: .seconds(5))
        try await Task.sleep(for: .milliseconds(50))
        for json in [failed, deleted] {
            for (key, outcome) in SendResultUpdate.read(Data(json.utf8)) { waiter.record(outcome, for: key) }
        }
        let got = await results
        XCTAssertEqual(got[keys[0]], .failed(code: 400, message: "PEER_ID_INVALID"))
        XCTAssertEqual(got[keys[1]], .deleted)
    }

    func testAResultArrivingWhileWaitingEndsTheWait() async throws {
        let waiter = SendResultWaiter()
        let key = SendKey(chatId: chat, messageId: 106)
        let start = Date()
        async let results = waiter.results(for: [key], timeout: .seconds(10))
        try await Task.sleep(for: .milliseconds(100))
        waiter.record(.sent(messageId: 6006), for: key)
        let got = await results
        XCTAssertEqual(got, [key: .sent(messageId: 6006)])
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testTheSameIdInAnotherChatIsNotMatched() async {
        let waiter = SendResultWaiter()
        waiter.record(.sent(messageId: 1), for: SendKey(chatId: 7, messageId: 101))
        let results = await waiter.results(for: [SendKey(chatId: chat, messageId: 101)], timeout: .milliseconds(200))
        XCTAssertEqual(results, [SendKey(chatId: chat, messageId: 101): .unconfirmed])
    }

    func testUnclaimedResultsOlderThanAnHourAreDropped() async {
        let clock = TestClock()
        let waiter = SendResultWaiter(now: { clock.now })
        waiter.record(.sent(messageId: 1), for: SendKey(chatId: chat, messageId: 1))
        clock.now += 3601
        waiter.record(.sent(messageId: 2), for: SendKey(chatId: chat, messageId: 2))
        let count = waiter.unclaimedCount
        XCTAssertEqual(count, 1)
    }

    // spec-example: telegram-file-sending / Send-result update JSON is read by the send-result reader
    func testSendResultUpdateJSONIsReadByTheSendResultReader() {
        let rows: [(String, [SendKey: SendOutcome])] = [
            (#"{"@type":"updateMessageSendSucceeded","old_message_id":101,"message":{"@type":"message","id":5001,"chat_id":42,"content":{"@type":"messageUnknownFutureType"}}}"#,
             [SendKey(chatId: 42, messageId: 101): .sent(messageId: 5001)]),
            (#"{"@type":"updateMessageSendFailed","old_message_id":103,"message":{"id":103,"chat_id":42},"error":{"@type":"error","code":400,"message":"PEER_ID_INVALID"}}"#,
             [SendKey(chatId: 42, messageId: 103): .failed(code: 400, message: "PEER_ID_INVALID")]),
            (#"{"@type":"updateMessageSendFailed","old_message_id":103,"message":{"chat_id":42},"error":{"@type":"error","code":400,"message":"PEER_ID_INVALID"}}"#,
             [SendKey(chatId: 42, messageId: 103): .failed(code: 400, message: "PEER_ID_INVALID")]),
            (#"{"@type":"updateMessageSendFailed","old_message_id":103,"message":{"id":"x","chat_id":42},"error":{"@type":"error","code":400,"message":"PEER_ID_INVALID"}}"#,
             [SendKey(chatId: 42, messageId: 103): .failed(code: 400, message: "PEER_ID_INVALID")]),
            (#"{"@type":"updateMessageSendSucceeded","old_message_id":101,"message":{"chat_id":42}}"#, [:]),
            (#"{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[104],"is_permanent":true,"from_cache":false}"#,
             [SendKey(chatId: 42, messageId: 104): .deleted]),
            (#"{"@type":"updateDeleteMessages","chat_id":42,"message_ids":[105],"is_permanent":false,"from_cache":true}"#, [:]),
            (#"{"@type":"updateNewMessage","message":{"id":7}}"#, [:]),
        ]
        for (json, expected) in rows {
            let read = Dictionary(uniqueKeysWithValues: SendResultUpdate.read(Data(json.utf8)).map { ($0.key, $0.outcome) })
            XCTAssertEqual(read, expected, json)
        }
    }
}

final class TestClock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_000_000)
    /// How often a test asked for the time, if it counts.
    var reads = 0
}
