import Testing
@testable import InstagramArchiveCore

@Suite struct PageScriptTests {
    // spectra-scenario: instagram-archive / The message area and the partner are found / pages and what is found
    @Test func `The page's conversation and partner are found`() throws {
        let state = try FakePage(messages: Sample.conversation(30)).reply(to: PageRequest(action: .state, thread: FakePage.thread))
        #expect(state.partner == "example_partner")
        #expect(state.scrollTop == 0)
        #expect(state.scrollHeight > state.clientHeight)
        #expect(state.items == nil)
    }

    // spectra-scenario: instagram-archive / The message area and the partner are found / pages and what is found
    @Test(arguments: [
        ("{path: '/direct/t/999/'}", "other-page"),
        ("{path: '/direct/inbox/'}", "other-page"),
        ("{host: 'instagram.com.example.com'}", "other-page"),
        ("{direction: 'column'}", "no-message-area"),
        ("{areas: 2}", "several-message-areas"),
        ("{titleLinks: []}", "no-partner"),
        ("{titleLinks: ['/one/', '/two/']}", "several-partners"),
    ])
    func `A page that is not as expected is an error`(change: String, code: String) throws {
        let page = try FakePage(messages: Sample.conversation(30), change)
        #expect(throws: PageError.page(code)) { try page.read() }
    }

    // spectra-scenario: instagram-archive / A section is read / elements of one screen
    @Test func `Text, images and links are read`() throws {
        let page = try FakePage(messages: [
            #"{side: "them", text: "hello"}"#,
            """
            {side: "me", text: "nested", nodes: function (Element, Text, box, rect) {
              var inner = new Element("span", {dir: "auto"}, box, [new Text("this")]);
              return [new Element("div", {dir: "auto"}, box, [new Text("see "), inner, new Text(" now")])];
            }}
            """,
            """
            {side: "me", text: "emoji", nodes: function (Element, Text, box, rect) {
              var emoji = new Element("img", {alt: "👍"}, rect(box.left + 30, box.top, 16, 16), []);
              return [new Element("div", {dir: "auto"}, box, [new Text("ok "), new Element("span", {}, box, [emoji])])];
            }}
            """,
            #"{side: "them", kind: "image", width: 200, height: 150}"#,
            #"{side: "them", kind: "link", text: "Example", href: "https://example.com/a"}"#,
        ], "{buttons: false, card: false}")
        let items = try #require(try page.read().items)
        #expect(items.filter { $0.kind == .text }.map(\.text) == ["hello", "see this now", "ok 👍", "Example"])
        #expect(items.count { $0.kind == .image } == 1)
        #expect(items.filter { $0.kind == .link }.compactMap(\.href).contains("https://example.com/a"))
    }

    @Test func `A position does not change while the area scrolls`() throws {
        let page = try FakePage(messages: Sample.conversation(30))
        let below = try #require(try page.read().items)
        _ = try page.reply(to: PageRequest(action: .scroll, thread: FakePage.thread, position: -300))
        let above = try #require(try page.read().items)
        let shared = below.filter { item in item.text.hasPrefix("message ") && above.contains { $0.text == item.text } }
        #expect(!shared.isEmpty)
        #expect(shared.allSatisfy { above.contains($0) })
    }
}
