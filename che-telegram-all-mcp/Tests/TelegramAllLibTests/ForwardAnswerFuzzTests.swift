import XCTest
import TDLibKit
@testable import TelegramAllLib

/// Random answers to `forwardMessages` (PsychQuant/che-msg#130), read by the function
/// `TDLibClient.forwardMessages` hands TDLib's answer to. Whatever TDLib answered after
/// accepting the request, there is one entry per requested message, in order, and only a
/// `null` is reported as a message that could not be forwarded.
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

    private enum Item { case null, unreadable, message }

    private static let unreadable = [
        "7", "-1.5", "true", #""text""#, "[]", "[null]", "{}", #"{"id":5}"#, #"{"chat_id":42}"#, #"{"id":"5","chat_id":42}"#,
        #"{"id":5,"chat_id":null}"#, #"{"id":5.5,"chat_id":42}"#, #"{"id":5,"chat_id":42,"sending_state":7}"#,
        #"{"id":5,"chat_id":42,"sending_state":{"@type":"messageSendingStateFailed","error":"x"}}"#,
    ]
    private static let unreadableAnswers = [
        "", "not json", "null", "7", "[]", "{}", #"{"@type":"ok"}"#, #"{"messages":null}"#, #"{"messages":7}"#,
        #"{"messages":{"0":null}}"#, #"{"messages":[null}"#,
    ]
    private static let states = [
        nil, "null", "{}", #"{"@type":"messageSendingStatePending"}"#, #"{"@type":"messageSendingStateFuture"}"#,
        #"{"@type":"messageSendingStateFailed","error":{"@type":"error","code":400,"message":"X"}}"#,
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
                switch Int.random(in: 0..<4, using: &random) {
                case 0: items.append(.null); texts.append("null")
                case 1: items.append(.unreadable); texts.append(Self.unreadable.randomElement(using: &random)!)
                default:
                    let id = Int64(1000 + position)
                    var text = Bool.random(using: &random)
                        ? full.replacingOccurrences(of: "900001", with: "\(id)") : #"{"id":\#(id),"chat_id":42}"#
                    if let state = Self.states.randomElement(using: &random)! { text = String(text.dropLast()) + #","sending_state":\#(state)}"# }
                    items.append(.message); texts.append(text)
                    let outcomes: [SendOutcome?] = [nil, .sent(messageId: id + 5000), .failed(code: 403, message: "Y"), .deleted]
                    if let outcome = outcomes.randomElement(using: &random)! {
                        await waiter.record(outcome, for: SendKey(chatId: 42, messageId: id))
                    }
                }
            }
            var answer = #"{"@type":"messages","messages":["# + texts.joined(separator: ",") + "]}"
            if Int.random(in: 0..<8, using: &random) == 0 {
                answer = Self.unreadableAnswers.randomElement(using: &random)!
                items = []
            }
            let label = "seed \(seed), round \(round), ids \(sourceIds), answer \(answer)"

            let entries = await ForwardResult.report(
                answer: Data(answer.utf8), sourceIds: sourceIds, waiter: waiter,
                timeout: .milliseconds(1), fields: { _ in ["text": "content"] })

            XCTAssertEqual(entries.map { $0["source_message_id"] as? Int64 }, sourceIds, label)
            for (position, entry) in entries.enumerated() {
                let item = items.count == sourceIds.count ? items[position] : .unreadable
                let status = entry["status"] as? String ?? "none"
                XCTAssertTrue(["sent", "failed", "deleted", "unconfirmed"].contains(status), label)
                let message = (entry["error"] as? [String: Any])?["message"] as? String
                XCTAssertEqual(message == ForwardResult.notForwardedMessage, item == .null, label)
                XCTAssertEqual(entry["note"] as? String == ForwardResult.unreadableNote, item == .unreadable, label)
                XCTAssertEqual(status == "failed", message != nil, label)
                XCTAssertEqual(status == "unconfirmed", entry["note"] != nil, label)
                if entry["text"] != nil { XCTAssertEqual(status, "sent", label) }
                if status == "sent" { XCTAssertNotNil(entry["id"], label) }
            }
            if testRun?.failureCount ?? 0 > 0 { return }
        }
    }
}
