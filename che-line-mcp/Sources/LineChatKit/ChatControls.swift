import ApplicationServices
import LineLocalReader

/// Only control labels and structural roles are needed. This reader has
/// no value accessor, and never descends into message lists or editors.
package struct ChatControls<Node> {
    package let role: (Node) -> String
    package let attribute: (Node, String) -> String
    package let children: (Node) -> [Node]
    /// The button a row has now, asked of the row itself.
    let buttonNow: (Node) -> Node?
    /// Whether LINE answered that the element no longer exists.
    let isRemoved: (Node) -> Bool

    package init(role: @escaping (Node) -> String, attribute: @escaping (Node, String) -> String,
                 children: @escaping (Node) -> [Node], buttonNow: @escaping (Node) -> Node? = { _ in nil },
                 isRemoved: @escaping (Node) -> Bool = { _ in false }) {
        self.role = role
        self.attribute = attribute
        self.children = children
        self.buttonNow = buttonNow
        self.isRemoved = isRemoved
    }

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
    package static var live: Self { Self(role: AX.role, attribute: AX.string, children: AX.children,
                                          buttonNow: AX.buttonNow(in:), isRemoved: AX.isRemoved) }
}

extension ChatControls {
    /// The titles of each row, nil when it has none. Rows that LINE has
    /// removed are left out: its list goes on naming them. `check` runs
    /// before every row and can stop a read that takes too long.
    func rowTitles(_ rows: [Node], check: () throws -> Void = {}) rethrows -> [[String]?] {
        var titles: [[String]?] = []
        for row in rows {
            try check()
            // Asked only of a row without a title, and last: LINE can remove
            // a row while it is being read.
            let labels = labels(of: row)
            if labels == nil, isRemoved(row) { continue }
            titles.append(labels)
        }
        return titles
    }

    /// The title attributes of a chat list row's cell and of the row. LINE
    /// 26.7 has a button in place of the cell, and replaces it when the row
    /// changes while the row goes on listing the old one, which has no role
    /// any more. Nil without a title.
    private func labels(of row: Node) -> [String]? {
        let cells = children(row)
        guard role(row) == kAXRowRole, cells.count == 1, let listed = cells.first,
              let cell = named(listed, or: { buttonNow(row) }) else { return nil }
        let labels = [cell, row].map { attribute($0, kAXTitleAttribute) }.filter { !$0.isEmpty }
        return labels.isEmpty ? nil : labels
    }

    /// `listed`, or the row's present button when `listed` has no role left.
    private func named(_ listed: Node, or current: () -> Node?) -> Node? {
        let kinds = [kAXCellRole, kAXButtonRole], kind = role(listed)
        guard kind.isEmpty else { return kinds.contains(kind) ? listed : nil }
        return current().flatMap { kinds.contains(role($0)) ? $0 : nil }
    }
}
