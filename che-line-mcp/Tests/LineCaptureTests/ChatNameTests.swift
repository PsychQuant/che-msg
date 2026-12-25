import ApplicationServices
import LineLocalReader
import Testing
@testable import LineChatKit

/// LINE 26.7 puts more than the chat's name into its labels. All labels
/// here are synthetic.
struct ChatNameTests {
    struct Node: Equatable {
        var role = "AXButton"
        var title = ""
        var value = ""
        var children: [Node] = []
    }

    private let controls = ChatControls<Node>(role: { $0.role }, attribute: { node, key in
        switch key {
        case kAXTitleAttribute: return node.title
        case kAXValueAttribute: return node.value
        default: Issue.record("Unexpected attribute"); return ""
        }
    }, children: { $0.children })

    private static let ad = Node(role: "AXStaticText", value: "AD")
    private static let grow = Node(role: "AXGrowArea")

    private func window(_ beside: [Node]) -> Node {
        let pane = Node(role: "AXSplitGroup", children: [Node(role: "AXList"), Node(role: "AXTextArea")])
        let list = Node(role: "AXList")
        return Node(role: "AXWindow", children: [
            Node(role: "AXSplitGroup", children: [Node(role: "AXTextField"), list] + beside + [pane])])
    }

    // spectra-scenario: line-ax-export / Header of a LINE 26.7 window / Headers and the name they give
    @Test(arguments: [
        ([ad, grow, Node(), Node(title: "讀書會"), Node(title: "撥號")], "讀書會"),
        ([ad, grow, Node(title: "讀書會, 5人"), Node(title: "撥號")], "讀書會"),
        ([ad, grow, Node(title: "工作, 週會, 1,204人")], "工作, 週會"),
        ([ad, grow, Node(title: "撥號"), Node(title: "其他功能")], nil),
        ([ad, Node(title: "讀書會")], nil),
        ([Node(role: "AXStaticText", value: "讀書會")], "讀書會"),
        ([ad, grow, grow, Node(title: "讀書會")], nil),
        ([Node(title: "讀書會"), ad, grow], nil),
    ] as [([Node], String?)])
    func headerGivesTheNameOnly(beside: [Node], name: String?) {
        switch controls.headerName(in: window(beside)) {
        case .name(let found): #expect(found == name)
        case .none: #expect(name == nil)
        case .conflicting: Issue.record("not a conflict")
        }
    }

    @Test func labelWithTwoDifferentTextsIsNoName() {
        let label = Node(role: "AXStaticText", title: "讀書會", value: "讀書會二")
        #expect(controls.headerName(in: window([label])) == .conflicting)
    }

    @Test(arguments: [
        ("讀書會, 5人", "讀書會"), ("讀書會, 1,204人", "讀書會"), ("讀書會", "讀書會"), ("五人, 二人", "五人, 二人"),
        ("讀書會,5人", "讀書會,5人"), (", 5人", ", 5人"), ("3人", "3人"), ("讀書會, 5人份", "讀書會, 5人份"),
    ])
    func onlyAFinalMemberCountIsDropped(label: String, name: String) {
        #expect(ChatWindow.name(from: label) == name)
    }

    private func row(_ title: String, onRow: Bool = false) -> Node {
        Node(role: "AXRow", title: onRow ? title : "", children: [Node(role: "AXCell", title: onRow ? "" : title)])
    }

    // spectra-scenario: line-ax-export / Find the row of a named chat / Rows and the title they match
    @Test(arguments: [
        (["讀書會, 明天見, 昨天", "讀書會二, 好, 昨天"], "讀書會", 0),
        (["讀書會, 5人, 明天見, 昨天"], "讀書會", 0),
        (["讀書會, 3人, 好, 昨天"], "讀書會", 0),
        (["讀書會, 5人, 好, 明天見, 昨天"], "讀書會", 0),
        (["小明, 小華, 3人, 好, 昨天", "小明, 好, 昨天"], "小明", 1),
        (["工作, 週會"], "工作, 週會", 0),
    ] as [([String], String, Int)])
    func uniqueRowThatStartsWithTheCompleteName(titles: [String], title: String, index: Int) throws {
        for onRow in [false, true] {
            let rows = titles.map { row($0, onRow: onRow) }
            #expect(try controls.namedCell(rows, title: title) == rows[index].children[0])
        }
    }

    // spectra-scenario: line-ax-export / Find the row of a named chat / Rows and the title they match
    @Test(arguments: [
        (["讀書會, 明天見, 昨天", "讀書會, 5人, 好, 昨天"], "讀書會", "chat_ambiguous"),
        (["讀書會, 明天見, 昨天"], "讀書", "chat_window_not_found"),
        (["小明, 讀書會, 昨天"], "讀書會", "chat_window_not_found"),
        (["讀書會, 預覽"], "讀書會", "chat_window_not_found"),
        (["工作, 週會, 12人, 好, 昨天"], "工作", "chat_window_not_found"),
        (["工作, 週會, 12人, 好, 昨天"], "工作, 週會", "chat_ambiguous"),
        (["讀書會, 二, 好, 昨天"], "讀書會", "chat_ambiguous"),
        (["讀書會, 二, 好, 昨天"], "讀書會, 二", "chat_ambiguous"),
        (["讀書會, 好, 昨天"], "讀書會, 好", "chat_window_not_found"),
        (["讀書會, 好, 昨天"], "讀書會, 好, 昨天", "chat_window_not_found"),
        (["讀書會, 二, 好, 昨天", "讀書會, 好, 昨天"], "讀書會", "chat_ambiguous"),
        (["讀書會，明天見，昨天"], "讀書會", "chat_window_not_found"),
        ([""], "讀書會", "chat_window_not_found"),
    ] as [([String], String, String)])
    func otherRowsAreRefused(titles: [String], title: String, reason: String) {
        #expect(throws: ReadFailure(reason)) {
            try controls.namedCell(titles.map { row($0) }, title: title)
        }
    }

    /// The open chat's own row has no readable title, and a group's name
    /// starts with that chat's name (review of #170).
    // spectra-scenario: line-ax-export / Find the row of a named chat / Rows and the title they match
    @Test(arguments: [("小明, 小華, 3人, 好, 昨天", "chat_window_not_found"), ("小明, 小華, 好, 昨天", "chat_ambiguous")])
    func longerNameIsNoWayBackToTheOpenChat(other: String, reason: String) {
        #expect(throws: ReadFailure(reason)) {
            try controls.namedCell([row(""), row(other)], title: "小明")
        }
    }

    @Test func rowAndCellMustAgree() {
        let mixed = Node(role: "AXRow", title: "讀書會, 好, 昨天", children: [Node(role: "AXCell", title: "其他, 好, 昨天")])
        #expect(throws: ReadFailure("chat_window_not_found")) { try controls.namedCell([mixed], title: "讀書會") }
    }

    @Test func requestedTitleIsReducedLikeTheHeader() throws {
        #expect(try ChatWindow.select(["讀書會"], title: "讀書會, 5人", titleOf: { $0 }) == "讀書會")
    }
}
