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
        (["好, 好, 昨天", "工作, 週會, 12人, 好, 昨天"], "工作, 週會", 1),
        (["小明, 小華, 3人, 好, 昨天", "小明, 好, 昨天"], "小明", 1),
        (["小明, 小華, 3人, 好, 昨天", "小明, 好, 明天見, 昨天"], "小明", 1),
        (["讀書會, 二, 好, 昨天"], "讀書會", 0),
        (["讀書會, 二, 好, 昨天"], "讀書會, 二", 0),
        (["工作, 週會"], "工作, 週會", 0),
    ] as [([String], String, Int)])
    func theOnlyRowThatCanHaveTheName(titles: [String], title: String, index: Int) throws {
        for onRow in [false, true] {
            let rows = titles.map { row($0, onRow: onRow) }
            let found = try controls.namedCell(rows, title: title)
            #expect(found.cell == rows[index].children[0])
            #expect(found.label == titles[index])
        }
    }

    // spectra-scenario: line-ax-export / Find the row of a named chat / Rows and the title they match
    @Test(arguments: [
        (["讀書會, 明天見, 昨天", "讀書會, 5人, 好, 昨天"], "讀書會", "chat_ambiguous"),
        (["讀書會, 二, 好, 昨天", "讀書會, 好, 昨天"], "讀書會", "chat_ambiguous"),
        (["讀書會, 明天見, 昨天"], "讀書", "chat_window_not_found"),
        (["小明, 讀書會, 昨天"], "讀書會", "chat_window_not_found"),
        (["讀書會, 預覽"], "讀書會", "chat_window_not_found"),
        (["工作, 週會, 12人, 好, 昨天"], "工作", "chat_window_not_found"),
        (["", "小明, 小華, 3人, 好, 昨天"], "小明", "chat_window_not_found"),
        (["讀書會, 二, 好, 昨天"], "讀書會, 二, 好", "chat_window_not_found"),
        (["讀書會, 好, 昨天"], "讀書會, 好", "chat_window_not_found"),
        (["讀書會, 好, 昨天"], "讀書會, 好, 昨天", "chat_window_not_found"),
        (["讀書會，明天見，昨天"], "讀書會", "chat_window_not_found"),
        ([""], "讀書會", "chat_window_not_found"),
    ] as [([String], String, String)])
    func otherRowsAreRefused(titles: [String], title: String, reason: String) {
        #expect(throws: ReadFailure(reason)) {
            try controls.namedCell(titles.map { row($0) }, title: title)
        }
    }

    // spectra-scenario: line-ax-export / Restore the original conversation / A message arrives during the capture
    @Test(arguments: [
        ("小明, 好, 昨天", nil), ("小明, 晚餐, 3人, 7點, 昨天", nil), ("小明, 好, 明天見, 昨天", nil),
        ("小美, 好, 昨天", "view_changed"), ("小明二, 好, 昨天", "view_changed"), ("", "view_changed"),
    ] as [(String, String?)])
    func theCheckedRowIsKnownAgainWhateverItsMessageSays(title: String, reason: String?) throws {
        // Two rows that both start with the name: only the checked one counts.
        let rows = [row("小明, 早, 昨天"), row(title)]
        let find = { try controls.checkedCell(rows[1].children[0], in: rows, title: "小明", same: ==) }
        if let reason {
            #expect(throws: ReadFailure(reason)) { try find() }
        } else {
            #expect(try find() == title)
        }
        #expect(throws: ReadFailure("view_changed")) {
            try controls.checkedCell(Node(role: "AXCell", title: "小明, 走了, 昨天"), in: rows, title: "小明", same: ==)
        }
    }

    // spectra-scenario: line-ax-export / A name is not unique / Which name is refused
    @Test(arguments: [
        (["小明, 早, 昨天", "讀書會, 好, 昨天", "讀書會, 5人, 好, 昨天"], "小明", "讀書會", "chat_ambiguous"),
        (["小明, 早, 昨天", "小明, 5人, 好, 昨天", "讀書會, 好, 昨天"], "小明", "讀書會", "open_chat_ambiguous"),
        (["小明, 早, 昨天", "小明, 好, 昨天", "讀書會, 好, 昨天", "讀書會, 早, 昨天"], "小明", "讀書會", "open_chat_ambiguous"),
        (["讀書會, 二, 好, 昨天"], "讀書會, 二", "讀書會", "chat_shares_open_row"),
    ] as [([String], String, String, String)])
    func theRefusalSaysWhichNameIsNotUnique(titles: [String], open: String, target: String, reason: String) {
        #expect(throws: ReadFailure(reason)) {
            try controls.pairedCells(titles.map { row($0) }, original: open, target: target, same: ==, requirePress: { _ in })
        }
    }

    // spectra-scenario: line-ax-export / Return to a chat of the same name / The open chat's row looks like a group
    @Test func theWayBackLeadsToTheNamesake() throws {
        let rows = [row("小明, 晚餐, 3人, 7點, 昨天"), row("小明, 好, 昨天"), row("讀書會, 早, 昨天")]
        let cells = try controls.pairedCells(rows, original: "小明", target: "讀書會", same: ==, requirePress: { _ in })
        #expect(cells.original == rows[1].children[0] && cells.target == rows[2].children[0])
        // The header of the namesake shows the same name, so the way back counts as confirmed.
        var back = SelectionWatch(expected: "讀書會", title: "小明", label: "小明, 好, 昨天")
        #expect(try back.observe("小明") == .waiting)
        #expect(try back.observe("小明") == .opened)
        #expect(throws: ReadFailure("chat_window_not_found")) {
            try controls.pairedCells([rows[0], rows[2]], original: "小明", target: "讀書會", same: ==, requirePress: { _ in })
        }
    }

    @Test(arguments: [["小明, 早, 昨天"], ["小明, 早, 昨天", "讀書會, 好, 昨天", "讀書會, 早, 昨天"]])
    func anOpenChatThatCannotBePressedIsSaidFirst(titles: [String]) {
        #expect(throws: ReadFailure("press_required")) {
            try controls.pairedCells(titles.map { row($0) }, original: "小明", target: "讀書會", same: ==,
                                     requirePress: { _ in throw ReadFailure("press_required") })
        }
    }

    @Test func rowAndCellMustAgree() {
        let mixed = Node(role: "AXRow", title: "讀書會, 好, 昨天", children: [Node(role: "AXCell", title: "其他, 好, 昨天")])
        #expect(throws: ReadFailure("chat_window_not_found")) { try controls.namedCell([mixed], title: "讀書會") }
    }

    private func watch(_ headers: [String?], title: String = "讀書會",
                       label: String = "讀書會, 二, 好, 昨天") throws -> SelectionWatch.Step {
        var watch = SelectionWatch(expected: "A", title: title, label: label)
        var step = SelectionWatch.Step.waiting
        for header in headers {
            step = try watch.observe(header)
            if step != .waiting { return step }
        }
        return step
    }

    // spectra-scenario: line-ax-export / The pressed row belongs to another name / Another reading of the pressed row
    @Test func headerDecidesWhatThePressOpened() throws {
        #expect(try watch(["A", nil, "讀書會", "讀書會"]) == .opened)
        #expect(try watch(["A", "讀書會, 二", "讀書會, 二"]) == .other("讀書會, 二"))
        #expect(try watch(["讀書會", nil, "讀書會"]) == .waiting)
        #expect(try watch(["讀書會, 二", "讀書會"]) == .waiting)
        #expect(try watch(["A", "A", "A"]) == .waiting)
        // The member count was part of somebody's message.
        #expect(try watch(["小明", "小明"], title: "小明, 小華", label: "小明, 小華, 3人, 好, 昨天") == .other("小明"))
    }

    // spectra-scenario: line-ax-export / Respect manual intervention
    @Test func anUnrelatedHeaderIsAManualSelection() {
        #expect(throws: ReadFailure("view_changed")) { try watch(["A", "C"]) }
        #expect(throws: ReadFailure("view_changed")) { try watch(["讀書"]) }
    }

    @Test func requestedTitleIsReducedLikeTheHeader() throws {
        #expect(try ChatWindow.select(["讀書會"], title: "讀書會, 5人", titleOf: { $0 }) == "讀書會")
    }
}
