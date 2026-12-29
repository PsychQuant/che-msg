import CheMCPKit
import XCTest
@testable import CheTelegramAllMCPCore
@testable import TelegramAllLib

/// The arguments of the tools that are a `TelegramCall` (PsychQuant/che-msg#216): the same call and the same errors
/// whether the server runs it or hands it over.
final class TelegramCallArgumentsTests: XCTestCase {
    private static let file: Value = .array([.string("/etc/hosts")])

    /// Every tool with the least it takes, and what the defaults make of that.
    static let least: [(tool: String, args: [String: Value], call: TelegramCall)] = [
        ("send_message", ["chat_id": .int(1), "text": "t"],
         .sendMessage(chatId: 1, text: "t", replyToMessageId: nil, timeoutSeconds: 60)),
        ("send_document", ["chat_id": .int(1), "paths": file],
         .sendDocument(chatId: 1, paths: ["/etc/hosts"], caption: nil, replyToMessageId: nil, timeoutSeconds: 300, protectedDirectories: [])),
        ("send_photo", ["chat_id": .int(1), "paths": file],
         .sendPhoto(chatId: 1, paths: ["/etc/hosts"], caption: nil, replyToMessageId: nil, timeoutSeconds: 300, compress: true, protectedDirectories: [])),
        ("edit_message", ["chat_id": .int(1), "message_id": .int(2), "text": "t"], .editMessage(chatId: 1, messageId: 2, text: "t")),
        ("delete_messages", ["chat_id": .int(1), "message_ids": .array([.int(2)])],
         .deleteMessages(chatId: 1, messageIds: [2], revoke: true)),
        ("forward_messages", ["chat_id": .int(1), "from_chat_id": .int(3), "message_ids": .array([.string("2")])],
         .forwardMessages(chatId: 1, fromChatId: 3, messageIds: [2], timeoutSeconds: 60)),
        ("pin_message", ["chat_id": .int(1), "message_id": .int(2)], .pinMessage(chatId: 1, messageId: 2, disableNotification: false)),
        ("unpin_message", ["chat_id": .int(1), "message_id": .int(2)], .unpinMessage(chatId: 1, messageId: 2)),
        ("set_chat_title", ["chat_id": .int(1), "title": "T"], .setChatTitle(chatId: 1, title: "T")),
        ("set_chat_description", ["chat_id": .int(1), "description": ""], .setChatDescription(chatId: 1, description: "")),
        ("mark_as_read", ["chat_id": .int(1), "message_ids": .array([.int(2)])], .markAsRead(chatId: 1, messageIds: [2])),
        ("create_group", ["title": "T", "user_ids": .array([.int(5)])], .createGroup(title: "T", userIds: [5])),
        ("add_chat_member", ["chat_id": .int(1), "user_id": .int(5)], .addChatMember(chatId: 1, userId: 5)),
        ("get_me", [:], .getMe),
        ("get_user", ["user_id": .int(5)], .getUser(userId: 5)),
        ("get_contacts", [:], .getContacts(limit: 200)),
        ("get_chat", ["chat_id": .int(1)], .getChat(chatId: 1)),
        ("get_chat_members", ["chat_id": .int(1)], .getChatMembers(chatId: 1, limit: 200)),
    ]

    func testTheDefaultsOfEachTool() throws {
        for (tool, args, call) in Self.least {
            XCTAssertEqual(try telegramCall(tool: tool, arguments: args), call, tool)
        }
        let others = Set(CheTelegramAllMCPServer.defineTools().map(\.name)).subtracting(Self.least.map(\.tool))
        for tool in others { XCTAssertNil(try telegramCall(tool: tool, arguments: [:]), tool) }
        XCTAssertEqual(others, localReaderTools.union([
            "download_message_media", "auth_set_parameters", "auth_send_phone", "auth_send_code", "auth_send_password",
            "auth_status", "auth_run", "logout",
        ]))
    }

    func testEveryArgumentReachesTheCall() throws {
        let sending: [String: Value] = ["chat_id": "-100", "text": "t", "paths": Self.file, "caption": "c", "reply_to_message_id": .int(7),
                                        "timeout_seconds": .int(9), "compress": false]
        let rows: [(String, [String: Value], TelegramCall)] = [
            ("send_message", sending, .sendMessage(chatId: -100, text: "t", replyToMessageId: 7, timeoutSeconds: 9)),
            ("send_document", sending,
             .sendDocument(chatId: -100, paths: ["/etc/hosts"], caption: "c", replyToMessageId: 7, timeoutSeconds: 9, protectedDirectories: [])),
            ("send_photo", sending,
             .sendPhoto(chatId: -100, paths: ["/etc/hosts"], caption: "c", replyToMessageId: 7, timeoutSeconds: 9, compress: false, protectedDirectories: [])),
            ("delete_messages", ["chat_id": .int(1), "message_ids": .array([.int(2), .int(3)]), "revoke": false],
             .deleteMessages(chatId: 1, messageIds: [2, 3], revoke: false)),
            ("forward_messages", ["chat_id": .int(1), "from_chat_id": .int(3), "message_ids": .array([.int(2)]), "timeout_seconds": .int(9)],
             .forwardMessages(chatId: 1, fromChatId: 3, messageIds: [2], timeoutSeconds: 9)),
            ("pin_message", ["chat_id": .int(1), "message_id": .int(2), "disable_notification": true],
             .pinMessage(chatId: 1, messageId: 2, disableNotification: true)),
            ("get_contacts", ["limit": .int(3)], .getContacts(limit: 3)),
            ("get_chat_members", ["chat_id": .int(1), "limit": .int(3)], .getChatMembers(chatId: 1, limit: 3)),
        ]
        for (tool, args, call) in rows { XCTAssertEqual(try telegramCall(tool: tool, arguments: args), call, tool) }
    }

    /// The texts the tools have always had, and the order in which the arguments are looked at.
    func testAMissingOrWrongArgumentIsNamed() {
        let one: [String: Value] = ["chat_id": .int(1)]
        let rows: [(String, [String: Value], String)] = [
            ("send_message", [:], "chat_id is required"),
            ("send_message", one, "text is required"),
            ("send_message", ["chat_id": .int(1), "text": "t", "timeout_seconds": .int(0)],
             "timeout_seconds must be between 1 and 1800; got 0"),
            ("send_document", one, "paths is required: an array of 1 or more absolute file paths"),
            ("send_photo", ["chat_id": .int(1), "paths": Self.file, "compress": "no"], "compress must be a boolean"),
            ("edit_message", ["chat_id": .int(1), "message_id": .int(2)], "text is required"),
            ("delete_messages", one, "message_ids is required"),
            ("forward_messages", one, "from_chat_id is required"),
            ("pin_message", one, "message_id is required"),
            ("unpin_message", one, "message_id is required"),
            ("set_chat_title", one, "title is required"),
            ("set_chat_description", one, "description is required"),
            ("mark_as_read", ["chat_id": .int(1), "message_ids": .array([.int(1), "x"])], #"message_ids[1] must be an integer; got "x""#),
            ("create_group", ["title": "T"], "user_ids is required"),
            ("add_chat_member", one, "user_id is required"),
            ("get_user", [:], "user_id is required"),
            ("get_contacts", ["limit": .int(0)], "limit must be positive; got 0"),
            ("get_chat", [:], "chat_id is required"),
            ("get_chat_members", ["chat_id": .int(1), "limit": .int(10_001)],
             "limit exceeds 10_000 cap; got 10001. Use pagination instead of a single large request."),
        ]
        for (tool, args, message) in rows {
            XCTAssertThrowsError(try telegramCall(tool: tool, arguments: args), tool) {
                XCTAssertEqual(($0 as? HandlerArgError)?.message, message, tool)
            }
        }
    }
}
