import XCTest
import CheMCPKit
@testable import CheTelegramAllMCPCore
import TelegramAllLib

/// `send_message` and `forward_messages` wait for the send result
/// (PsychQuant/che-msg#130): their `timeout_seconds`, and what their
/// descriptions tell the caller about `status` and `unconfirmed`.
final class SendResultToolsTests: XCTestCase {
    private func tool(_ name: String) throws -> (tool: Tool, properties: [String: Value]) {
        let tool = try XCTUnwrap(CheTelegramAllMCPServer.defineTools().first { $0.name == name }, name)
        guard case .object(let schema) = tool.inputSchema, case .object(let properties)? = schema["properties"] else {
            XCTFail("schema of \(name)")
            return (tool, [:])
        }
        return (tool, properties)
    }

    // spec-example: telegram-all-lib / Send timeout arguments
    func testSendTimeoutArguments() throws {
        XCTAssertEqual(try parseSendWaitSeconds([:]), 60, "absent")
        XCTAssertEqual(try parseSendWaitSeconds(["timeout_seconds": .int(60)]), 60)
        XCTAssertEqual(try parseSendWaitSeconds(["timeout_seconds": .int(1800)]), 1800)
        for bad: Value in [.int(0), .int(1801), .string("ten")] {
            XCTAssertThrowsError(try parseSendWaitSeconds(["timeout_seconds": bad]), "\(bad)") { error in
                XCTAssertTrue("\(error)".contains("timeout_seconds"), "\(error)")
            }
        }
    }

    // spectra-scenario: telegram-all-lib / message_ids is checked before forwarding / Forward ids are read or refused as a whole
    func testForwardIdsAreReadOrRefusedAsAWhole() throws {
        XCTAssertEqual(try requiredInt64List(["message_ids": .array([.int(11), .string("12"), .int(13)])], "message_ids"), [11, 12, 13])
        let refused: [(ids: Value?, names: String)] = [
            (.array([.int(11), .string("12x"), .int(13)]), "message_ids[1]"), (.array([.int(11), .null]), "message_ids[1]"),
            (.array([.double(1.5)]), "message_ids[0]"), (.array([]), "message_ids"), (nil, "message_ids"),
        ]
        for (ids, names) in refused {
            XCTAssertThrowsError(try requiredInt64List(ids.map { ["message_ids": $0] } ?? [:], "message_ids"), "\(String(describing: ids))") { error in
                XCTAssertTrue("\(error)".contains(names), "\(error)")
            }
        }
    }

    func testSendMessageOffersTimeoutAndExplainsTheResult() throws {
        let (tool, properties) = try tool("send_message")
        XCTAssertNotNil(properties["timeout_seconds"])
        let description = try XCTUnwrap(tool.description)
        for phrase in ["status", "unconfirmed", "error"] {
            XCTAssertTrue(description.contains(phrase), phrase)
        }
    }

    func testForwardMessagesOffersTimeoutAndExplainsTheResult() throws {
        let (tool, properties) = try tool("forward_messages")
        XCTAssertNotNil(properties["timeout_seconds"])
        let description = try XCTUnwrap(tool.description)
        for phrase in ["source_message_id", "status", "unconfirmed"] {
            XCTAssertTrue(description.contains(phrase), phrase)
        }
    }
}
