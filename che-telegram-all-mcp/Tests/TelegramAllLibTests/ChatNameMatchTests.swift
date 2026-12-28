// Not the whole module: it has an Error of its own.
import enum TDLibKit.ChatList
import enum TDLibKit.ChatType
import struct TDLibKit.User
import XCTest
@testable import TelegramAllLib

/// The rule by which `search_chats` compares names, and what TDLib mode adds to an empty TDLib
/// answer (capability telegram-chat-search; PsychQuant/che-msg#100).
final class ChatNameMatchTests: XCTestCase {
    private func matches(_ query: String, _ names: ChatNames) -> Bool? {
        ChatNameMatch(query: query).map { $0.matches(names) }
    }

    private let bob = ChatNames(title: "Bob Chen", person: (first: "Bob", last: "Chen"))
    private let ada = ChatNames(title: "Ada Kim", person: (first: "Ada", last: "Kim"), usernames: ["quietfox_example"])

    // MARK: - The rule

    // spectra-scenario: telegram-chat-search / Name in the other order / matching table
    func testMatchingTable() {
        XCTAssertEqual(matches("CHEN", bob), true)
        XCTAssertEqual(matches("bobchen", bob), true)
        XCTAssertEqual(matches("Chen Bob", bob), true)
        XCTAssertEqual(matches("chenbob", ChatNames(title: "Bob Chen")), false, "a group's title has no name order")
        XCTAssertEqual(matches("study group", ChatNames(title: "Study Group")), true)
        XCTAssertEqual(matches("@quietfox", ada), true)
        XCTAssertEqual(matches("QuietFox", ada), true)
        XCTAssertEqual(matches("quietfox", ChatNames(title: "Ada Kim", person: (first: "Ada", last: "Kim"))), false,
                       "the username is not known")
        XCTAssertEqual(matches("@", ada), false, "nothing is left to compare with a username")
        XCTAssertNil(matches("   ", ada), "the rule does not decide an empty query")
    }

    func testNameWithoutTheSpaceAndInTheOtherOrder() {
        XCTAssertEqual(matches("AdaKim", ada), true)
        XCTAssertEqual(matches("王小明", ChatNames(title: "小明 王", person: (first: "小明", last: "王"))), true)
        XCTAssertEqual(matches("王小明", ChatNames(title: "小明 王")), false, "names that are not known are not guessed from the title")
    }

    /// Every Unicode whitespace character goes, on both sides, also where it forms one Character
    /// with a combining mark or a line feed.
    func testEveryUnicodeWhitespaceIsRemoved() {
        for space in ["\u{3000}", "\t", "\u{A0}", "\n", "\r\n", "\u{2009}", "\u{2028}", "\u{85}"] {
            XCTAssertEqual(matches("Bob\(space)Chen", bob), true, space.debugDescription)
            XCTAssertEqual(matches("bobchen", ChatNames(title: "Bob\(space)Chen")), true, space.debugDescription)
            XCTAssertNil(matches(space, bob), space.debugDescription)
        }
        XCTAssertEqual(matches("a\u{301}b", ChatNames(title: "a \u{301}b")), true)
    }

    func testAChatWithoutATitleIsComparedByWhatIsKnown() {
        XCTAssertEqual(matches("fox", ChatNames(title: nil, usernames: ["quietfox_example"])), true)
        XCTAssertEqual(matches("chen", ChatNames(title: nil)), false)
    }

    /// Only one leading `@` goes, and only for usernames.
    func testLeadingAt() {
        XCTAssertEqual(matches("@@quietfox", ada), false)
        XCTAssertEqual(matches("@home", ChatNames(title: "Me @ Home")), true)
        XCTAssertEqual(matches("@home", ChatNames(title: "Home")), false)
    }

    // MARK: - TDLib mode

    /// TDLib as `search_chats` sees it: what `searchChats` answers, the two lists, and the chats.
    private final class Source: ChatSearchSource, @unchecked Sendable {
        enum Archive { case chats([Int64]), refused(Error), unanswered }
        var answer: [Int64] = []
        var main: [Int64] = [], archive = Archive.chats([])
        var names: [Int64: ChatNames] = [:]
        var searchError: Error?
        private(set) var asked: [String] = []
        private var unanswered: CheckedContinuation<[Int64], Error>?
        deinit { unanswered?.resume(returning: []) }

        func tdlibSearch(query: String, limit: Int) async throws -> [Int64] {
            asked.append("search \(query) \(limit)")
            if let searchError { throw searchError }
            return answer
        }
        func listedChatIds(archived: Bool, limit: Int) async throws -> [Int64] {
            asked.append("\(archived ? "archive" : "main") \(limit)")
            guard archived else { return main }
            switch archive {
            case .chats(let ids): return ids
            case .refused(let error): throw error
            case .unanswered: return try await withCheckedThrowingContinuation { unanswered = $0 }
            }
        }
        func searchedChat(id: Int64) async throws -> Int64 { asked.append("chat \(id)"); return id }
        func personalNames(of chat: Int64) async -> ChatNames? { names[chat] }
    }

    private func source() -> Source {
        let source = Source()
        source.main = [777, -42, 1003]
        source.archive = .chats([777, -2_000_000_000_001])
        // -42 is a basic group titled "Chen Bob": no personal names. 1003's user cannot be read.
        source.names = [777: bob, 1003: ChatNames(title: "Chen Bob"), -2_000_000_000_001: bob]
        return source
    }

    // spectra-scenario: telegram-chat-search / Fallback finds the reversed name / which known chats the fallback adds
    func testFallbackAddsKnownPrivateChatsInListOrder() async throws {
        let twenty = try await findChats(query: "chen bob", limit: 20, in: source()).chats
        XCTAssertEqual(twenty, [777, 1003, -2_000_000_000_001])
        let two = try await findChats(query: "chen bob", limit: 2, in: source()).chats
        XCTAssertEqual(two, [777, 1003])
    }

    // spectra-scenario: telegram-chat-search / TDLib finds the chat / an answer from TDLib is final
    func testNoFallbackWhenTDLibFindsAChat() async throws {
        let source = source()
        source.answer = [777, 888]
        let found = try await findChats(query: "Chen Bob", limit: 20, in: source).chats
        XCTAssertEqual(found, [777, 888])
        XCTAssertEqual(source.asked, ["search Chen Bob 20", "chat 777", "chat 888"])
    }

    func testFallbackReadsTheFirst500OfEachList() async throws {
        let source = source()
        _ = try await findChats(query: "nobody", limit: 20, in: source)
        XCTAssertEqual(source.asked.filter { !$0.hasPrefix("chat") }, ["search nobody 20", "main 500", "archive 500"])
        XCTAssertEqual(source.asked.filter { $0 == "chat 777" }.count, 1, "a chat in both lists is read once")
    }

    func testNoFallbackForAQueryOfSpaces() async throws {
        let source = source()
        let found = try await findChats(query: " \u{3000}", limit: 20, in: source).chats
        XCTAssertEqual(found, [])
        XCTAssertEqual(source.asked, ["search  \u{3000} 20"])
    }

    // spectra-scenario: telegram-chat-search / Fallback does not add groups / only a group has the name
    func testFallbackDoesNotAddGroups() async throws {
        let source = Source()
        source.main = [-42]
        let found = try await findChats(query: "studygroup", limit: 20, in: source).chats
        XCTAssertEqual(found, [])
    }

    // spectra-scenario: telegram-chat-search / Fallback ends when it has enough chats / the last chat of the main list fills the limit
    func testTheArchiveIsNotAskedForOnceTheLimitIsReached() async throws {
        let source = source()
        source.main = [777]
        source.archive = .refused(TDLibClient.TDError.tdlibError(code: 429, message: "Too Many Requests: retry after 9"))
        let answer = try await findChats(query: "chenbob", limit: 1, in: source)
        XCTAssertEqual(answer.chats, [777])
        XCTAssertNil(answer.incomplete)
        XCTAssertEqual(source.asked, ["search chenbob 1", "main 500", "chat 777"])
    }

    // spectra-scenario: telegram-chat-search / Fallback cannot be completed / the archive list is not available
    func testAnUnavailableListLeavesTheSearchIncomplete() async throws {
        let refused = Source.Archive.refused(TDLibClient.TDError.tdlibError(code: 429, message: "Too Many Requests: retry after 9"))
        let rows: [(archive: Source.Archive, query: String, chats: [Int64], incomplete: String?)] = [
            (.unanswered, "chenbob", [777], "TDLib did not give the chat lists within 0.2 seconds"),
            (.unanswered, "nobody", [], "TDLib did not give the chat lists within 0.2 seconds"),
            (refused, "chenbob", [777], "TDLib error 429: Too Many Requests: retry after 9"),
            (.chats([]), "chenbob", [777], nil),
        ]
        for row in rows {
            let source = source()
            source.main = [777]
            source.archive = row.archive
            // Without the time limit the unanswered rows would wait forever.
            let answer = await finished(within: 10) {
                try? await findChats(query: row.query, limit: 20, in: source, time: .milliseconds(200))
            }
            let found = try XCTUnwrap(XCTUnwrap(answer, "no answer: \(row)"))
            XCTAssertEqual(found.chats, row.chats, "\(row)")
            XCTAssertEqual(found.incomplete, row.incomplete, "\(row)")
        }
        XCTAssertEqual(knownChatSearchTime, .seconds(15))
    }

    /// Without TDLib's own answer there is nothing the call could return.
    func testAFailureOfTDLibsSearchFailsTheCall() async throws {
        let source = source()
        source.searchError = CancellationError()
        do {
            _ = try await findChats(query: "nobody", limit: 20, in: source)
            XCTFail("searchChats failed")
        } catch is CancellationError {}
        XCTAssertEqual(source.asked, ["search nobody 20"])
    }

    // MARK: - What TDLib is asked for, and what is read from its answers

    func testTheListsAsked() throws {
        XCTAssertEqual(ChatList(archived: false), .chatListMain)
        XCTAssertEqual(ChatList(archived: true), .chatListArchive)
        // The request needs a TDLib session, so that it passes its arguments on is read in the source.
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TelegramAllLib/TDLibClient+ChatSearch.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("openClient.getChats(chatList: ChatList(archived: archived), limit: limit)"))
        XCTAssertTrue(source.contains("openClient.getUser(userId: userId)"))
    }

    func testThePersonOfAChat() {
        XCTAssertEqual(ChatType.chatTypePrivate(.init(userId: 777)).personUserId, 777)
        XCTAssertEqual(ChatType.chatTypeSecret(.init(secretChatId: 5, userId: 777)).personUserId, 777)
        XCTAssertNil(ChatType.chatTypeBasicGroup(.init(basicGroupId: 42)).personUserId)
        XCTAssertNil(ChatType.chatTypeSupergroup(.init(isChannel: true, supergroupId: 43)).personUserId)
    }

    /// A TDLib user as `search_chats` compares it: found by the reversed name and by an active username only.
    func testTheNamesOfATDLibUser() throws {
        let user = try makeUpdateDecoder().decode(User.self, from: Data(#"""
            {"@type":"user","id":777,"first_name":"Bob","last_name":"Chen",
             "usernames":{"active_usernames":["quietfox_example"],"disabled_usernames":["oldfox_example"],
                          "editable_username":"quietfox_example","collectible_usernames":[]},
             "phone_number":"","status":{"@type":"userStatusEmpty"},"type":{"@type":"userTypeRegular"},
             "accent_color_id":0,"background_custom_emoji_id":"0","profile_accent_color_id":-1,
             "profile_background_custom_emoji_id":"0","is_contact":false,"is_mutual_contact":false,"is_close_friend":false,
             "is_premium":false,"is_support":false,"restricts_new_chats":false,"paid_message_star_count":0,
             "have_access":true,"language_code":"","added_to_attachment_menu":false}
            """#.utf8))
        let names = ChatNames(title: "Bob Chen", user: user)
        for (query, expected) in [("chenbob", true), ("bobchen", true), ("@quietfox", true), ("oldfox", false)] {
            XCTAssertEqual(matches(query, names), expected, query)
        }
        let unread = ChatNames(title: "Bob Chen", user: nil)
        XCTAssertEqual(matches("bobchen", unread), true)
        XCTAssertEqual(matches("chenbob", unread), false)
        XCTAssertEqual(matches("quietfox", unread), false)
    }
}
