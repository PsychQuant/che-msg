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
        guard validTitle(title) else { throw ReadFailure("invalid_arguments") }
        let matches = candidates.filter { titleOf($0) == title }
        guard !matches.isEmpty else { throw ReadFailure("chat_window_not_found") }
        guard matches.count == 1, let match = matches.first else { throw ReadFailure("chat_ambiguous") }
        return match
    }
}

extension ChatControls {
    /// A 26.7 chat header is a label next to the split containing the
    /// message list and composer. Never search rows or their previews.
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
                    labels += group.filter { role($0) == kAXStaticTextRole }
                } else if !visit(item, depth: depth + 1) { return false }
            }
            return true
        }
        guard visit(root, depth: 0), labels.count == 1 else { return nil }
        return labels.first
    }
}

extension ChatWindow {
    package static func title(of window: AXUIElement) -> String? {
        if let label = ChatControls.live.header(in: window) {
            let names = Set([AX.string(label, kAXTitleAttribute), AX.string(label, kAXValueAttribute)]
                .filter { !$0.isEmpty })
            if names.count == 1 { return names.first }
            if !names.isEmpty { return nil }
        }
        let title = AX.string(window, kAXTitleAttribute)
        return title.isEmpty || title == "LINE" ? nil : title
    }
}
