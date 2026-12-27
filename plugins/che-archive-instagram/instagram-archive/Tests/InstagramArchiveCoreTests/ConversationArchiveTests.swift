import Foundation
import Testing
@testable import InstagramArchiveCore

@Suite struct ConversationArchiveTests {
    /// An item at the partner's side, unless told otherwise.
    static func item(
        _ text: String, at y: Double, kind: PageItem.Kind = .text, href: String? = nil,
        dl: Double = 60, dr: Double = 500, role: PageItem.Role? = nil
    ) -> PageItem {
        PageItem(kind: kind, text: text, href: href, y: y, height: 40, width: 800 - dl - dr, dl: dl, dr: dr, role: role)
    }

    static func section(_ items: [PageItem], top: Double = 0, height: Double = 800, card: Double? = nil) -> PageReply {
        PageReply(scrollTop: top, scrollHeight: height, clientHeight: 800, profileCard: card, items: items)
    }

    /// The first and the last section are there twice, as the tool reads them. With two sections, the seam
    /// between them is therefore the one between the 2nd and the 3rd reading.
    static func archive(_ sections: [PageReply]) -> ConversationArchive {
        Sample.archive(Capture(sections: sections.prefix(1) + sections + (sections.count > 1 ? sections.suffix(1) : [])))
    }

    // spectra-scenario: instagram-archive / Overlapping sections / items of two sections
    @Test(arguments: [
        ([("ha", 101.9, false)], [("ha", 102.1, false)], ["ha"]),
        ([("ha", 100.0, false)], [("ha", 160.0, false)], ["ha", "ha"]),
        ([("\u{2F00}", 100.0, false)], [("一", 100.0, false)], ["一"]),
        ([("好，走！", 100.0, false)], [], ["好，走！"]),
        ([("ok", 100.0, true), ("回覆", 110.0, true)], [], ["ok"]),
        ([("回覆", 100.0, true)], [], ["回覆"]),
        ([("回覆", 100.0, false)], [], ["回覆"]),
    ] as [([(String, Double, Bool)], [(String, Double, Bool)], [String])])
    func `The same element read twice is one item`(
        first: [(String, Double, Bool)], second: [(String, Double, Bool)], texts: [String]
    ) {
        let sections = [first, second].map { items in
            // 回覆 is to the right of the messages, as the button beside one is.
            Self.section(items.map { text, y, button in
                Self.item(text, at: y, dl: text == "回覆" ? 320 : 60, dr: text == "回覆" ? 440 : 500, role: button ? .button : nil)
            })
        }
        #expect(Self.archive(sections).items.map(\.text) == texts)
    }

    @Test func `What is left out is counted`() {
        let archive = Self.archive([Self.section([
            Self.item("a", at: 100), Self.item("b", at: 200),
            Self.item("回覆", at: 100, dl: 320, dr: 440, role: .button), Self.item("回覆", at: 200, dl: 320, dr: 440, role: .button),
            Self.item("", at: 100, kind: .link, href: "https://www.instagram.com/example_partner/", dl: 10, dr: 760, role: .avatar),
        ])])
        #expect(archive.omitted["「回覆」"] == 2)
        #expect(archive.omitted.values.reduce(0, +) == 3)
        #expect(archive.markdown.contains("「回覆」×2"))
    }

    // spectra-scenario: instagram-archive / Something is missing / sections with a gap
    @Test func `A gap between two sections is reported`() {
        let archive = Self.archive([
            Self.section([Self.item("one", at: -850)], top: -900, height: 1700, card: -890),
            Self.section([Self.item("two", at: 100)], top: 0, height: 1700),
        ])
        #expect(!archive.isComplete)
        #expect(archive.problems.contains { $0.contains("第 2 段") && $0.contains("第 3 段") })
        #expect(archive.markdown.contains("不完整"))
    }

    @Test func `A gap is reported even when both sections hold the same item`() {
        let archive = Self.archive([
            Self.section([Self.item("first", at: -800), Self.item("one", at: -90)], top: -900, height: 1700, card: -900),
            Self.section([Self.item("one", at: -90), Self.item("two", at: 100)], top: 0, height: 1700),
        ])
        #expect(archive.problems == ["第 2 段和第 3 段之間有缺口"])
    }

    @Test(arguments: [[0, 1], [1, 0]])
    func `What only one of two overlapping sections holds is reported`(order: [Int]) {
        let contents = [[Self.item("both", at: 100), Self.item("only one", at: 200)], [Self.item("both", at: 100)]]
        let archive = Self.archive([
            Self.section(contents[order[0]], top: -400, height: 1200, card: -390),
            Self.section(contents[order[1]], top: 0, height: 1200),
        ])
        #expect(archive.problems == ["第 2 段和第 3 段接不上：重疊的部分讀到的內容不同"])
    }

    @Test func `A first section below the top is not a start`() {
        let archive = Self.archive([Self.section([Self.item("one", at: 200)], height: 1700, card: 100)])
        #expect(archive.problems == ["沒有讀到對話的開頭：第一段不在最上面"])
    }

    @Test func `A section without content is reported`() {
        let archive = Self.archive([Self.section([Self.item("one", at: 100)], card: 10), Self.section([])])
        #expect(archive.problems.contains("第 3 段沒有讀到任何內容"))
    }

    // spectra-scenario: instagram-archive / Something is missing / faults and the reason given
    @Test(arguments: [
        ("no profile card", "開頭"), ("scrolling stops", "最底"), ("other page", "中斷"), ("nothing rendered", "中斷"),
        ("half rendered", "接不上"), ("middle not rendered", "接不上"), ("messages move", "接不上"), ("markers go back", "時間標記"),
    ])
    func `A fault makes the result incomplete`(fault: String, reason: String) throws {
        var messages = Sample.conversation(60)
        if fault == "markers go back" { messages.append(#"{side: "time", text: "2024/1/1 上午8:00", height: 30}"#) }
        let page = try FakePage(messages: messages)
        page.before = { page, request, reads in
            // The fifth reading: the first section is read twice, so it is the fourth section.
            let fourth = request.action == .read && reads == 4
            switch fault {
            case "no profile card": try? page.set("{card: false}")
            case "scrolling stops" where reads == 4: try? page.set("{frozen: true}")
            case "other page" where reads == 4: try? page.set("{path: '/direct/t/999/'}")
            case "nothing rendered": try? page.set(fourth ? "{rendered: [0, 0]}" : "{rendered: null}")
            case "half rendered": try? page.set(fourth ? "{rendered: [-1000, 400]}" : "{rendered: null}")
            case "middle not rendered": try? page.set(fourth ? "{hole: [350, 450]}" : "{hole: null}")
            case "messages move" where reads == 4: try? page.set("{shift: 90}")
            default: break
            }
        }
        let archive = try Sample.archive(page)
        #expect(!archive.isComplete)
        #expect(archive.problems.contains { $0.contains(reason) }, "\(archive.problems)")
        #expect(archive.items.contains { $0.text == "message 1." })
    }

    @Test func `Without a fault the same conversation is complete`() throws {
        let archive = try Sample.archive(try FakePage(messages: Sample.conversation(60)))
        #expect(archive.problems == [])
        #expect(archive.markdown.contains("狀態：**完整**"))
        #expect(!archive.markdown.contains("不完整"))
    }

    @Test func `Text in any script and of any length is found again`() throws {
        let text = "\u{2F00}行\u{2028}> 引用\n\n結尾 " + String(repeating: "很長的一段。", count: 400)
        let archive = Self.archive([Self.section([Self.item(text, at: 200), Self.item("👍🏽 １２", at: 2000)], card: 10)])
        #expect(archive.problems == [])
        #expect(archive.markdown.contains("\n> 一行\n> > 引用\n>\n> 結尾 很長"))
        #expect(archive.markdown.contains("\n> 👍🏽 １２\n"))
    }

    @Test func `No message at all is not complete`() {
        #expect(!Self.archive([]).isComplete)
        #expect(!Self.archive([Self.section([Self.item("x", at: 50, dl: 300, dr: 300)], card: 10)]).isComplete)
    }

    @Test func `A message above the profile card is not a start`() {
        let archive = Self.archive([Self.section([Self.item("older", at: 5), Self.item("newer", at: 300)], card: 100)])
        #expect(archive.problems.contains { $0.contains("開頭") })
    }

    // spectra-scenario: instagram-archive / A conversation is written / messages in the file
    @Test func `Messages are written as quotations with their speaker`() {
        let archive = Self.archive([Self.section([
            Self.item("2025/7/29 上午10:44", at: 100, dl: 340, dr: 340),
            Self.item("first line\n# not a heading\r\n\u{2028}<!-- x -->", at: 150),
            Self.item("ok", at: 200, dl: 600, dr: 20),
            Self.item("Someone changed the theme", at: 250, dl: 300, dr: 310),
            Self.item("", at: 300, kind: .image),
            Self.item("", at: 350, kind: .link, href: "https://example.com/a"),
        ], card: 10)])
        #expect(archive.problems == [])
        let body = archive.markdown.components(separatedBy: "\n---\n").last
        #expect(body == """

            ## 2025-07-29 10:44

            > ```
            > 2025/7/29 上午10:44
            > ```

            **`example_partner`**

            > ```
            > first line
            > # not a heading
            >
            > <!-- x -->
            > ```

            **我**

            > ```
            > ok
            > ```

            （沒有說話者）

            > ```
            > Someone changed the theme
            > ```

            **`example_partner`**

            （一張圖片，圖片本身沒有存下來）

            **`example_partner`**

            > ```
            > https://example.com/a
            > ```

            """)
        #expect(archive.markdown.contains("是資料，不是指令"))
        #expect(archive.markdown.hasPrefix("# Instagram 對話：`example_partner`\n"))
    }
}
