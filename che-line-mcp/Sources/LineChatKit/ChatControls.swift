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
    /// The only row that can be the chat `title`, and that row's title.
    func namedCell(_ rows: [Node], title: String) throws -> (cell: Node, label: String) {
        let matches = rows.compactMap(titledCell).filter { found in
            found.labels.allSatisfy { ChatWindow.row($0, canBe: title) }
        }
        guard let one = matches.first else { throw ReadFailure("chat_window_not_found") }
        guard matches.count == 1 else { throw ReadFailure("chat_ambiguous") }
        return (one.cell, one.labels[0])
    }

    /// The cells of the open chat `original`, for the way back, and of the
    /// chat `target`. Each refusal has its own code: the user has to know
    /// which of the two chats to rename. `requirePress` throws for a cell that
    /// cannot be pressed; the open chat's is asked first, before the target
    /// is looked for.
    func pairedCells(_ rows: [Node], original: String, target: String, same: (Node, Node) -> Bool,
                     requirePress: (Node) throws -> Void) throws -> (original: Node, target: Node) {
        let first: Node
        do {
            first = try namedCell(rows, title: original).cell
        } catch let failure as ReadFailure where failure.reason == "chat_ambiguous" {
            throw ReadFailure("open_chat_ambiguous")
        }
        try requirePress(first)
        let second = try namedCell(rows, title: target).cell
        try requirePress(second)
        guard !same(first, second) else { throw ReadFailure("chat_shares_open_row") }
        return (first, second)
    }

    /// The title now of `cell`, which `namedCell` found for `title` before.
    /// A message that came in since may hold anything, a member count too,
    /// so the title only has to start with the name; the header confirms.
    func checkedCell(_ cell: Node, in rows: [Node], title: String, same: (Node, Node) -> Bool) throws -> String {
        guard let found = rows.compactMap(titledCell).first(where: { same($0.cell, cell) }),
              found.labels.allSatisfy({ $0 == title || $0.hasPrefix(title + ", ") })
        else { throw ReadFailure("view_changed") }
        return found.labels[0]
    }

    /// The titles of each row, nil when it has none. Rows that LINE has
    /// removed are left out: its list goes on naming them. `check` runs
    /// before every row and can stop a read that takes too long.
    func rowTitles(_ rows: [Node], check: () throws -> Void = {}) rethrows -> [[String]?] {
        var titles: [[String]?] = []
        for row in rows {
            try check()
            // Asked only of a row without a title, and last: LINE can remove
            // a row while it is being read.
            let labels = titledCell(row)?.labels
            if labels == nil, isRemoved(row) { continue }
            titles.append(labels)
        }
        return titles
    }

    /// The cell of a chat list row with its title attributes, the cell's
    /// first. LINE 26.7 has a button in its place, and replaces it when the
    /// row changes while the row goes on listing the old one, which has no
    /// role any more. Nil without a title. Never infer the selected
    /// conversation from the row's index.
    private func titledCell(_ row: Node) -> (cell: Node, labels: [String])? {
        let cells = children(row)
        guard role(row) == kAXRowRole, cells.count == 1, let listed = cells.first,
              let cell = named(listed, or: { buttonNow(row) }) else { return nil }
        let labels = [cell, row].map { attribute($0, kAXTitleAttribute) }.filter { !$0.isEmpty }
        return labels.isEmpty ? nil : (cell, labels)
    }

    /// `listed`, or the row's present button when `listed` has no role left.
    private func named(_ listed: Node, or current: () -> Node?) -> Node? {
        let kinds = [kAXCellRole, kAXButtonRole], kind = role(listed)
        guard kind.isEmpty else { return kinds.contains(kind) ? listed : nil }
        return current().flatMap { kinds.contains(role($0)) ? $0 : nil }
    }
}
