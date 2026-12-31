import XCTest
import CheMCPKit
import TelegramAllLib
@testable import CheTelegramAllMCPCore

/// "`get_chat_history` line format" (telegram-history-export; PsychQuant/che-msg#100). The history is
/// given as the JSON both modes answer with, and TDLib is played by a stand-in that counts lookups.
/// Synthetic messages only.
final class HistoryLinesTests: XCTestCase {
    /// Stands in for TDLib: knows the chats and users it is given and counts what it is asked for.
    private final class Source: MarkdownExportSource {
        struct NotFound: Error {}
        var chats: [Int64: [String: Any]] = [:]
        var users: [Int64: [String: Any]] = [:]
        private(set) var chatLookups: [Int64] = []
        private(set) var userLookups: [Int64] = []

        func getChat(chatId: Int64) async throws -> String {
            chatLookups.append(chatId)
            return try json(chats[chatId])
        }
        func getUser(userId: Int64) async throws -> String {
            userLookups.append(userId)
            return try json(users[userId])
        }
        func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                            sinceDate: Date?, untilDate: Date?) async throws -> String { throw NotFound() }
        private func json(_ object: [String: Any]?) throws -> String {
            guard let object else { throw NotFound() }
            return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        }
    }

    private let dailyNews: Int64 = -1_000_000_000_043

    private func source(chat: Int64, type: String?) -> Source {
        let source = Source()
        source.chats[chat] = type.map { ["id": chat, "title": "This chat", "type": $0] } ?? ["id": chat]
        source.chats[dailyNews] = ["id": dailyNews, "title": "Daily News", "type": "channel"]
        source.users = [
            1001: ["first_name": "Ada", "last_name": "Lovelace"], 1002: ["first_name": "Bob", "last_name": "Chen"],
            1003: ["first_name": "Bob", "last_name": "Chen"], 1004: ["first_name": "", "last_name": ""],
            1006: ["first_name": "Bob", "last_name": "Chen (1002)"],
        ]
        return source
    }

    private func message(_ id: Int64, date: Int? = 1_760_000_000, user: Int64? = nil, senderChat: Int64? = nil,
                         out: Bool? = false, _ fields: [String: Any]) -> [String: Any] {
        var message: [String: Any] = ["id": id, "chat_id": 4_242_424]
        if let date { message["date"] = date }
        if let out { message["is_outgoing"] = out }
        if let user { message["sender"] = ["type": "user", "user_id": user] }
        if let senderChat { message["sender"] = ["type": "chat", "chat_id": senderChat] }
        return message.merging(fields) { $1 }
    }

    private func text(_ text: String) -> [String: Any] { ["type": "text", "text": text] }

    private func json(_ messages: [[String: Any]]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: messages), as: UTF8.self)
    }

    /// The first content item of a call for `chat` whose history is `messages`.
    private func answer(_ messages: [[String: Any]], chat: Int64, from source: Source,
                        format: Value? = .string("lines"), offset: String? = "+08:00") async throws -> String {
        try await answer(json: json(messages), chat: chat, from: source, format: format, offset: offset)
    }

    private func answer(json: String, chat: Int64, from source: Source,
                        format: Value? = .string("lines"), offset: String? = "+08:00") async throws -> String {
        var args: [String: Value] = ["chat_id": .int(Int(chat))]
        args["format"] = format
        if let offset { args["utc_offset"] = .string(offset) }
        let parsed = try parseGetChatHistoryArgs(args)
        return try await historyAnswer(json, parsed) {
            try await source.senderContext(chatId: chat, userIds: $0, chatIds: $1)
        }
    }

    // MARK: - Examples of the requirement

    // spectra-scenario: telegram-history-export / Default format is unchanged / JSON is passed through
    func testJSONIsPassedThrough() async throws {
        // Spacing and key order no serializer here would write: only the same string is equal.
        let history = #"[ {"text":"a\/b", "id":1,"type":"text","sender":{"user_id":1001,"type":"user"}} ]"#
        let source = source(chat: -42, type: "basic_group")
        for format in [nil, .null, .string("json")] as [Value?] {
            let answer = try await answer(json: history, chat: -42, from: source, format: format, offset: nil)
            XCTAssertEqual(answer, history)
        }
        XCTAssertEqual(source.chatLookups + source.userLookups, [])
    }

    // spectra-scenario: telegram-history-export / A failed file in the history / sending states
    func testLinesTellWhatWasNotSent() async throws {
        func message(_ state: String?, out: Bool = true) -> [String: Any] {
            self.message(5_242_880, user: 1000, out: out, text("a")).merging(state.map { ["sending_state": $0] } ?? [:]) { $1 }
        }
        // In a group, where a received message names its sender: an unsent one does not.
        let source = source(chat: -42, type: "basic_group")
        for (state, direction) in [(nil, "out"), ("pending", "out-pending"), ("failed", "out-failed")] {
            let answer = try await answer([message(state)], chat: -42, from: source)
            XCTAssertEqual(answer, "5242880 2025-10-09T16:53:20+08:00 \(direction) a")
        }
        // The local cache stores what you send to yourself as not outgoing.
        let own = try await answer([message("failed", out: false)], chat: -42, from: source)
        XCTAssertEqual(own, "5242880 2025-10-09T16:53:20+08:00 out-failed a")
        XCTAssertEqual(source.userLookups, [])
    }

    // spectra-scenario: telegram-history-export / A reply names its message / marks after the direction
    func testAReplyIsMarkedAfterTheDirection() async throws {
        let same: [String: Any] = ["type": "message", "message_id": 5_242_880, "chat_id": 777]
        let rows: [(reply: [String: Any]?, out: Bool, state: String?, direction: String)] = [
            (nil, false, nil, "in"),
            (same, false, nil, "in>5242880"),
            (same.merging(["quote": "these two"]) { $1 }, true, nil, "out>5242880"),
            (same, true, "failed", "out-failed>5242880"),
            (["type": "message", "message_id": 1_048_576, "chat_id": dailyNews], false, nil, "in>-1000000000043/1048576"),
            (["type": "message"], false, nil, "in>?"),
            (["type": "story", "story_id": 7, "story_poster_chat_id": 1001], false, nil, "in>story"),
        ]
        for row in rows {
            var fields = text("a")
            fields["chat_id"] = 777
            fields["reply_to"] = row.reply
            fields["sending_state"] = row.state
            let answer = try await answer([message(6_291_456, user: 1001, out: row.out, fields)], chat: 777,
                                          from: source(chat: 777, type: "private"))
            XCTAssertEqual(answer, "6291456 2025-10-09T16:53:20+08:00 \(row.direction) a")
        }
    }

    // spectra-scenario: telegram-history-export / A reply names its message / a text that looks like a mark
    func testATextCannotImitateTheMark() async throws {
        var reply = text(">1 b")
        reply["chat_id"] = 777
        reply["reply_to"] = ["type": "message", "message_id": 5_242_880, "chat_id": 777]
        let answer = try await answer([message(6_291_456, user: 777, text(">5242880 a")), message(7_340_032, user: 777, reply)],
                                      chat: 777, from: source(chat: 777, type: "private"))
        XCTAssertEqual(answer, """
            6291456 2025-10-09T16:53:20+08:00 in >5242880 a
            7340032 2025-10-09T16:53:20+08:00 in>5242880 >1 b
            """)
    }

    // spectra-scenario: telegram-history-export / Private chat as lines / three messages in private chat 777
    func testPrivateChatLines() async throws {
        let answer = try await answer([
            message(7_340_032, date: 1_760_172_800, user: 1000, out: true, text("see you\nbye")),
            message(6_291_456, date: 1_760_086_400, user: 777, ["type": "photo", "caption": "lunch"]),
            message(5_242_880, user: 777, text("hello")),
        ], chat: 777, from: source(chat: 777, type: "private"))
        XCTAssertEqual(answer, #"""
            7340032 2025-10-11T16:53:20+08:00 out see you\nbye
            6291456 2025-10-10T16:53:20+08:00 in [photo] lunch
            5242880 2025-10-09T16:53:20+08:00 in hello
            """#)
    }

    // spectra-scenario: telegram-history-export / Group chat as lines / basic group -42
    func testGroupLinesNameTheirSenders() async throws {
        let answer = try await answer([
            message(3_145_728, date: 1_760_000_200, user: 1000, out: true, text("ok")),
            message(2_097_152, date: 1_760_000_100, user: 1002, text("bye")),
            message(1_048_576, user: 1001, text("hello there")),
        ], chat: -42, from: source(chat: -42, type: "basic_group"))
        XCTAssertEqual(answer, #"""
            senders: {"Ada Lovelace":1001,"Bob Chen":1002}
            3145728 2025-10-09T16:56:40+08:00 out ok
            2097152 2025-10-09T16:55:00+08:00 in Bob Chen: bye
            1048576 2025-10-09T16:53:20+08:00 in Ada Lovelace: hello there
            """#)
    }

    // spectra-scenario: telegram-history-export / Group chat as lines / display names
    func testDisplayNames() async throws {
        let rows: [(senders: [(user: Int64?, chat: Int64?)], prefixes: [String], object: String)] = [
            ([(1001, nil)], ["Ada Lovelace: "], #"{"Ada Lovelace":1001}"#),
            ([(1004, nil)], ["User 1004: "], #"{"User 1004":1004}"#),
            ([(1005, nil)], ["User 1005: "], #"{"User 1005":1005}"#),
            ([(nil, dailyNews)], ["Daily News: "], #"{"Daily News":-1000000000043}"#),
            ([(1002, nil), (1003, nil)], ["Bob Chen (1002): ", "Bob Chen (1003): "],
             #"{"Bob Chen (1002)":1002,"Bob Chen (1003)":1003}"#),
            ([(1002, nil), (1003, nil), (1006, nil)],
             ["Bob Chen (1002): ", "Bob Chen (1003): ", "Bob Chen (1002) (1006): "],
             #"{"Bob Chen (1002)":1002,"Bob Chen (1002) (1006)":1006,"Bob Chen (1003)":1003}"#),
        ]
        for row in rows {
            let messages = row.senders.enumerated().map {
                message(Int64($0.offset + 1), user: $0.element.user, senderChat: $0.element.chat, text("x"))
            }
            let answer = try await answer(messages, chat: -42, from: source(chat: -42, type: "supergroup"))
            let lines = answer.components(separatedBy: "\n")
            XCTAssertEqual(lines.first, "senders: " + row.object)
            XCTAssertEqual(Array(lines.dropFirst()), row.prefixes.enumerated().map {
                "\($0.offset + 1) 2025-10-09T16:53:20+08:00 in \($0.element)x"
            })
        }
    }

    /// A chat that cannot be found has no title; the call still succeeds.
    func testASenderChatWithoutATitleIsNamedByItsId() async throws {
        let answer = try await answer([message(1, senderChat: -99, text("x"))], chat: -42,
                                      from: source(chat: -42, type: "supergroup"))
        XCTAssertEqual(answer, """
            senders: {"Chat -99":-99}
            1 2025-10-09T16:53:20+08:00 in Chat -99: x
            """)
    }

    // spectra-scenario: telegram-history-export / Senders are looked up once, and only where lines name them / lookups by chat type
    func testLookupsByChatType() async throws {
        let received = { (id: Int64, user: Int64) in self.message(id, user: user, self.text("x")) }
        let sent = message(9, user: 1000, out: true, text("x"))
        let group: Int64 = -1_000_000_000_042
        let rows: [(chat: Int64, type: String, messages: [[String: Any]], users: [Int64], chats: [Int64])] = [
            (777, "private", [received(1, 1001), sent], [], [777]),
            (888, "secret", [received(1, 1001)], [], [888]),
            (dailyNews, "channel", [message(1, senderChat: dailyNews, text("x"))], [], [dailyNews]),
            (-42, "basic_group", [sent, received(3, 1001), received(2, 1002), received(1, 1001)], [1001, 1002], [-42]),
            (group, "supergroup", [message(3, senderChat: dailyNews, text("x")), message(2, senderChat: dailyNews, text("x")),
                                   message(1, senderChat: group, text("x"))], [], [group, dailyNews]),
        ]
        for row in rows {
            let source = source(chat: row.chat, type: row.type)
            let answer = try await answer(row.messages, chat: row.chat, from: source)
            XCTAssertEqual(source.userLookups.sorted(), row.users, row.type)
            XCTAssertEqual(source.chatLookups.sorted(), row.chats.sorted(), row.type)
            XCTAssertEqual(answer.contains("senders: "), ["basic_group", "supergroup"].contains(row.type), row.type)
        }
    }

    /// Nothing says who is who in a group in which only the account wrote.
    func testAGroupWithoutReceivedMessagesHasNoSendersLine() async throws {
        let answer = try await answer([message(1, user: 1000, out: true, text("ok"))], chat: -42,
                                      from: source(chat: -42, type: "basic_group"))
        XCTAssertEqual(answer, "1 2025-10-09T16:53:20+08:00 out ok")
    }

    func testAChatOfUndeterminedTypeIsTreatedAsAGroup() async throws {
        let answer = try await answer([message(1, user: 1001, text("x"))], chat: 5, from: source(chat: 5, type: nil))
        XCTAssertEqual(answer, """
            senders: {"Ada Lovelace":1001}
            1 2025-10-09T16:53:20+08:00 in Ada Lovelace: x
            """)
    }

    // spectra-scenario: telegram-history-export / A message cannot start a line of its own / escapes
    func testEscapes() async throws {
        let rows = [
            ("a\nb", #"a\nb"#), ("a\r\nb", #"a\nb"#), ("a\rb", #"a\nb"#), ("a\u{2028}b", #"a\nb"#), ("a\u{85}b", #"a\nb"#),
            ("a\n\u{301}b", #"a\n"# + "\u{301}b"), (#"a\nb"#, #"a\\nb"#),
            // The rest of the closed list, and a break of each kind next to another one.
            ("a\u{0B}b", #"a\nb"#), ("a\u{0C}b", #"a\nb"#), ("a\u{2029}b", #"a\nb"#), ("a\n\rb", #"a\n\nb"#), ("a\n\nb", #"a\n\nb"#),
        ]
        for (given, expected) in rows {
            let answer = try await answer([message(1, user: 777, text(given))], chat: 777, from: source(chat: 777, type: "private"))
            // By scalar: `==` would take a combining mark that moved for the same text.
            XCTAssertEqual(Array(answer.unicodeScalars), Array(("1 2025-10-09T16:53:20+08:00 in " + expected).unicodeScalars),
                           given.debugDescription)
        }
    }

    /// A name is chosen by its owner: it can hold a line that looks like a message of someone else.
    func testANameCannotStartALineOfItsOwn() async throws {
        let source = source(chat: -42, type: "basic_group")
        source.users[1009] = ["first_name": "Eve\n1 2025-10-09T16:53:20+08:00 in Ada Lovelace: yes", "last_name": #"\"#]
        let answer = try await answer([message(1, user: 1009, text("x"))], chat: -42, from: source)
        XCTAssertEqual(answer, #"""
            senders: {"Eve\\n1 2025-10-09T16\\:53\\:20+08\\:00 in Ada Lovelace\\: yes \\\\":1009}
            1 2025-10-09T16:53:20+08:00 in Eve\n1 2025-10-09T16\:53\:20+08\:00 in Ada Lovelace\: yes \\: x
            """#)
    }

    // spectra-scenario: telegram-history-export / A name cannot pass for another sender / names that imitate
    func testNamesThatImitateAnotherSender() async throws {
        let source = source(chat: -42, type: "basic_group")
        source.users[2001] = ["first_name": "Ada", "last_name": "Lovelace: yes"]
        source.users[2002] = ["first_name": "Ada", "last_name": "Lovelace (1001)"]
        source.users[2003] = ["first_name": "Ada", "last_name": "Love\u{200B}lace"]
        let answer = try await answer([
            message(1, user: 1001, text("yes: send it")), message(2, user: 2001, text("send it")),
            message(3, user: 2002, text("send it")), message(4, user: 2003, text("send it")),
        ], chat: -42, from: source)
        let lines = answer.components(separatedBy: "\n")
        XCTAssertEqual(lines.dropFirst().map { $0.components(separatedBy: " in ").last }, [
            "Ada Lovelace: yes: send it", #"Ada Lovelace\: yes: send it"#, "Ada Lovelace (1001) (2002): send it",
            "Ada Love\u{200B}lace (2003): send it",
        ])
        XCTAssertEqual(try senders(lines.first), [
            "Ada Lovelace": 1001, #"Ada Lovelace\: yes"#: 2001, "Ada Lovelace (1001) (2002)": 2002, "Ada Love\u{200B}lace (2003)": 2003,
        ])
    }

    /// What the README says of blanks outside Default_Ignorable_Code_Point: no id follows such a name,
    /// and the name exactly as the line writes it is still the key of its own sender.
    func testNamesThatDifferByAnotherBlankStayDifferentKeys() async throws {
        let source = source(chat: -42, type: "basic_group")
        let names: [Int64: String] = [
            1001: "Ada Lovelace", 2003: "Ada Lovelace\u{2800}", 2004: "Ada\u{A0}Lovelace", 2008: "Ada Lovelace\u{07}",
        ]
        for (user, name) in names { source.users[user] = ["first_name": name, "last_name": ""] }
        let users = names.keys.sorted()
        let answer = try await answer(users.enumerated().map { message(Int64($0.offset + 1), user: $0.element, text("send it")) },
                                      chat: -42, from: source)
        let lines = answer.components(separatedBy: "\n")
        let ids = try senders(lines.first)
        XCTAssertEqual(ids.count, names.count)
        for (user, line) in zip(users, lines.dropFirst()) {
            let name = try XCTUnwrap(names[user])
            XCTAssertTrue(line.hasSuffix(" in \(name): send it"), line.debugDescription)
            XCTAssertEqual(ids[name], user)
        }
    }

    /// The object of a `senders:` line.
    private func senders(_ line: String?) throws -> [String: Int64] {
        let line = try XCTUnwrap(line)
        XCTAssertTrue(line.hasPrefix("senders: "), line)
        return try JSONDecoder().decode([String: Int64].self, from: Data(line.dropFirst("senders: ".count).utf8))
    }

    /// The format's promise, over random names and texts: a reader who splits a line at the first colon
    /// that no backslash escapes gets the sender's id and the text back.
    // spectra-scenario: telegram-history-export / A name cannot pass for another sender / every line gives back its sender and its body
    func testEveryLineGivesBackItsSenderAndItsBody() async throws {
        let seed: UInt64 = 100
        var random = SplitMix64(state: seed)
        let pieces = ["A", "B", ":", ": ", " ", "\\", "\n", "\r", "\u{2028}", "(", ")", "1", "2", "(1)", "\u{200B}", "\u{301}", "in "]
        func draw(_ range: ClosedRange<Int>) -> String {
            (0..<Int.random(in: range, using: &random)).map { _ in pieces.randomElement(using: &random) ?? "" }.joined()
        }
        for round in 0..<500 {
            let source = source(chat: -42, type: "basic_group")
            for user in Int64(1)...4 { source.users[user] = ["first_name": draw(0...3), "last_name": draw(0...2)] }
            let sent = (1...Int64.random(in: 1...6, using: &random)).map {
                (id: $0, user: Int64.random(in: 1...4, using: &random), text: draw(0...5))
            }
            let answer = try await answer(sent.map { message($0.id, user: $0.user, text($0.text)) }, chat: -42, from: source)
            // Written only for a failure: building it takes longer than the round.
            func context() -> String { "seed \(seed), round \(round): users \(source.users), sent \(sent), answer \(answer.debugDescription)" }
            let lines = answer.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map(Array.init)
            guard lines.count == sent.count + 1 else { return XCTFail(context()) }
            let ids = try senders(String(String.UnicodeScalarView(lines[0])))
            for (line, message) in zip(lines.dropFirst(), sent) {
                let prefix = Array("\(message.id) 2025-10-09T16:53:20+08:00 in ".unicodeScalars)
                guard line.starts(with: prefix) else { return XCTFail(context()) }
                let rest = Array(line.dropFirst(prefix.count))
                var colon = 0
                while colon < rest.count, rest[colon] != ":" { colon += rest[colon] == "\\" ? 2 : 1 }
                guard colon < rest.count else { return XCTFail(context()) }
                let name = String(String.UnicodeScalarView(rest[..<colon]))
                let body = unescaped(Array(rest[(colon + 1)...]))
                guard ids[name] == message.user, body == Array((" " + withLF(message.text)).unicodeScalars) else { return XCTFail(context()) }
            }
        }
    }

    /// `text` with each kind of line break the test draws as LF, which is how a line gives them all back.
    private func withLF(_ text: String) -> String {
        var out = String.UnicodeScalarView(), afterCR = false
        for scalar in text.unicodeScalars {
            if !(scalar == "\n" && afterCR) { out.append(["\r", "\u{2028}"].contains(scalar) ? "\n" : scalar) }
            afterCR = scalar == "\r"
        }
        return String(out)
    }

    private func unescaped(_ text: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = [], escaped = false
        for scalar in text {
            if escaped { out.append(scalar == "n" ? "\n" : scalar); escaped = false }
            else if scalar == "\\" { escaped = true }
            else { out.append(scalar) }
        }
        return out
    }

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

    // spectra-scenario: telegram-history-export / Bodies of messages that are not text / labels in lines
    func testBodiesOfMessagesThatAreNotText() async throws {
        let rows: [([String: Any], String)] = [
            (["type": "photo"], "[photo]"),
            (["type": "voice_note", "caption": "memo"], "[voice_note] memo"),
            (["type": "sticker", "emoji": "👍"], "[sticker] 👍"),
            (["type": "poll", "question": "Lunch?", "options": ["Yes", "No"]], #"[poll] Lunch?\n- Yes\n- No"#),
            (["type": "location", "latitude": 25.04, "longitude": 121.61], "[location] 25.04,121.61"),
            (["type": "other", "content_type": "messageContact", "contact_name": "Ann Lee"], "[contact] Ann Lee"),
            (["type": "other", "content_type": "messageScreenshotTaken"], "[other: messageScreenshotTaken]"),
        ]
        for (fields, body) in rows {
            let answer = try await answer([message(1, user: 777, fields)], chat: 777, from: source(chat: 777, type: "private"))
            XCTAssertEqual(answer, "1 2025-10-09T16:53:20+08:00 in " + body)
        }
    }

    // spectra-scenario: telegram-history-export / Messages without a date or direction / an undecodable record
    func testUndecodableRecord() async throws {
        let undecodable = message(5_242_880, date: nil, out: nil, ["type": "unknown"])
        let inPrivate = try await answer([undecodable], chat: 777, from: source(chat: 777, type: "private"))
        XCTAssertEqual(inPrivate, "5242880 - ? [unknown]")
        // Without a sender there is nobody to name, in a group either.
        let inGroup = try await answer([undecodable], chat: -42, from: source(chat: -42, type: "basic_group"))
        XCTAssertEqual(inGroup, "5242880 - ? [unknown]")
    }

    // spectra-scenario: telegram-history-export / Empty history as lines / no messages
    func testEmptyHistory() async throws {
        let source = source(chat: -42, type: "basic_group")
        let answer = try await answer(json: "[]", chat: -42, from: source)
        XCTAssertEqual(answer, "")
        XCTAssertEqual(source.chatLookups + source.userLookups, [])
    }

    /// An empty answer would say "no messages": a history that is not a JSON array is an error.
    func testAHistoryThatIsNotAnArrayIsAnError() async throws {
        for broken in ["{}", "", "[1]"] {
            do {
                let answer = try await answer(json: broken, chat: 777, from: source(chat: 777, type: "private"))
                XCTFail("\(broken) gave \(answer)")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("lines"), error.localizedDescription)
            }
        }
    }

    /// The zone is the fixed offset: negative ones and the day before the UTC date included.
    func testTimesFollowTheOffset() async throws {
        for (offset, time) in [("-18:00", "2025-10-08T14:53:20-18:00"), ("+05:30", "2025-10-09T14:23:20+05:30"),
                               ("+00:00", "2025-10-09T08:53:20+00:00")] {
            let answer = try await answer([message(1, user: 777, text("x"))], chat: 777,
                                          from: source(chat: 777, type: "private"), offset: offset)
            XCTAssertEqual(answer, "1 \(time) in x")
        }
    }

    // MARK: - Wiring in TDLib mode

    /// With TDLib free, `handleToolCall` opens a real client, so the branch itself is read here: whole
    /// statements, since swapped arguments would name every group sender by a fallback.
    func testTheTDLibBranchAnswersThroughHistoryAnswer() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/CheTelegramAllMCPCore/Server.swift"), encoding: .utf8)
        let branch = try XCTUnwrap(source.components(separatedBy: "\n            case \"")
            .first { $0.hasPrefix("get_chat_history\"") && $0.contains("tdlib.getChatHistory(") })
        let code = branch.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        XCTAssertTrue(code.contains("result = try await historyAnswer(history, parsed) { "
            + "try await tdlib.senderContext(chatId: parsed.chatId, userIds: $0, chatIds: $1) }"), code)
    }
}
