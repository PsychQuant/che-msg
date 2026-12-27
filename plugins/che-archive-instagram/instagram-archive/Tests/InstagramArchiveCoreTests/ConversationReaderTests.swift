import Testing
@testable import InstagramArchiveCore

@Suite struct ConversationReaderTests {
    // spectra-scenario: instagram-archive / Older messages load on the way up / 120 messages that load 40 at a time
    @Test func `A conversation that loads in parts is read whole`() throws {
        let page = try FakePage(messages: Sample.conversation(120), "{loaded: 40, loadStep: 40}")
        let archive = try Sample.archive(page)
        #expect(archive.problems == [])
        #expect(archive.items.filter { $0.text.hasPrefix("message ") }.map(\.text) == (1...120).map { "message \($0)." })
        #expect(page.requests.count { $0.action == .read } > 5)
    }

    // spectra-scenario: instagram-archive / Older messages load on the way up / a conversation that fits on one screen
    @Test func `A short conversation is read whole`() throws {
        let archive = try Sample.archive(try FakePage(messages: Sample.conversation(3)))
        #expect(archive.problems == [])
        #expect(archive.items.filter { $0.text.hasPrefix("message ") }.map(\.text) == ["message 1.", "message 2.", "message 3."])
    }

    // spectra-scenario: instagram-archive / The area does not scroll up / a page that ignores scrolling
    @Test func `A page that does not scroll is an error`() throws {
        let page = try FakePage(messages: Sample.conversation(40), "{frozen: true}")
        #expect(throws: PageError.didNotScrollUp) { try Sample.capture(page) }
        #expect(!page.requests.contains { $0.action == .read })
    }

    // spectra-scenario: instagram-archive / Waiting between steps / waits
    @Test func `There is a random wait after every scroll`() throws {
        let page = try FakePage(messages: Sample.conversation(60))
        var events: [String] = []
        page.before = { _, request, _ in events.append(request.action.rawValue) }
        _ = try ConversationReader(
            page: page, thread: FakePage.thread, partner: FakePage.partner,
            pause: { events.append("wait") }, progress: { _ in }
        ).read()
        // The first and the last section are read a second time after a wait of their own.
        #expect(events.count { $0 == "wait" } == events.count { $0 == "scroll" } + 2)
        #expect(zip(events, events.dropFirst()).allSatisfy { $0 != "scroll" || $1 == "wait" })
        // The first read follows the last look at the top, which follows a wait.
        #expect(zip(events, events.dropFirst()).allSatisfy { $1 != "read" || $0 == "wait" || $0 == "state" })

        let times = (0..<200).map { _ in ConversationReader.waitingTime() }
        #expect(times.allSatisfy { (1.6...3.2).contains($0) })
        #expect(Set(times).count > 1)
    }

    @Test func `Another person's conversation is not read`() throws {
        let page = try FakePage(messages: Sample.conversation(40))
        let reader = ConversationReader(page: page, thread: FakePage.thread, partner: "someone_else", pause: {}, progress: { _ in })
        #expect(throws: PageError.otherPartner(expected: "someone_else", found: FakePage.partner)) { try reader.read() }
        #expect(page.requests.map(\.action) == [.state])
    }
}
