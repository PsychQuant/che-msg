import ApplicationServices
import LineLocalReader

/// Only control labels and structural roles are needed. This reader has
/// no value accessor, and never descends into message lists or editors.
package struct ChatControls<Node> {
    package let role: (Node) -> String
    package let attribute: (Node, String) -> String
    package let children: (Node) -> [Node]

    /// A chat list is distinct from the adjacent contacts and search field.
    /// Keep its element identity only. Never visit a row or read a value.
    package func chatList(in nodes: [Node]) -> Node? {
        var matches: [Node] = []
        var remaining = 256
        func walk(_ group: [Node], depth: Int) -> Bool {
            guard depth <= 10, group.count <= remaining else { return false }
            remaining -= group.count
            for node in group where [kAXSplitGroupRole, kAXGroupRole].contains(role(node)) {
                let items = children(node)
                if role(node) == kAXSplitGroupRole,
                   items.filter({ role($0) == kAXTextAreaRole }).count == 1 {
                    matches += items.filter { role($0) == kAXListRole }
                }
                guard walk(items, depth: depth + 1) else { return false }
            }
            return true
        }
        guard walk(nodes, depth: 0), matches.count == 1 else { return nil }
        return matches.first
    }

    package func sidebar(in window: Node) -> Node? {
        var matches = [Node]()
        for split in children(window) where role(split) == kAXSplitGroupRole {
            let controls = children(split)
            guard controls.filter({ role($0) == kAXTextFieldRole }).count == 1,
                  !controls.contains(where: { role($0) == kAXTextAreaRole }),
                  chatList(in: controls) != nil else { continue }
            matches += controls.filter { role($0) == kAXListRole }
        }
        return matches.count == 1 ? matches.first : nil
    }
}

extension ChatControls where Node == AXUIElement {
    package static var live: Self { Self(role: AX.role, attribute: AX.string, children: AX.children) }
}

extension ChatControls {
    /// The only row that can be the chat `title`, and that row's title.
    func namedCell(_ rows: [Node], title: String) throws -> (cell: Node, label: String) {
        var matches = [(cell: Node, label: String)]()
        for row in rows where role(row) == kAXRowRole {
            let cells = children(row)
            guard cells.count == 1, let cell = cells.first, role(cell) == kAXCellRole else { continue }
            // Only title attributes, from their first character. Never use
            // a substring, or infer the selected conversation from its index.
            let labels = [row, cell].map { attribute($0, kAXTitleAttribute) }.filter { !$0.isEmpty }
            guard let label = labels.last, labels.allSatisfy({ ChatWindow.row($0, canBe: title) }) else { continue }
            matches.append((cell, label))
        }
        guard let one = matches.first else { throw ReadFailure("chat_window_not_found") }
        guard matches.count == 1 else { throw ReadFailure("chat_ambiguous") }
        return one
    }
}
