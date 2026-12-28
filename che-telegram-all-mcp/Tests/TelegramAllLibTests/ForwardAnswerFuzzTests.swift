import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// Random answers to `forwardMessages` (PsychQuant/che-msg#130), read by the function
/// `TDLibClient.forwardMessages` hands TDLib's answer to. Whatever TDLib answered after
/// accepting the request, there is one entry per requested message, in order, and only a
/// `null` is reported as a message that could not be forwarded. What TDLib documents, and
/// the departures the requirement names, are checked entry by entry; for the other
/// departures (`unspecified`), which TDLib is not known to give, only that much is promised.
final class ForwardAnswerFuzzTests: XCTestCase {
    private struct SplitMix64: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// What the answer says about a message; `pending` holds the temporary id.
    private enum Item: Equatable { case null, unreadable, unspecified, sent(Int64), failed, pending(Int64, SendOutcome?) }
    private enum StateKind { case sent, failed, pending, unreadable, unspecified }

    private static let unreadable = [
        "7", "-1.5", "true", "false", #""text""#, "[]", "[null]", "{}", #"{"id":5}"#, #"{"chat_id":42}"#,
        #"{"@type":"chat","id":5,"chat_id":42}"#, #"{"@type":"error","id":5,"chat_id":42,"code":400,"message":"X"}"#,
    ]
    private static let unspecified = [
        #"{"id":"5","chat_id":42}"#, #"{"id":5,"chat_id":null}"#, #"{"id":5.5,"chat_id":42}"#, #"{"id":true,"chat_id":42}"#,
        #"{"id":9007199254740993,"chat_id":42}"#, #"{"id":18446744073709551616,"chat_id":42}"#, #"{"id":1e999,"chat_id":42}"#,
        #"{"@type":null,"id":5,"chat_id":42}"#, #"{"@type":null,"id":"5","chat_id":42}"#, #"{"@type":7,"id":5,"chat_id":42}"#,
    ]
    private static let unreadableAnswers = [
        "", "not json", "null", "7", "[]", "{}", #"{"@type":"ok"}"#, #"{"messages":null}"#, #"{"messages":7}"#,
        #"{"messages":{"0":null}}"#, #"{"messages":[null}"#,
    ]
    private static let states: [(json: String?, kind: StateKind)] = [
        (nil, .sent), ("null", .sent),
        (#"{"@type":"messageSendingStatePending"}"#, .pending), (#"{"@type":"messageSendingStatePending","error":7}"#, .pending),
        (#"{"@type":"messageSendingStateFuture"}"#, .pending), (#"{"@type":"messageSendingStateFuture","error":"x"}"#, .pending),
        ("{}", .pending), (#"{"error":{"code":400,"message":"X"}}"#, .pending),
        ("7", .unspecified), (#""x""#, .unspecified), ("[]", .unspecified), (#"{"@type":null}"#, .unspecified),
        (#"{"@type":"messageSendingStateFailed","error":{"@type":"error","code":400,"message":"X"}}"#, .failed),
        (#"{"@type":"messageSendingStateFailed"}"#, .unreadable), (#"{"@type":"messageSendingStateFailed","error":null}"#, .unreadable),
        (#"{"@type":"messageSendingStateFailed","error":"x"}"#, .unreadable),
        (#"{"@type":"messageSendingStateFailed","error":{"code":400}}"#, .unreadable),
        (#"{"@type":"messageSendingStateFailed","error":{"message":"X"}}"#, .unreadable),
        (#"{"@type":"messageSendingStateFailed","error":{"code":true,"message":"X"}}"#, .unspecified),
        (#"{"@type":"messageSendingStateFailed","error":{"code":4000000000,"message":"X"}}"#, .unspecified),
        (#"{"@type":"messageSendingStateFailed","error":{"@type":"ok","code":400,"message":"X"}}"#, .unspecified),
    ]

    func testAnyAcceptedAnswerIsReportedPerMessage() async throws {
        let seed: UInt64 = 130
        var random = SplitMix64(state: seed)
        let full = try ForwardResultTests.json(ForwardResultTests.message(id: 900_001))
        XCTAssertTrue(full.contains("900001") && full.hasSuffix("}"))

        for round in 0..<600 {
            let sourceIds = (0..<Int64.random(in: 1...6, using: &random)).map { 11 + $0 }
            var items: [Item] = []
            var texts: [String] = []
            let waiter = SendResultWaiter()
            let length = Int.random(in: 0..<5, using: &random) == 0 ? Int.random(in: 0...8, using: &random) : sourceIds.count
            for position in 0..<length {
                switch Int.random(in: 0..<5, using: &random) {
                case 0: items.append(.null); texts.append("null")
                case 1: items.append(.unreadable); texts.append(Self.unreadable.randomElement(using: &random)!)
                case 2: items.append(.unspecified); texts.append(Self.unspecified.randomElement(using: &random)!)
                default:
                    let id = Int64(1000 + position)
                    var text = Bool.random(using: &random)
                        ? full.replacingOccurrences(of: "900001", with: "\(id)") : #"{"id":\#(id),"chat_id":42}"#
                    let state = Self.states.randomElement(using: &random)!
                    if let json = state.json { text = String(text.dropLast()) + #","sending_state":\#(json)}"# }
                    texts.append(text)
                    let outcomes: [SendOutcome?] = [nil, .sent(messageId: id + 5000), .failed(code: 403, message: "Y"), .deleted]
                    let outcome = outcomes.randomElement(using: &random)!
                    if let outcome { waiter.record(outcome, for: SendKey(chatId: 42, messageId: id)) }
                    switch state.kind {
                    case .sent: items.append(.sent(id))
                    case .failed: items.append(.failed)
                    case .pending: items.append(.pending(id, outcome))
                    case .unreadable: items.append(.unreadable)
                    case .unspecified: items.append(.unspecified)
                    }
                }
            }
            // A number no Double holds makes the whole answer unreadable, not only its item.
            var answerIsSpecified = !texts.contains { $0.contains("1e999") }
            var answer = #"{"@type":"messages","messages":["# + texts.joined(separator: ",") + "]}"
            if Int.random(in: 0..<8, using: &random) == 0 {
                // A list is only read from an object of type `messages`.
                let type = [#""@type":"ok","#, #""@type":7,"#, ""].randomElement(using: &random)!
                answerIsSpecified = answerIsSpecified && !type.contains("7")
                answer = "{" + type + #""messages":["# + texts.joined(separator: ",") + "]}"
                items = []
            } else if Int.random(in: 0..<8, using: &random) == 0 {
                answer = Self.unreadableAnswers.randomElement(using: &random)!
                answerIsSpecified = true
                items = []
            }
            let label = "seed \(seed), round \(round), ids \(sourceIds), answer \(answer)"

            let entries = await ForwardResult.report(
                answer: Data(answer.utf8), sourceIds: sourceIds, waiter: waiter,
                timeout: .milliseconds(1), fields: { _ in ["text": "content"] })

            XCTAssertEqual(entries.map { $0["source_message_id"] as? Int64 }, sourceIds, label)
            guard answerIsSpecified else { entries.forEach { check($0, is: .unspecified, label) }; continue }
            for (position, entry) in entries.enumerated() {
                check(entry, is: items.count == sourceIds.count ? items[position] : .unreadable, label)
            }
            if testRun?.failureCount ?? 0 > 0 { return }
        }
    }

    private func check(_ entry: [String: Any], is item: Item, _ label: String) {
        let status = entry["status"] as? String
        let error = entry["error"] as? [String: Any]
        func expect(_ expected: String, id: Int64? = nil, code: Int? = nil, message: String? = nil, note: String? = nil) {
            XCTAssertEqual(status, expected, label)
            XCTAssertEqual(entry["id"] as? Int64, id, label)
            XCTAssertEqual(error?["code"] as? Int, code, label)
            XCTAssertEqual(error?["message"] as? String, message, label)
            XCTAssertEqual(entry["note"] as? String, note, label)
        }
        if status != "sent" { XCTAssertNil(entry["text"], label) }
        switch item {
        case .null: expect("failed", code: 0, message: ForwardResult.notForwardedMessage)
        case .unreadable: expect("unconfirmed", note: ForwardResult.unreadableNote)
        case .unspecified:
            XCTAssertTrue(["sent", "failed", "deleted", "unconfirmed"].contains(status), label)
            XCTAssertNotEqual(error?["message"] as? String, ForwardResult.notForwardedMessage, label)
        case .sent(let id): expect("sent", id: id)
        case .failed: expect("failed", code: 400, message: "X")
        case .pending(_, .sent(let id)): expect("sent", id: id)
        case .pending(_, .failed(let code, let message)): expect("failed", code: code, message: message)
        case .pending(_, .deleted): expect("deleted")
        case .pending(let id, _): expect("unconfirmed", id: id, note: SendSettle.unconfirmedNote)
        }
    }
}
