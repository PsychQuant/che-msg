import ApplicationServices
import Testing
@testable import LineCaptureKit
@testable import LineChatKit

struct ChatControlTests {
    struct Node: Equatable {
        var role = "AXButton"
        var title = ""
        var help = ""
        var subrole = ""
        var children: [Node] = []
    }

    private var controls: ChatControls<Node> { makeReader() }

    private func makeReader(sidebar: Bool = false) -> ChatControls<Node> {
        ChatControls(role: { $0.role }, attribute: { node, key in
            switch key {
            case kAXTitleAttribute: return node.title
            case kAXHelpAttribute: return node.help
            case kAXSubroleAttribute: return node.subrole
            case kAXDescriptionAttribute: return ""
            default: Issue.record("Unexpected attribute"); return ""
            }
        }, children: { node in
            #expect(!["AXTextArea", "AXList", "AXTable"].contains(node.role))
            if !sidebar { #expect(node.role != "AXRow") }
            return node.children
        })
    }

    // spectra-scenario: line-ax-export / Distinguish adjacent controls
    @Test func selectOnlyUniqueExactSplitGroupButton() {
        let more = Node(title: "其他功能")
        let group = Node(role: "AXSplitGroup", children: [
            Node(title: "撥號"), more, Node(title: "其他功能設定"),
            Node(role: "AXList", children: [more]), Node(role: "AXTextArea", children: [more])])
        let split = Node(role: "AXSplitGroup", children: [group])
        #expect(controls.opener(in: [split]) == more)
        #expect(controls.opener(in: [split, group]) == nil)
        #expect(controls.opener(in: [group, Node(title: "聊天選單")]) == nil)
        #expect(controls.opener(in: [Node(role: "AXSplitGroup", children: [
            Node(title: "撥號", help: "其他功能"), Node(title: "其他功能…")])]) == nil)
        #expect(controls.opener(in: [more]) == nil)
        for title in ["聊天選單", "聊天室選單", "Chat menu", "Chat options"] {
            let button = Node(title: title)
            #expect(controls.opener(in: [Node(role: "AXToolbar", children: [button])]) == button)
        }
    }

    @Test func requireOneMessageListThatSharesItsSplitWithAnEditor() {
        let list = Node(role: "AXList")
        let conversation = Node(role: "AXSplitGroup", children: [list, Node(role: "AXTextArea")])
        let sidebar = Node(role: "AXSplitGroup", children: [list, Node(role: "AXTextField"), conversation])
        #expect(controls.chatList(in: [sidebar]) == list)
        #expect(controls.chatList(in: [conversation, sidebar]) == nil)
        #expect(controls.chatList(in: [list, Node(role: "AXTextArea")]) == nil)
        #expect(controls.chatList(in: [Node(role: "AXSplitGroup", children: [list, list, Node(role: "AXTextArea")])]) == nil)
    }

    @Test func neverChooseTranscriptOrSearchFieldAsSidebar() {
        let contacts = Node(role: "AXList", title: "chats")
        let pane = Node(role: "AXSplitGroup", children: [Node(role: "AXList"), Node(role: "AXTextArea")])
        let group = Node(role: "AXSplitGroup", children: [Node(role: "AXTextField"), contacts, pane])
        #expect(controls.sidebar(in: Node(role: "AXWindow", children: [group])) == contacts)
        #expect(controls.sidebar(in: Node(role: "AXWindow", children: [group, group])) == nil)
        #expect(controls.sidebar(in: Node(role: "AXWindow", children: [pane])) == nil)
        #expect(controls.sidebar(in: Node(role: "AXWindow", children: [Node(role: "AXTextField"), contacts])) == nil)
    }

    @Test func useOnlyAUniqueCellWithAnExactTitleNotPreviewText() throws {
        let controls = makeReader(sidebar: true)
        let cell = Node(role: "AXCell", title: "讀書會")
        let row = Node(role: "AXRow", children: [cell])
        let other = Node(role: "AXRow", children: [Node(role: "AXCell", title: "讀書會二")])
        #expect(try controls.namedCell([row, other], title: "讀書會").cell == cell)
        for rows in [[row, row], [other], [Node(role: "AXRow", title: "其他", children: [cell])],
                     [Node(role: "AXRow", children: [Node(role: "AXCell", help: "讀書會")])],
                     [Node(role: "AXRow", children: [Node(role: "AXCell", title: "讀書會, 預覽")])]] {
            #expect(throws: (any Error).self) { try controls.namedCell(rows, title: "讀書會") }
        }
    }

    @Test func onlyTheHeaderOutsideOfTheMessagePaneQualifies() {
        let label = Node(role: "AXStaticText", title: "讀書會")
        let pane = Node(role: "AXSplitGroup", children: [
            Node(role: "AXList", children: [label]), Node(role: "AXStaticText", title: "status"), Node(role: "AXTextArea")])
        let split = Node(role: "AXSplitGroup", children: [label, pane])
        #expect(controls.header(in: Node(role: "AXWindow", children: [split])) == label)
        #expect(controls.header(in: Node(role: "AXWindow", children: [label, label, pane])) == nil)
        #expect(controls.header(in: Node(role: "AXWindow", children: [pane])) == nil)
    }

    // spectra-scenario: line-ax-export / Classify the dialog menu
    @Test func dialogWithOneCommandIsAMenu() {
        let save = Node(title: "儲存聊天")
        func dialog(_ children: [Node]) -> Node {
            Node(role: "AXWindow", subrole: "AXDialog", children: children)
        }
        #expect(controls.isMenu(dialog([Node(title: "設定"), save])))
        #expect(!controls.isMenu(dialog([save, save])))
        #expect(!controls.isMenu(dialog([Node(title: "儲存"), Node(title: "取消")])))
        #expect(!controls.isMenu(dialog([save, Node(role: "AXTextField")])))
        #expect(!controls.isMenu(Node(role: "AXWindow", children: [save])))
        #expect(controls.isMenu(Node(role: "AXUnknown", children: [save])))
        #expect(controls.isMenu(Node(role: "AXMenu", children: [save])))
        var flow = CaptureFlow(mode: .panel)
        let item = MenuItem(isSave: true, action: .press, focusable: true)
        #expect(flow.step(.menu(Menu(items: [item], focused: 0))) == .act(.press))
    }
}
