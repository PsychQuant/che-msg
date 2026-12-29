import XCTest
@testable import TelegramAllLib

/// The tools that need nothing but TDLib and typed fields, as values that can cross the socket of the sync process
/// (PsychQuant/che-msg#216).
final class TelegramCallTests: XCTestCase {
    /// One of each case: the tool, the call, and what the client is asked for.
    static let samples: [(tool: String, call: TelegramCall, asked: String)] = [
        ("send_message", .sendMessage(chatId: -100, text: "one\ntwo", replyToMessageId: 7, timeoutSeconds: 60),
         "sendMessage -100 one\ntwo 7 60.0 seconds"),
        ("send_document", .sendDocument(chatId: 1, paths: ["/etc/hosts"], caption: "c", replyToMessageId: nil, timeoutSeconds: 300, protectedDirectories: []),
         "sendFiles 1 [\"/etc/hosts\"] document c nil 300.0 seconds"),
        ("send_photo", .sendPhoto(chatId: 1, paths: ["/etc/hosts"], caption: nil, replyToMessageId: 8, timeoutSeconds: 1800, compress: false, protectedDirectories: []),
         "sendFiles 1 [\"/etc/hosts\"] photo(compress: false) nil 8 1800.0 seconds"),
        ("edit_message", .editMessage(chatId: 1, messageId: 2, text: "t"), "editMessage 1 2 t"),
        ("delete_messages", .deleteMessages(chatId: 1, messageIds: [2, 3], revoke: false), "deleteMessages 1 [2, 3] false"),
        ("forward_messages", .forwardMessages(chatId: 1, fromChatId: 4, messageIds: [2], timeoutSeconds: 1), "forwardMessages 1 4 [2] 1.0 seconds"),
        ("pin_message", .pinMessage(chatId: 1, messageId: 2, disableNotification: true), "pinMessage 1 2 true"),
        ("unpin_message", .unpinMessage(chatId: 1, messageId: 2), "unpinMessage 1 2"),
        ("set_chat_title", .setChatTitle(chatId: 1, title: "T"), "setChatTitle 1 T"),
        ("set_chat_description", .setChatDescription(chatId: 1, description: "D"), "setChatDescription 1 D"),
        ("mark_as_read", .markAsRead(chatId: 1, messageIds: [2]), "markAsRead 1 [2]"),
        ("create_group", .createGroup(title: "T", userIds: [5, 6]), "createGroup T [5, 6]"),
        ("add_chat_member", .addChatMember(chatId: 1, userId: 5), "addChatMember 1 5"),
        ("get_me", .getMe, "getMe"),
        ("get_user", .getUser(userId: 5), "getUser 5"),
        ("get_contacts", .getContacts(limit: 200), "getContacts 200"),
        ("get_chat", .getChat(chatId: 1), "getChat 1"),
        ("get_chat_members", .getChatMembers(chatId: 1, limit: 10_000), "getChatMembers 1 10000"),
    ]

    func testEachCallKeepsItsFieldsAsJSON() throws {
        for (tool, call, _) in Self.samples {
            let line = try jsonLine(call)
            XCTAssertEqual(try decoded(TelegramCall.self, from: line).checked(), call, tool)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: line) as? [String: Any])
            XCTAssertEqual(object.keys.sorted(), [tool], "the case has the name of the tool")
        }
    }

    func testEachCallAsksTheClientForItsToolOnce() async throws {
        for (tool, call, asked) in Self.samples {
            let client = CallRecorder()
            let answer = try await call.run(on: client)
            XCTAssertEqual(client.asked, [asked], tool)
            guard asked.hasPrefix("sendFiles") else {
                XCTAssertEqual(answer, "answer to \(asked)", tool)
                continue
            }
            XCTAssertTrue(answer.contains(#""unconfirmed":1"#), "the report as JSON: \(answer)")
        }
    }

    func testABrokenRuleIsNamed() {
        let timeout = "timeout_seconds must be between 1 and 1800; got "
        let ids = "message_ids is required"
        let paths = "paths is required: an array of 1 or more absolute file paths"
        let broken: [(TelegramCall, String)] = [
            (.sendMessage(chatId: 1, text: "t", replyToMessageId: nil, timeoutSeconds: 0), timeout + "0"),
            (.forwardMessages(chatId: 1, fromChatId: 2, messageIds: [3], timeoutSeconds: 1801), timeout + "1801"),
            (.sendDocument(chatId: 1, paths: ["/a"], caption: nil, replyToMessageId: nil, timeoutSeconds: -1, protectedDirectories: []), timeout + "-1"),
            (.sendPhoto(chatId: 1, paths: ["/a"], caption: nil, replyToMessageId: nil, timeoutSeconds: 1801, compress: true, protectedDirectories: []), timeout + "1801"),
            (.sendDocument(chatId: 1, paths: [], caption: nil, replyToMessageId: nil, timeoutSeconds: 1, protectedDirectories: []), paths),
            (.sendPhoto(chatId: 1, paths: [], caption: nil, replyToMessageId: nil, timeoutSeconds: 1, compress: true, protectedDirectories: []), paths),
            (.forwardMessages(chatId: 1, fromChatId: 2, messageIds: [], timeoutSeconds: 1), ids),
            (.deleteMessages(chatId: 1, messageIds: [], revoke: true), ids),
            (.markAsRead(chatId: 1, messageIds: []), ids),
            (.createGroup(title: "T", userIds: []), "user_ids is required"),
            (.getContacts(limit: 0), "limit must be positive; got 0"),
            (.getChatMembers(chatId: 1, limit: 10_001),
             "limit exceeds 10_000 cap; got 10001. Use pagination instead of a single large request."),
        ]
        for (call, message) in broken {
            XCTAssertThrowsError(try call.checked(), message) {
                XCTAssertEqual($0.localizedDescription, message)
            }
        }
    }

    /// The process looks at the files itself: other programs of the user can write to the socket too.
    func testFilesAreCheckedBeforeTheClientIsAsked() async throws {
        for path in ["relative.txt", "/nowhere-\(UUID().uuidString)", NSHomeDirectory() + "/.ssh"] {
            let client = CallRecorder()
            let call = TelegramCall.sendDocument(chatId: 1, paths: ["/etc/hosts", path], caption: nil, replyToMessageId: nil, timeoutSeconds: 1, protectedDirectories: [])
            do {
                _ = try await call.run(on: client)
                XCTFail("\(path) was sent")
            } catch { XCTAssertEqual((error as? SendFileCheckError)?.path, path, "\(error)") }
            XCTAssertEqual(client.asked, [])
        }
    }

    /// The directories of the call are added to the rules and take none away.
    func testTheDirectoriesOfACallOnlyForbid() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.txt").path
        try Data("a".utf8).write(to: URL(fileURLWithPath: file))
        func check(_ path: String, _ directories: [String]) throws {
            for call in [TelegramCall.sendDocument(chatId: 1, paths: [path], caption: nil, replyToMessageId: nil, timeoutSeconds: 1,
                                                   protectedDirectories: directories),
                         .sendPhoto(chatId: 1, paths: [path], caption: nil, replyToMessageId: nil, timeoutSeconds: 1, compress: true,
                                    protectedDirectories: directories)] {
                try decoded(TelegramCall.self, from: try jsonLine(call)).checkedFiles()
            }
        }
        XCTAssertNoThrow(try check(file, []))
        XCTAssertNoThrow(try check(file, [folder.path + "-other"]))
        XCTAssertThrowsError(try check(file, [folder.path]))
        XCTAssertThrowsError(try check(NSHomeDirectory() + "/.ssh", [folder.path]), "its own rules stay")
    }

    func testTheSessionNamesItsDirectoryResolved() {
        XCTAssertEqual(SendFileCheck.sessionProtectedDirectories(environment: [:]), [])
        XCTAssertEqual(SendFileCheck.sessionProtectedDirectories(environment: ["GH_CONFIG_DIR": ""]), [])
        XCTAssertEqual(SendFileCheck.sessionProtectedDirectories(environment: ["GH_CONFIG_DIR": "/tmp/gh-x"]), ["/private/tmp/gh-x"])
        XCTAssertEqual(SendFileCheck.sessionProtectedDirectories(environment: ["GH_CONFIG_DIR": "gh-x"]).first?.hasSuffix("/gh-x"), true)
    }

    func testOnlyFiveCallsChangeNothing() {
        XCTAssertEqual(Self.samples.filter { !$0.call.changesTelegram }.map(\.tool),
                       ["get_me", "get_user", "get_contacts", "get_chat", "get_chat_members"])
    }
}

/// Writes down what it is asked for, and answers with it.
final class CallRecorder: TelegramCallClient, @unchecked Sendable {
    private(set) var asked: [String] = []
    private func answer(_ parts: Any?...) -> String {
        let line = parts.map { $0.map { "\($0)" } ?? "nil" }.joined(separator: " ")
        asked.append(line)
        return "answer to \(line)"
    }

    func sendMessage(chatId: Int64, text: String, replyToMessageId: Int64?, timeout: Duration) async throws -> String {
        answer("sendMessage", chatId, text, replyToMessageId, timeout)
    }
    func sendFiles(chatId: Int64, files: [CheckedFile], kind: SendKind, caption: String?, replyToMessageId: Int64?,
                   timeout: Duration) async throws -> SendReport {
        _ = answer("sendFiles", chatId, files.map(\.path), kind, caption, replyToMessageId, timeout)
        return SendReport.make(chatId: chatId, files: files.enumerated().map {
            PlannedFile(index: $0, path: $1.path, resolvedPath: $1.resolvedPath, form: .document, image: nil, caption: nil,
                        fallbackReason: nil)
        }, outcomes: [:])
    }
    func editMessage(chatId: Int64, messageId: Int64, text: String) async throws -> String { answer("editMessage", chatId, messageId, text) }
    func deleteMessages(chatId: Int64, messageIds: [Int64], revoke: Bool) async throws -> String {
        answer("deleteMessages", chatId, messageIds, revoke)
    }
    func forwardMessages(chatId: Int64, fromChatId: Int64, messageIds: [Int64], timeout: Duration) async throws -> String {
        answer("forwardMessages", chatId, fromChatId, messageIds, timeout)
    }
    func pinMessage(chatId: Int64, messageId: Int64, disableNotification: Bool) async throws -> String {
        answer("pinMessage", chatId, messageId, disableNotification)
    }
    func unpinMessage(chatId: Int64, messageId: Int64) async throws -> String { answer("unpinMessage", chatId, messageId) }
    func setChatTitle(chatId: Int64, title: String) async throws -> String { answer("setChatTitle", chatId, title) }
    func setChatDescription(chatId: Int64, description: String) async throws -> String { answer("setChatDescription", chatId, description) }
    func markAsRead(chatId: Int64, messageIds: [Int64]) async throws -> String { answer("markAsRead", chatId, messageIds) }
    func createGroup(title: String, userIds: [Int64]) async throws -> String { answer("createGroup", title, userIds) }
    func addChatMember(chatId: Int64, userId: Int64) async throws -> String { answer("addChatMember", chatId, userId) }
    func getMe() async throws -> String { answer("getMe") }
    func getUser(userId: Int64) async throws -> String { answer("getUser", userId) }
    func getContacts(limit: Int) async throws -> String { answer("getContacts", limit) }
    func getChat(chatId: Int64) async throws -> String { answer("getChat", chatId) }
    func getChatMembers(chatId: Int64, limit: Int) async throws -> String { answer("getChatMembers", chatId, limit) }
}
