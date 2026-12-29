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
        case .name(let label): #expect(ChatWindow.name(from: label) == name)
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

    /// The indexes of the rows that can have the name `title`.
    private func matches(_ rows: [Node], _ title: String) throws -> [Int] {
        try controls.rowTitles(rows).enumerated().filter { _, labels in
            labels?.allSatisfy { ChatWindow.row($0, canBe: title) } == true
        }.map(\.offset)
    }

    // spectra-scenario: line-ax-export / Compare a name with the rows of the chat list / Rows and the names they can have
    @Test(arguments: [
        (["讀書會, 明天見, 昨天", "讀書會二, 好, 昨天"], "讀書會", 0),
        (["讀書會, 5人, 明天見, 昨天"], "讀書會", 0),
        (["讀書會, 3人, 好, 昨天"], "讀書會", 0),
        (["讀書會, 5人, 好, 明天見, 昨天"], "讀書會", 0),
        (["好, 好, 昨天", "工作, 週會, 12人, 好, 昨天"], "工作, 週會", 1),
        (["小明, 小華, 3人, 好, 昨天", "小明, 好, 昨天"], "小明", 1),
        (["小明, 小華, 3人, 好, 昨天", "小明, 好, 明天見, 昨天"], "小明", 1),
        (["讀書會, 二, 好, 昨天"], "讀書會", 0),
        (["讀書會, 二, 好, 昨天"], "讀書會, 二", 0),
        (["工作, 週會"], "工作, 週會", 0),
    ] as [([String], String, Int)])
    func theOnlyRowThatCanHaveTheName(titles: [String], title: String, index: Int) throws {
        for onRow in [false, true] {
            #expect(try matches(titles.map { row($0, onRow: onRow) }, title) == [index])
        }
    }

    // spectra-scenario: line-ax-export / Compare a name with the rows of the chat list / Rows and the names they can have
    @Test(arguments: [
        (["讀書會, 明天見, 昨天", "讀書會, 5人, 好, 昨天"], "讀書會", 2),
        (["讀書會, 二, 好, 昨天", "讀書會, 好, 昨天"], "讀書會", 2),
        (["讀書會, 明天見, 昨天"], "讀書", 0),
        (["小明, 讀書會, 昨天"], "讀書會", 0),
        (["讀書會, 預覽"], "讀書會", 0),
        (["工作, 週會, 12人, 好, 昨天"], "工作", 0),
        (["", "小明, 小華, 3人, 好, 昨天"], "小明", 0),
        (["讀書會, 二, 好, 昨天"], "讀書會, 二, 好", 0),
        (["讀書會, 好, 昨天"], "讀書會, 好", 0),
        (["讀書會, 好, 昨天"], "讀書會, 好, 昨天", 0),
        (["讀書會，明天見，昨天"], "讀書會", 0),
        ([""], "讀書會", 0),
    ] as [([String], String, Int)])
    func noRowOrEveryRowCanHaveTheName(titles: [String], title: String, count: Int) throws {
        #expect(try matches(titles.map { row($0) }, title).count == count)
    }

    @Test func rowAndCellMustAgree() throws {
        let mixed = Node(role: "AXRow", title: "讀書會, 好, 昨天", children: [Node(role: "AXCell", title: "其他, 好, 昨天")])
        #expect(try matches([mixed], "讀書會").isEmpty)
    }

    @Test func requestedTitleIsReducedLikeTheHeader() throws {
        #expect(try ChatWindow.select(["讀書會"], title: "讀書會, 5人", headerOf: { $0 }) == "讀書會")
    }
}
