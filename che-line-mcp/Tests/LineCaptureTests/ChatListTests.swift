import ApplicationServices
import LineLocalReader
import Testing
@testable import LineChatKit

/// All row titles here are synthetic.
struct ChatListTests {
    struct Node: Equatable {
        var role = "AXRow"
        var title = ""
        var children: [Node] = []
    }

    private let controls = ChatControls<Node>(role: { $0.role }, attribute: { node, key in
        #expect(key == kAXTitleAttribute)
        return node.title
    }, children: { $0.children })

    private static func row(_ title: String) -> Node {
        Node(children: [Node(role: "AXCell", title: title)])
    }

    private func search(_ rows: [Node], _ query: String, limit: Int = 20) throws -> ChatListResult {
        ChatList.search(try controls.rowTitles(rows), query: query, limit: limit)
    }

    // spectra-scenario: line-ax-export / Search the rows of the chat list / Queries and the names they find
    @Test(arguments: [
        ("小晴", ["小晴🌻"]), ("study", ["Study Group"]), ("ＳＴＵＤＹgroup", ["Study Group"]),
        ("工作", ["工作"]), ("週會", []), ("你好", []), ("昨天", []), (" 小 晴 ", ["小晴🌻"]), ("，", []),
    ] as [(String, [String])])
    func onlyNamesAreCompared(query: String, names: [String]) throws {
        let rows = ["小晴🌻, 明天見, 昨天", "Study Group, 5人, 小晴到了, 昨天",
                    "工作, 週會, 12人, 好, 昨天", "讀書會, 小晴, 你好, 昨天"].map(Self.row)
        let found = try search(rows, query)
        #expect(found.items.map(\.title) == names)
        #expect(found.status == (names.isEmpty ? "not_found" : "found"))
        // One name may go on after its first `, `, so a miss is not certain.
        #expect(found.rowCount == 4 && found.unreadableRowCount == 0 && found.partial)
        #expect((found.message != nil) == names.isEmpty)
    }

    // spectra-scenario: line-ax-export / Search the rows of the chat list / Rows that cannot be read are counted
    @Test func unreadableRowsAreCountedNotHidden() throws {
        let found = try search([Self.row("讀書會, 好, 昨天"), Self.row(""), Node()], "小晴")
        #expect(found.status == "not_found" && found.items.isEmpty && found.matchCount == 0)
        #expect(found.rowCount == 3 && found.unreadableRowCount == 2 && found.partial)
        #expect(found.message?.contains("有 2 列讀不到") == true && found.message?.contains("不指定名稱") == true)
        let complete = try search([Self.row("讀書會, 好, 昨天")], "小晴")
        #expect(complete.status == "not_found" && complete.message == nil && !complete.partial)
    }

    // spectra-scenario: line-ax-export / Search the rows of the chat list / Two chats with one name
    @Test func aNameOfTwoRowsIsNotUnique() throws {
        let found = try search(["讀書會, 好, 昨天", "讀書會, 5人, 好, 昨天", "讀書會二, 好, 昨天"].map(Self.row), "讀書會")
        #expect(found.items.map(\.title) == ["讀書會", "讀書會", "讀書會二"])
        #expect(found.items.map(\.unique) == [false, false, true])
        #expect(!found.items.map(\.wholeName).contains(false))
    }

    // spectra-scenario: line-ax-export / Search the rows of the chat list / A message never passes for a name
    @Test(arguments: [
        ("小晴, 會議密碼 4321, 5人, 請保密, 昨天", false), ("小晴, 會議密碼 4321, 請保密, 昨天", true),
        ("小晴, 會議密碼 4321, 昨天", true), ("小晴, 5人, 會議密碼 4321, 昨天", true),
    ] as [(String, Bool)])
    func messageTextIsNeitherComparedNorReturned(label: String, unique: Bool) throws {
        #expect(try search([Self.row(label)], "4321").items.isEmpty)
        let named = try search([Self.row(label)], "小晴")
        #expect(named.items.map(\.title) == ["小晴"] && named.items.map(\.unique) == [unique])
        let whole = ["小晴, 會議密碼 4321, 昨天", "小晴, 5人, 會議密碼 4321, 昨天"].contains(label)
        #expect(named.items.map(\.wholeName) == [whole])
        #expect(!String(decoding: try lineJSON(named), as: UTF8.self).contains("4321"))
    }

    /// The download looks at every row with a title, also at one this
    /// search cannot name.
    @Test func aRowWithoutAClearNameStillCounts() throws {
        var other = Self.row("讀書會, 二")
        other.title = "讀書會, 二, 好, 昨天"
        let rows = [Self.row("讀書會, 二"), other]
        let result = try search(rows, "二")
        #expect(result.unreadableRowCount == 1 && result.items.map(\.title) == ["讀書會, 二"])
        #expect(result.items.map(\.unique) == [false])
        #expect(throws: ReadFailure("chat_ambiguous")) { try controls.namedCell(rows, title: "讀書會, 二") }
    }

    // spectra-scenario: line-ax-export / Search the rows of the chat list / More matches than the limit
    @Test func leavingOutAMatchIsPartial() throws {
        let found = try search(["讀書會一, 好, 昨天", "讀書會二, 好, 昨天", "讀書會三, 好, 昨天"].map(Self.row), "讀書會", limit: 2)
        #expect(found.items.map(\.title) == ["讀書會一", "讀書會二"])
        #expect(found.matchCount == 3 && found.partial && found.unreadableRowCount == 0)
    }

    /// `unique` has to agree with the lookup of the download.
    @Test(arguments: [
        "小晴🌻, 好, 昨天", "讀書會, 5人, 好, 昨天", "工作, 週會, 12人, 好, 昨天", "讀書會, 二, 好, 昨天", "讀書會, 預覽",
        "讀書會", "讀書會, 5人", "小晴, 晚餐, 3人, 7點, 昨天", ", 好, 昨天", "讀書會 , 好, 昨天",
    ])
    func uniqueNamesAreFoundByTheDownload(label: String) throws {
        let rows = [Self.row(label), Self.row("別的聊天室, 好, 昨天")]
        for item in try search(rows, String(label.prefix(1))).items where item.title != "別的聊天室" {
            let title = ChatWindow.name(from: item.title)
            let accepted = ChatWindow.validTitle(title) && (try? controls.namedCell(rows, title: title).label) == label
            #expect(item.unique == accepted, "\(item.title)")
        }
    }

    @Test func aRowThatDisagreesWithItsCellIsUnreadable() throws {
        var row = Self.row("讀書會, 好, 昨天")
        row.title = "別的, 好, 昨天"
        let conflicting = try search([row], "讀書會")
        #expect(conflicting.unreadableRowCount == 1 && conflicting.items.isEmpty)
        row.title = "讀書會, 好, 昨天"
        let agreeing = try search([row], "讀書會")
        #expect(agreeing.matchCount == 1)
    }

    // spectra-scenario: line-ax-export / Search the rows of the chat list / Rows as LINE 26.7 builds them
    @Test(arguments: ["AXCell", "AXButton"])
    func theOnlyChildOfARowNamesItsChat(role: String) throws {
        let cell = Node(role: role, title: "小晴🌻, 好, 昨天")
        let rows = [Node(children: [cell]), Self.row("讀書會, 好, 昨天")]
        let found = try search(rows, "小晴")
        #expect(found.items == [.init(title: "小晴🌻", unique: true, wholeName: true)] && found.unreadableRowCount == 0)
        #expect(try controls.namedCell(rows, title: "小晴🌻").cell == cell)
        #expect(try controls.checkedCell(cell, in: rows, title: "小晴🌻", same: ==) == cell.title)
    }

    /// LINE replaces the button of a row, but the row goes on listing the old
    /// one, which no longer answers; rows it removed stay in the list too.
    private struct ReplacedButtons {
        let removed = Node(role: "removed")
        let stale = Node(role: "")
        var button: Node?
        var controls: ChatControls<Node> {
            ChatControls(role: { $0.role == "removed" ? "" : $0.role }, attribute: { node, _ in node.title }, children: { $0.children },
                         buttonNow: { _ in button }, isRemoved: { $0.role == "removed" })
        }
    }

    // spectra-scenario: line-ax-export / Search the rows of the chat list / LINE has replaced the button of a row
    @Test func aReplacedButtonIsReadFromItsRow() throws {
        let label = "小晴🌻, 好, 昨天", now = Node(role: "AXButton", title: label)
        var list = ReplacedButtons()
        list.button = now
        let row = Node(children: [list.stale])
        let rows = [row, Self.row("讀書會, 好, 昨天")]
        let found = ChatList.search(try list.controls.rowTitles(rows), query: "小晴", limit: 20)
        #expect(found.items == [.init(title: "小晴🌻", unique: true, wholeName: true)] && found.unreadableRowCount == 0)
        #expect(try list.controls.namedCell(rows, title: "小晴🌻").cell == now)
    }

    /// LINE can remove a row after its first answer.
    @Test func aRowRemovedWhileItIsReadIsNotCounted() throws {
        var asked = 0
        let controls = ChatControls<Node>(role: { _ in asked += 1; return asked == 1 ? "AXRow" : "" }, attribute: { _, _ in "" },
                                          children: { $0.children }, isRemoved: { _ in asked > 0 })
        #expect(try controls.rowTitles([Node(children: [Node(role: "")])]).isEmpty)
    }

    @Test func aReadableRowIsNotAskedAgain() throws {
        let controls = ChatControls<Node>(role: { $0.role }, attribute: { node, _ in node.title }, children: { $0.children },
                                          buttonNow: { _ in Issue.record("asked for a button it has"); return nil },
                                          isRemoved: { _ in Issue.record("asked whether it is there"); return false })
        #expect(try controls.rowTitles([Self.row("讀書會, 好, 昨天")]) == [["讀書會, 好, 昨天"]])
    }

    @Test func onlyAChildWithoutARoleIsReplaced() throws {
        var list = ReplacedButtons()
        list.button = Node(role: "AXButton", title: "小晴🌻, 好, 昨天")
        #expect(try list.controls.rowTitles([Node(children: [Node(role: "AXStaticText", title: "讀書會")])]) == [nil])
        list.button?.role = "AXGroup"
        #expect(try list.controls.rowTitles([Node(children: [list.stale])]) == [nil])
    }

    @Test func aRowWhoseButtonIsStillMissingIsUnreadable() throws {
        let list = ReplacedButtons()
        let rows = [Node(children: [list.stale]), Self.row("讀書會, 好, 昨天")]
        let found = ChatList.search(try list.controls.rowTitles(rows), query: "小晴", limit: 20)
        #expect(found.rowCount == 2 && found.unreadableRowCount == 1 && found.partial)
    }

    /// Only the row's own answer that it is gone leaves it out: one that did
    /// not answer in time may still be a chat.
    // spectra-scenario: line-ax-export / Search the rows of the chat list / Rows that LINE has removed
    @Test func removedRowsAreNotCounted() throws {
        let list = ReplacedButtons()
        let read = Self.row("讀書會, 好, 昨天")
        let found = ChatList.search(try list.controls.rowTitles([list.removed, read, list.removed]), query: "小晴", limit: 20)
        #expect(found.rowCount == 1 && found.unreadableRowCount == 0 && !found.partial && found.message == nil)
        let silent = ChatList.search(try list.controls.rowTitles([Node(role: ""), read]), query: "小晴", limit: 20)
        #expect(silent.rowCount == 2 && silent.unreadableRowCount == 1)
    }

    @Test func otherChildrenDoNotNameAChat() throws {
        let label = "讀書會, 好, 昨天"
        let rows = [Node(children: [Node(role: "AXStaticText", title: label)]), Node(role: "AXGroup", children: [Node(role: "AXButton", title: label)]),
                    Node(children: [Node(role: "AXButton", title: label), Node(role: "AXButton", title: label)]), Node(role: "", title: "")]
        let found = try search(rows, "讀書會")
        #expect(found.unreadableRowCount == 4 && found.items.isEmpty)
    }

    @Test func aReadThatTakesTooLongStops() throws {
        var checks = 0
        let error = #expect(throws: ReadFailure.self) {
            try controls.rowTitles(Array(repeating: Self.row("讀書會, 好, 昨天"), count: 5)) {
                checks += 1
                if checks == 3 { throw ReadFailure("chat_list_unavailable") }
            }
        }
        #expect(error?.reason == "chat_list_unavailable" && checks == 3)
    }
}
