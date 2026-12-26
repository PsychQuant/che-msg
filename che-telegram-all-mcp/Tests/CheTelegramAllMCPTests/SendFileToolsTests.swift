import XCTest
import CheMCPKit
@testable import CheTelegramAllMCPCore
import TelegramAllLib

/// The `send_document` / `send_photo` tools (PsychQuant/che-msg#116): their
/// definitions, and the arguments refused before any file is read.
final class SendFileToolsTests: XCTestCase {
    private func schema(_ name: String) throws -> (tool: Tool, properties: [String: Value], required: [String]) {
        let tool = try XCTUnwrap(CheTelegramAllMCPServer.defineTools().first { $0.name == name }, name)
        guard case .object(let schema) = tool.inputSchema,
              case .object(let properties)? = schema["properties"],
              case .array(let required)? = schema["required"] else {
            XCTFail("schema of \(name)")
            return (tool, [:], [])
        }
        return (tool, properties, required.compactMap(\.stringValue))
    }

    // spec-example: telegram-file-sending / Tool list includes both file-sending tools
    func testToolListIncludesBothFileSendingTools() throws {
        for name in ["send_document", "send_photo"] {
            let (tool, properties, required) = try schema(name)
            XCTAssertEqual(Set(required), ["chat_id", "paths"], name)
            for key in ["chat_id", "paths", "caption", "reply_to_message_id", "timeout_seconds"] {
                XCTAssertNotNil(properties[key], "\(name).\(key)")
            }
            XCTAssertTrue(tool.description?.contains("cannot be recalled") == true, name)
        }
        XCTAssertNotNil(try schema("send_photo").properties["compress"])
        XCTAssertNil(try schema("send_document").properties["compress"])
    }

    // spec-example: telegram-file-sending / Timeout outside 1 to 1800 is refused
    func testTimeoutOutside1To1800IsRefused() throws {
        let base: [String: Value] = ["chat_id": .int(42), "paths": .array([.string("/tmp/a.pdf")])]
        for bad in [0, 1801] {
            var args = base
            args["timeout_seconds"] = .int(bad)
            XCTAssertThrowsError(try parseSendFilesArgs(args, photo: false), "\(bad)") { error in
                XCTAssertTrue("\(error)".contains("timeout_seconds"), "\(error)")
            }
        }
        var args = base
        args["timeout_seconds"] = .int(300)
        XCTAssertEqual(try parseSendFilesArgs(args, photo: false).timeoutSeconds, 300)
        XCTAssertEqual(try parseSendFilesArgs(base, photo: false).timeoutSeconds, 300, "default")
    }

    func testPathsMustBeANonEmptyArrayOfStrings() {
        for paths: Value? in [nil, .array([]), .string("/tmp/a.pdf"), .array([.int(1)])] {
            var args: [String: Value] = ["chat_id": .int(42)]
            args["paths"] = paths
            XCTAssertThrowsError(try parseSendFilesArgs(args, photo: false), "\(String(describing: paths))") { error in
                XCTAssertTrue("\(error)".contains("paths"), "\(error)")
            }
        }
    }

    func testSendPhotoCompressesUnlessTold() throws {
        let base: [String: Value] = ["chat_id": .int(42), "paths": .array([.string("/tmp/a.png")]),
                                     "caption": .string("報告"), "reply_to_message_id": .int(9)]
        let parsed = try parseSendFilesArgs(base, photo: true)
        XCTAssertEqual(parsed.kind, .photo(compress: true))
        XCTAssertEqual(parsed.caption, "報告")
        XCTAssertEqual(parsed.replyToMessageId, 9)
        XCTAssertEqual(parsed.paths, ["/tmp/a.png"])
        var raw = base
        raw["compress"] = .bool(false)
        XCTAssertEqual(try parseSendFilesArgs(raw, photo: true).kind, .photo(compress: false))
        XCTAssertEqual(try parseSendFilesArgs(base, photo: false).kind, .document)
        raw["compress"] = .string("no")
        XCTAssertThrowsError(try parseSendFilesArgs(raw, photo: true))
    }

    /// The plugin README, from this file's location in the repository.
    private static let pluginDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("plugins/che-telegram-mcp")

    // spec-example: telegram-file-sending / README ask-rule list names both file-sending tools
    func testREADMEAskRuleListNamesBothFileSendingTools() throws {
        let readme = try String(contentsOf: Self.pluginDirectory.appendingPathComponent("README.md"), encoding: .utf8)
        for tool in ["send_document", "send_photo"] {
            XCTAssertTrue(readme.contains("mcp__plugin_che-telegram-mcp_telegram-all__" + tool), tool)
        }
        let skill = try String(contentsOf: Self.pluginDirectory.appendingPathComponent("skills/send/SKILL.md"), encoding: .utf8)
        XCTAssertTrue(skill.contains("send_document") && skill.contains("send_photo"))
        XCTAssertFalse(skill.contains("telegram-all__send_document") || skill.contains("telegram-all__send_photo"),
                       "the send skill must not pre-approve the file-sending tools")
    }

    func testARefusedPathNamesThePathAndTheReason() {
        let result = toolErrorResult(SendFileCheckError(path: "/tmp/x/.ssh/id", reason: .inProtectedDirectory))
        guard case .text(let text, _, _)? = result.content.first else { return XCTFail("\(result)") }
        XCTAssertEqual(text, "Error: in a protected directory: /tmp/x/.ssh/id")
        XCTAssertEqual(result.isError, true)
    }
}
