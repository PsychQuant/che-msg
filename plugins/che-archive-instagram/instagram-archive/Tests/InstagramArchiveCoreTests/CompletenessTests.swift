import Foundation
import Testing
@testable import InstagramArchiveCore

/// What must not end as a complete archive, and what must not be lost on the way to one.
@Suite struct CompletenessTests {
    // spectra-scenario: instagram-archive / Another person's conversation / the title bar changes while reading
    @Test(arguments: [PageRequest.Action.state, .scroll, .read])
    func `Another partner in the same conversation is noticed before anything is read`(action: PageRequest.Action) throws {
        let page = try FakePage(messages: Sample.conversation(60))
        var place: Double?
        page.before = { page, request, _ in
            guard request.action == action, place == nil else { return }
            try? page.set("{titleLinks: ['/someone_else/']}")
            place = page.scrollTop
            page.forget()
        }
        #expect(throws: (any Error).self) { try Sample.capture(page) }
        #expect(place != nil)
        #expect(page.scrollTop == place)
        #expect(page.touched == 0)
    }

    // spectra-scenario: instagram-archive / The start is proven by the profile card / what is at the top
    @Test(arguments: [
        ("", true),
        (#"{side: "time", kind: "link", text: "Example Partner", href: "/example_partner/"}"#, false),
        (#"{side: "time", kind: "link", text: "查看個人檔案", href: "/example_partner/"}"#, false),
        (#"{side: "time", text: "查看個人檔案"}"#, false),
        (profile(left: 60, href: "/example_partner/"), false),
        (profile(left: 300, href: "/someone_else/"), false),
        (control(left: 20, width: 100), false),
        (control(left: 400, width: 0), false),
        (control(left: 0, width: 800, textLeft: 20), false),
        (control(left: 350, width: 100), true),
    ])
    func `Only the profile card proves the start`(first: String, complete: Bool) throws {
        let page = first.isEmpty ? try FakePage(messages: Sample.conversation(60))
            : try FakePage(messages: [first] + Sample.conversation(60), "{card: false}")
        let archive = try Sample.archive(page)
        #expect(archive.isComplete == complete, "\(archive.problems)")
        #expect(complete || archive.problems.contains { $0.contains("開頭") })
        if first.contains("link") { #expect(archive.markdown.contains("https://www.instagram.com/example_partner/")) }
        #expect(archive.items.contains { $0.text == "Example Partner" } == first.contains("Example Partner"))
    }

    /// A block with a name, a link and the "view profile" control, as a shared profile has them. It is in the
    /// middle of the message area when it starts 300 from its left edge.
    private static func profile(left: Int, href: String) -> String {
        """
        {side: "them", height: 120, nodes: function (Element, Text, box, rect) {
          var place = rect(400 + \(left), box.top, 200, 100);
          return [new Element("div", {}, place, [
            new Element("div", {dir: "auto"}, place, [new Text("a shared name")]),
            new Element("a", {href: "\(href)"}, place, [new Element("div", {dir: "auto"}, place, [new Text("查看個人檔案")])])
          ])];
        }}
        """
    }

    /// A "view profile" button without a text element of its own, below a centred link to the partner.
    private static func control(left: Int, width: Int, textLeft: Int? = nil) -> String {
        """
        {side: "them", height: 120, nodes: function (Element, Text, box, rect) {
          var middle = rect(700, box.top, 200, 40);
          return [new Element("div", {}, rect(400, box.top, 800, 100), [
            new Element("a", {href: "/example_partner/"}, middle, [new Element("div", {dir: "auto"}, middle, [new Text("a shared name")])]),
            new Element("button", {}, rect(400 + \(left), box.top + 50, \(width), 30), [
              new Element("span", {}, rect(400 + \(textLeft ?? left), box.top + 50, 100, 30), [new Text("查看個人檔案")])
            ])
          ])];
        }}
        """
    }

    // spectra-scenario: instagram-archive / The start is proven by the profile card / something above the card
    @Test(arguments: [(60.0, 500.0), (20, 20), (300, 310)])
    func `Nothing of the conversation may be above the card`(dl: Double, dr: Double) {
        let archive = ConversationArchiveTests.archive([ConversationArchiveTests.section([
            ConversationArchiveTests.item("older", at: 40, dl: dl, dr: dr), ConversationArchiveTests.item("newer", at: 300),
        ], card: 100)])
        #expect(archive.problems == ["沒有讀到對話的開頭：對方的個人檔案卡上面還有內容"])
        #expect(archive.items.map(\.text) == ["older", "newer"])
    }

    @Test func `A centred text between the card and the first message stays`() throws {
        let page = try FakePage(messages: [#"{side: "time", text: "Someone changed the theme"}"#] + Sample.conversation(20))
        let archive = try Sample.archive(page)
        #expect(archive.problems == [])
        #expect(archive.items.first?.text == "Someone changed the theme")
    }

    // spectra-scenario: instagram-archive / The conversation changes while it is read / when the height changes
    @Test(arguments: [1, 2, 4, -1])
    func `A height that changes makes the result incomplete`(reads: Int) throws {
        let last = try Sample.capture(try FakePage(messages: Sample.conversation(60))).sections.count - 1
        let page = try FakePage(messages: Sample.conversation(60))
        page.before = { page, request, before in
            if request.action == .read, before == (reads < 0 ? last : reads) { try? page.set("{extraHeight: 500}") }
        }
        let archive = try Sample.archive(page)
        #expect(archive.problems.contains { $0.contains("高度") }, "\(archive.problems)")
    }

    // spectra-scenario: instagram-archive / The conversation changes while it is read / a height that only a scroll reports
    @Test func `A height that only the reply to a scroll reports is a change`() throws {
        let page = try FakePage(messages: Sample.conversation(60))
        page.before = { page, request, reads in
            try? page.set("{extraHeight: \(request.action == .scroll && reads == 4 ? 500 : 0)}")
        }
        let archive = try Sample.archive(page)
        #expect(archive.problems == ["讀取期間訊息區的高度變了，可能有訊息載入或進來"])
    }

    // spectra-scenario: instagram-archive / Older messages load on the way up / a top that never settles
    @Test func `A climb that reaches its limit has not found the start`() throws {
        let page = try FakePage(messages: Sample.conversation(60))
        var states = 0
        page.before = { page, request, _ in
            guard request.action == .state else { return }
            states += 1
            // Higher at every step of the climb, and still from then on.
            try? page.set("{extraHeight: \(min(states, 51))}")
        }
        var reader = Sample.reader(page)
        reader.mostSteps = 50
        let archive = Sample.archive(try reader.read())
        #expect(archive.problems == ["沒有讀到對話的開頭：往上捲了 50 次，訊息區還沒有停止變動"])
    }

    // spectra-scenario: instagram-archive / Everything is read twice / places of the readings
    @Test(arguments: ["the page moves before the second reading of the start", "the page moves before the second reading of the end", "the page stops only every 600 pixels"])
    func `A part that was on the screen only once is noticed`(what: String) throws {
        let page = try FakePage(messages: Sample.conversation(60), what.contains("600") ? "{snap: 600}" : "{}")
        var moved = false
        page.before = { page, request, reads in
            guard request.action == .read, !moved, !what.contains("600") else { return }
            if what.contains("start"), reads == 1 { page.move(by: 200); moved = true }
            if what.contains("end"), page.requests.last?.action == .read, reads > 1 { page.move(by: -200); moved = true }
        }
        let archive = try Sample.archive(page)
        #expect(moved != what.contains("600"))
        #expect(archive.problems.contains("有些地方只讀到一次，漏讀了也看不出來"), "\(archive.problems)")
    }

    // spectra-scenario: instagram-archive / The ends are read twice / a message that is late
    @Test(arguments: [("the first section", "{hole: [300, 320]}"), ("the last section", "{hole: [760, 800]}")])
    func `A message that only one reading of an end lacks is noticed`(end: String, hole: String) throws {
        let page = try FakePage(messages: Sample.conversation(60))
        var done = false
        page.before = { page, request, _ in
            guard request.action == .read else { return }
            let here = end == "the first section" ? page.requests.last?.action == .state : page.scrollTop == 0
            try? page.set(here && !done ? hole : "{hole: null}")
            if here { done = true }
        }
        let archive = try Sample.archive(page)
        #expect(done)
        #expect(archive.problems.contains { $0.contains("接不上") }, "\(archive.problems)")
    }

    // spectra-scenario: instagram-archive / Something is missing / evidence for a seam
    @Test func `A seam needs something in the overlap itself`() {
        func problems(_ y: Double) -> [String] {
            ConversationArchiveTests.archive([
                ConversationArchiveTests.section(
                    [ConversationArchiveTests.item("first", at: -200), ConversationArchiveTests.item("both", at: y)], top: -320, height: 1120, card: -310),
                ConversationArchiveTests.section([ConversationArchiveTests.item("both", at: y)], top: 0, height: 1120),
            ]).problems
        }
        #expect(problems(200) == [])
        #expect(problems(500) == ["第 2 段和第 3 段接不上：重疊的部分沒有共同的內容"])
    }

    // spectra-scenario: instagram-archive / Overlapping sections / items that look the same
    @Test func `Two pictures side by side are two`() throws {
        let page = try FakePage(messages: Sample.conversation(2) + ["""
            {side: "them", height: 160, nodes: function (Element, Text, box, rect) {
              return [0, 1].map(function (n) {
                return new Element("img", {alt: ""}, rect(box.left + n * 110, box.top, 100, 150), []);
              });
            }}
            """])
        let archive = try Sample.archive(page)
        #expect(archive.problems == [])
        #expect(archive.items.count { $0.kind == .image } == 2)
    }

    @Test func `One item does not stand for two in the next section`() {
        let pictures = [60.0, 200].map { ConversationArchiveTests.item("", at: 100, kind: .image, dl: $0, dr: 700 - $0) }
        let archive = ConversationArchiveTests.archive([
            ConversationArchiveTests.section(pictures, card: 10), ConversationArchiveTests.section([pictures[0]]),
        ])
        #expect(archive.items.count == 2)
        #expect(archive.problems.contains { $0.contains("接不上") })
    }

    @Test func `Items of one section are never taken for one`() {
        let archive = ConversationArchiveTests.archive([ConversationArchiveTests.section(
            [ConversationArchiveTests.item("ha", at: 100), ConversationArchiveTests.item("ha", at: 103)], card: 10)])
        #expect(archive.items.count == 2)
    }

    @Test func `Items beside each other are not the same one`() {
        let sections = [60.0, 200].map { dl in
            ConversationArchiveTests.section([ConversationArchiveTests.item("", at: 100, kind: .image, dl: dl, dr: 700 - dl)], card: 10)
        }
        #expect(ConversationArchiveTests.archive(sections).items.count == 2)
    }

    // spectra-scenario: instagram-archive / The page scrolls slowly / slow pages
    @Test func `A scroll that takes effect later is waited for`() throws {
        let archive = try Sample.archive(try FakePage(messages: Sample.conversation(60), "{slow: true}"))
        #expect(archive.problems == [])
        #expect(archive.items.count { $0.text.hasPrefix("message ") } == 60)
    }

    // spectra-scenario: instagram-archive / Older messages load on the way up / a first part smaller than the screen
    @Test func `A first part that does not fill the screen is not a page that cannot scroll`() throws {
        let archive = try Sample.archive(try FakePage(messages: Sample.conversation(60), "{loaded: 3, loadStep: 30}"))
        #expect(archive.problems == [])
        #expect(archive.items.count { $0.text.hasPrefix("message ") } == 60)
    }

    // spectra-scenario: instagram-archive / Older messages load on the way up / the card comes late
    @Test func `The card has to be there in three readings in a row`() throws {
        let page = try FakePage(messages: Sample.conversation(60), "{cardShown: false}")
        var states = 0, seen = 0
        page.before = { page, request, _ in
            guard request.action == .state else { return }
            states += 1
            // There in the 4th, not in the 5th, and from the 6th on.
            let shown = states == 4 || states >= 6
            try? page.set("{cardShown: \(shown)}")
            seen = shown ? seen + 1 : 0
        }
        #expect(try Sample.archive(page).problems == [])
        #expect(seen == 3)
    }

    // spectra-scenario: instagram-archive / What is left out / controls and what only looks like them
    @Test(arguments: [(60.0, 110.0, nil), (60, 90, nil), (320, 110, "「回覆」"), (320, 300, nil)] as [(Double, Double, String?)])
    func `A control is left out only beside something`(dl: Double, y: Double, reason: String?) {
        let archive = ConversationArchiveTests.archive([ConversationArchiveTests.section([
            ConversationArchiveTests.item("ok", at: 100),
            ConversationArchiveTests.item("回覆", at: y, dl: dl, dr: 700 - dl, role: .button),
        ], card: 10)])
        #expect(archive.omitted == (reason.map { [$0: 1] } ?? [:]))
        #expect(archive.items.count == (reason == nil ? 2 : 1))
    }

    @Test(arguments: [
        #"{side: "me", kind: "link", text: "example", href: "/example_partner/"}"#,
        """
        {side: "me", nodes: function (Element, Text, box) { return [new Element("a", {href: "/example_partner/"}, box, [])]; }, text: "x"}
        """,
    ])
    func `A shared profile address is not an avatar`(link: String) throws {
        let archive = try Sample.archive(try FakePage(messages: Sample.conversation(4) + [link]))
        #expect(archive.problems == [])
        #expect(archive.items.filter { $0.kind == .link }.map(\.href) == ["https://www.instagram.com/example_partner/"])
        #expect(archive.omitted["對方頭像的連結"] == 3)
    }
}
