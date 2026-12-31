import XCTest
import TelegramAllLib
@testable import CheTelegramAllMCPCore

final class CheTelegramAllMCPTests: XCTestCase {

    // MARK: - Tool Definition Tests

    func testToolCount() {
        let tools = CheTelegramAllMCPServer.defineTools()
        XCTAssertEqual(tools.count, 32)
    }

    /// The READMEs and the plugin's two descriptions state how many tools the
    /// server has; each must say the number it registers (the package README
    /// and both descriptions said 30 after #116 made it 32; #160).
    func testDocumentsStateTheNumberOfRegisteredTools() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let count = CheTelegramAllMCPServer.defineTools().count
        for (file, statement) in [
            ("che-telegram-all-mcp/README.md", "# MCP Server (\(count) tools + dispatch)"),
            ("README.md", "CheTelegramAllMCP/          #   MCP Server (\(count) tools)"),
            ("plugins/che-telegram-mcp/README.md", "### `telegram-all` (Personal Account, TDLib) — \(count) tools"),
            ("plugins/che-telegram-mcp/.claude-plugin/plugin.json", "telegram-all \(count) 個工具"),
            (".claude-plugin/marketplace.json", "telegram-all \(count) 個工具"),
        ] {
            let text = try String(contentsOf: repository.appendingPathComponent(file), encoding: .utf8)
            XCTAssertTrue(text.contains(statement), "\(file) does not say: \(statement)")
        }
    }

    func testAllExpectedToolsExist() {
        let tools = CheTelegramAllMCPServer.defineTools()
        let names = Set(tools.map(\.name))

        let expected: Set<String> = [
            // Auth
            "auth_set_parameters", "auth_send_phone", "auth_send_code",
            "auth_send_password", "auth_status", "auth_run", "logout",
            // User
            "get_me", "get_user", "get_contacts",
            // Chats
            "get_chats", "get_chat", "search_chats",
            // Messages
            "get_chat_history", "send_message", "edit_message",
            "delete_messages", "forward_messages", "search_messages",
            // Group
            "get_chat_members", "pin_message", "unpin_message",
            "set_chat_title", "set_chat_description",
            "create_group", "add_chat_member",
            // Read state
            "mark_as_read",
            // History export
            "dump_chat_to_markdown",
            // Archive (#69)
            "archive_chat_to_markdown", "download_message_media",
            // File sending (#116)
            "send_document", "send_photo",
        ]

        XCTAssertEqual(names, expected, "Tool set mismatch")
    }

    func testToolsHaveDescriptions() {
        let tools = CheTelegramAllMCPServer.defineTools()
        for tool in tools {
            XCTAssertFalse(
                (tool.description ?? "").isEmpty,
                "\(tool.name) missing description"
            )
        }
    }

    // spectra-scenario: telegram-history-export / Tool list names the field / both reading tools describe content_type
    func testReadingToolsDescribeContentType() throws {
        for name in ["get_chat_history", "search_messages"] {
            let tool = try XCTUnwrap(CheTelegramAllMCPServer.defineTools().first { $0.name == name })
            let description = try XCTUnwrap(tool.description)
            XCTAssertTrue(description.contains("content_type"), description)
            XCTAssertTrue(description.contains("type other"), description)
        }
    }

    // spectra-scenario: telegram-history-export / Tool list names the reply / both reading tools describe reply_to
    func testReadingToolsDescribeReplies() throws {
        let tools = CheTelegramAllMCPServer.defineTools()
        let cache = "Local-cache answers never have reply_to, so a message in them can be a reply."
        for name in ["get_chat_history", "search_messages"] {
            let description = try XCTUnwrap(tools.first { $0.name == name }?.description)
            XCTAssertTrue(description.contains("reply_to"), description)
            XCTAssertTrue(description.contains(cache), description)
            for part in ["message_id", "chat_id", "quote", "story", "left out"] { XCTAssertTrue(description.contains(part), part) }
        }
        for name in ["get_chats", "search_chats", "get_chat"] {
            let description = try XCTUnwrap(tools.first { $0.name == name }?.description)
            XCTAssertTrue(description.contains("When that message is a reply it has reply_to"), name)
            // `get_chat` is never answered from the cache.
            XCTAssertEqual(description.contains(cache), name != "get_chat", name)
        }
        let history = try XCTUnwrap(tools.first { $0.name == "get_chat_history" })
        let format = history.inputSchema.objectValue?["properties"]?.objectValue?["format"]?.objectValue?["description"]?.stringValue
        for part in ["in>123", "in>chat/123", "in>?", "in>story", "after the space is part of the message"] {
            XCTAssertTrue(try XCTUnwrap(format).contains(part), part)
        }
    }

    /// #189: the archive and the dump say that unsent messages are left out.
    func testArchiveAndDumpDescribeUnsentMessages() throws {
        for name in ["archive_chat_to_markdown", "dump_chat_to_markdown"] {
            let tool = try XCTUnwrap(CheTelegramAllMCPServer.defineTools().first { $0.name == name })
            XCTAssertTrue(try XCTUnwrap(tool.description).contains("unsent_messages_skipped"), name)
        }
    }

    func testToolsHaveInputSchema() {
        let tools = CheTelegramAllMCPServer.defineTools()
        for tool in tools {
            XCTAssertNotNil(tool.inputSchema, "\(tool.name) missing inputSchema")
        }
    }

    // MARK: - Server Init

    func testServerInitSucceeds() async throws {
        let server = try await CheTelegramAllMCPServer()
        XCTAssertNotNil(server)
    }

    /// Scenario "Server starts without holding TDLib" (telegram-tdlib-lifecycle;
    /// PsychQuant/che-msg#58): after startup no TDLib client exists and the
    /// TDLib lock is free.
    func testServerStartsWithoutOpeningOrLockingTDLib() async throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("server-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = try await CheTelegramAllMCPServer(lock: TDLibProcessLock(cacheDirectory: cache, pid: getpid()),
                                                       idleTimeout: 600,
                                                       chatCache: ChatCacheStore(root: cache.appendingPathComponent(".che-msg")))
        let isOpen = await server.isTDLibOpen
        XCTAssertFalse(isOpen)
        let fd = open(cache.appendingPathComponent("che-telegram-all-mcp.tdlib.lock").path, O_RDWR | O_CREAT, 0o600)
        defer { close(fd) }
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0, "the server must not hold the TDLib lock at startup")
    }
}
