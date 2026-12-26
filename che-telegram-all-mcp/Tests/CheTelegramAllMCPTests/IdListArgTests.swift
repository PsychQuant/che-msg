import XCTest
import MCP
@testable import CheTelegramAllMCPCore

/// `delete_messages`, `mark_as_read` and `create_group` read their id lists as a whole
/// (PsychQuant/che-msg#177): an item that was not an integer used to be dropped without a word,
/// and the rest was deleted, marked or invited.
final class IdListArgTests: XCTestCase {
    // spectra-scenario: telegram-all-lib / One item is not an integer / id lists
    func testAListIsReadOrRefusedAsAWhole() throws {
        XCTAssertEqual(try requiredInt64List(["user_ids": .array([.int(11), .string("12"), .double(13.0)])], "user_ids"), [11, 12, 13])
        let refused: [(list: Value?, message: String)] = [
            (.array([.int(11), .string("12x"), .int(13)]), #"user_ids[1] must be an integer; got "12x""#),
            (.array([.int(11), .null]), "user_ids[1] must be an integer"),
            (.array([.double(1.5)]), "user_ids[0] must be an integer"),
            (.array([.bool(true)]), "user_ids[0] must be an integer"),
            (.array([]), "user_ids is required"),
            (.string("11"), "user_ids must be a list of integers"),
            (.null, "user_ids is required"),
            (nil, "user_ids is required"),
        ]
        for (list, message) in refused {
            XCTAssertThrowsError(try requiredInt64List(list.map { ["user_ids": $0] } ?? [:], "user_ids"), message) { error in
                XCTAssertEqual((error as? HandlerArgError)?.message, message)
            }
        }
    }

    /// #188: the error names the argument that is missing.
    func testCreateGroupNeedsATitle() throws {
        let ids: Value = .array([.int(11)])
        for args in [["user_ids": ids], ["user_ids": ids, "title": .null], ["user_ids": ids, "title": .int(5)]] {
            XCTAssertThrowsError(try parseCreateGroupArgs(args)) { error in
                XCTAssertEqual((error as? HandlerArgError)?.message, "title is required")
            }
        }
        let group = try parseCreateGroupArgs(["title": "Trip", "user_ids": ids])
        XCTAssertEqual(group.title, "Trip")
        XCTAssertEqual(group.userIds, [11])
        XCTAssertThrowsError(try parseCreateGroupArgs(["title": "Trip", "user_ids": .array([.string("12x")])]))
    }

    /// Without TDLib, that the tools read their lists this way, and before their request, can only
    /// be read in the source.
    func testTheToolsReadTheirListsBeforeTheRequest() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/CheTelegramAllMCPCore/Server.swift"), encoding: .utf8)
        let cases = source.components(separatedBy: "\n            case \"")
        for (tool, key) in [("delete_messages", "message_ids"), ("mark_as_read", "message_ids"),
                            ("forward_messages", "message_ids")] {
            let handler = try XCTUnwrap(cases.first { $0.hasPrefix("\(tool)\":\n") }, tool)
            let reading = try XCTUnwrap(handler.range(of: "try requiredInt64List(args, \"\(key)\")"), "\(tool) reads \(key)")
            let request = try XCTUnwrap(handler.range(of: "await tdlib."), tool)
            XCTAssertLessThan(reading.lowerBound, request.lowerBound, tool)
        }
        let group = try XCTUnwrap(cases.first { $0.hasPrefix("create_group\":\n") })
        XCTAssertLessThan(try XCTUnwrap(group.range(of: "try parseCreateGroupArgs(args)")).lowerBound,
                          try XCTUnwrap(group.range(of: "await tdlib.")).lowerBound)
    }
}
