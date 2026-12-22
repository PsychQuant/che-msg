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
    private final class Source: ChatSearchSource {
        struct Refused: Error {}
        var answer: [Int64] = []
        var main: [Int64] = [], archive: [Int64]? = []
        var names: [Int64: ChatNames] = [:]
        private(set) var asked: [String] = []

        func tdlibSearch(query: String, limit: Int) async throws -> [Int64] {
            asked.append("search \(query) \(limit)")
            return answer
        }
        func listedChatIds(archived: Bool, limit: Int) async throws -> [Int64] {
            asked.append("\(archived ? "archive" : "main") \(limit)")
            guard let ids = archived ? archive : main else { throw Refused() }
            return ids
        }
        func searchedChat(id: Int64) async throws -> Int64 { asked.append("chat \(id)"); return id }
        func personalNames(of chat: Int64) async -> ChatNames? { names[chat] }
    }

    private func source() -> Source {
        let source = Source()
        source.main = [777, -42, 1003]
        source.archive = [777, -2_000_000_000_001]
        // -42 is a basic group titled "Chen Bob": no personal names. 1003's user cannot be read.
        source.names = [777: bob, 1003: ChatNames(title: "Chen Bob"), -2_000_000_000_001: bob]
        return source
    }

    // spectra-scenario: telegram-chat-search / Fallback finds the reversed name / which known chats the fallback adds
    func testFallbackAddsKnownPrivateChatsInListOrder() async throws {
        let twenty = try await findChats(query: "chen bob", limit: 20, in: source())
        XCTAssertEqual(twenty, [777, 1003, -2_000_000_000_001])
        let two = try await findChats(query: "chen bob", limit: 2, in: source())
        XCTAssertEqual(two, [777, 1003])
    }

    // spectra-scenario: telegram-chat-search / TDLib finds the chat / an answer from TDLib is final
    func testNoFallbackWhenTDLibFindsAChat() async throws {
        let source = source()
        source.answer = [777, 888]
        let found = try await findChats(query: "Chen Bob", limit: 20, in: source)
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
        let found = try await findChats(query: " \u{3000}", limit: 20, in: source)
        XCTAssertEqual(found, [])
        XCTAssertEqual(source.asked, ["search  \u{3000} 20"])
    }

    // spectra-scenario: telegram-chat-search / Fallback does not add groups / only a group has the name
    func testFallbackDoesNotAddGroups() async throws {
        let source = Source()
        source.main = [-42]
        let found = try await findChats(query: "studygroup", limit: 20, in: source)
        XCTAssertEqual(found, [])
    }

    func testAListThatCannotBeReadFailsTheCall() async throws {
        let source = source()
        source.archive = nil
        do {
            _ = try await findChats(query: "nobody", limit: 20, in: source)
            XCTFail("the archive list failed")
        } catch is Source.Refused {}
    }
}
