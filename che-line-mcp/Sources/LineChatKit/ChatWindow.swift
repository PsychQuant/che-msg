import ApplicationServices
import Foundation
import LineLocalReader

package enum ChatWindow {
    package static func validTitle(_ title: String) -> Bool {
        !title.isEmpty && title.unicodeScalars.count <= 256 &&
            title == title.trimmingCharacters(in: .whitespacesAndNewlines) &&
            title.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }

    package static func select<Node>(_ candidates: [Node], title: String?,
                             titleOf: (Node) -> String?) throws -> Node {
        guard let title else {
            guard candidates.count == 1, let target = candidates.first else { throw ReadFailure("chat_unconfirmed") }
            return target
        }
        let wanted = name(from: title)
        guard validTitle(wanted) else { throw ReadFailure("invalid_arguments") }
        let matches = candidates.filter { titleOf($0) == wanted }
        guard !matches.isEmpty else { throw ReadFailure("chat_window_not_found") }
        guard matches.count == 1, let match = matches.first else { throw ReadFailure("chat_ambiguous") }
        return match
    }
}

extension ChatControls {
    /// The chat header is a label next to the split containing the message
    /// list and composer. LINE 26.7 puts an advertisement text there, then
    /// an `AXGrowArea`, then the header's buttons: the first one with a
    /// title names the chat. Never search rows or their previews.
    func header(in root: Node) -> Node? {
        var labels = [Node]()
        var remaining = 256
        func visit(_ parent: Node, depth: Int) -> Bool {
            let group = children(parent)
            guard depth <= 10, group.count <= remaining else { return false }
            remaining -= group.count
            for item in group where [kAXGroupRole, kAXSplitGroupRole].contains(role(item)) {
                let items = children(item)
                if role(item) == kAXSplitGroupRole, items.filter({ role($0) == kAXListRole }).count == 1,
                   items.filter({ role($0) == kAXTextAreaRole }).count == 1 {
                    labels += headerLabels(in: group)
                } else if !visit(item, depth: depth + 1) { return false }
            }
            return true
        }
        guard visit(root, depth: 0), labels.count == 1 else { return nil }
        return labels.first
    }

    private func headerLabels(in group: [Node]) -> [Node] {
        let separators = group.indices.filter { role(group[$0]) == kAXGrowAreaRole }
        guard let separator = separators.first else { return group.filter { role($0) == kAXStaticTextRole } }
        // Two separators: which side is the header is not known.
        guard separators.count == 1 else { return [] }
        let button = group[(separator + 1)...].first {
            role($0) == kAXButtonRole && !attribute($0, kAXTitleAttribute).isEmpty
        }
        return button.map { [$0] } ?? []
    }
}

/// What the header of a chat window says about the open chat.
enum HeaderName: Equatable {
    case name(String)
    /// No label, or one that is not a chat's name.
    case none
    /// One label with two different texts.
    case conflicting
}

extension ChatControls {
    func headerName(in root: Node) -> HeaderName {
        guard let label = header(in: root) else { return .none }
        let keys = role(label) == kAXButtonRole ? [kAXTitleAttribute] : [kAXTitleAttribute, kAXValueAttribute]
        let names = Set(keys.map { attribute(label, $0) }.filter { !$0.isEmpty })
        guard let text = names.first else { return .none }
        guard names.count == 1 else { return .conflicting }
        guard !ChatWindow.notNames.contains(text) else { return .none }
        return .name(ChatWindow.name(from: text))
    }
}

extension ChatWindow {
    /// Texts beside the message pane that are not a chat's name: the
    /// advertisement label, and the header's own controls, which come first
    /// when the button with the name has no title.
    static let notNames: Set<String> = [
        LoadedLibrary.advertisementLabel, "撥號", "其他功能", "聊天選單", "聊天室選單", "Chat menu", "Chat options",
    ]

    /// `label` without a group's member count: `讀書會, 5人` gives `讀書會`.
    static func name(from label: String) -> String {
        guard let count = label.range(of: ", [0-9][0-9,]*人$", options: .regularExpression),
              count.lowerBound > label.startIndex else { return label }
        return String(label[..<count.lowerBound])
    }

    enum RowMatch { case no, yes, unclear }

    /// Whether the title of a chat list row is that of the chat `title`.
    /// It is `<name>, <last message>, <date>`, or for a group
    /// `<name>, N人, <last message>, <date>`, and both the name and the
    /// message may hold `, `. The first field is certainly the name when a
    /// member count follows it or there are just three fields. A later
    /// count can belong to the group whose name stands before it, or to
    /// the last message of a chat with a shorter name, which anybody can
    /// write. Such a row, and one without a count, is `unclear`: pressing
    /// it could open another chat, or leave no way back to the open one.
    static func row(_ label: String, names title: String) -> RowMatch {
        let fields = label.components(separatedBy: ", ")
        guard fields.count >= 3 else { return label == title ? .yes : .no }
        let count = fields.indices.dropFirst().dropLast(2).first {
            fields[$0].range(of: "^[0-9][0-9,]*人$", options: .regularExpression) != nil
        }
        if count == 1 || fields.count == 3 { return fields[0] == title ? .yes : .no }
        if let count { return fields[..<count].joined(separator: ", ") == title ? .unclear : .no }
        return label == title || label.hasPrefix(title + ", ") ? .unclear : .no
    }

    package static func title(of window: AXUIElement) -> String? {
        switch ChatControls.live.headerName(in: window) {
        case .name(let name): return name
        case .conflicting: return nil
        case .none:
            let title = AX.string(window, kAXTitleAttribute)
            return title.isEmpty || title == "LINE" ? nil : name(from: title)
        }
    }
}
