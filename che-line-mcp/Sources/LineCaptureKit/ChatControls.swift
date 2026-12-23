import ApplicationServices
import LineChatKit

extension ChatControls {
    func opener(in nodes: [Node]) -> Node? {
        let legacy = ["聊天選單", "聊天室選單", "Chat menu", "Chat options"]
        var matches = [Node]()
        var remaining = 256
        func collect(_ group: [Node], depth: Int, inSplit: Bool) -> Bool {
            guard depth <= 10, group.count <= remaining else { return false }
            remaining -= group.count
            for node in group {
                let kind = role(node)
                switch kind {
                case kAXSplitGroupRole, kAXToolbarRole, kAXGroupRole:
                    guard collect(children(node), depth: depth + 1,
                                  inSplit: inSplit || kind == kAXSplitGroupRole) else { return false }
                case kAXButtonRole:
                    let title = attribute(node, kAXTitleAttribute)
                    if (inSplit && title == "其他功能") || legacy.contains(title)
                        || (title.isEmpty && [kAXDescriptionAttribute, kAXHelpAttribute].contains(where: {
                            legacy.contains(attribute(node, $0))
                        })) {
                        matches.append(node)
                    }
                case "": return false
                default: continue
                }
            }
            return true
        }
        guard collect(nodes, depth: 0, inSplit: false), matches.count == 1 else { return nil }
        return matches.first
    }

    func isMenu(_ node: Node) -> Bool {
        let kind = role(node)
        if [kAXUnknownRole, kAXMenuRole].contains(kind) { return true }
        guard kind == kAXWindowRole, attribute(node, kAXSubroleAttribute) == kAXDialogSubrole
        else { return false }
        let entries = children(node)
        guard entries.count <= 48 else { return false }
        var count = 0
        for entry in entries {
            switch role(entry) {
            case kAXButtonRole, kAXMenuItemRole:
                let label = attribute(entry, kAXTitleAttribute)
                if LineAccessibility.isSaveTitle(label) { count += 1 }
                if ["儲存", "存檔", "Save", "保存", "取代", "Replace"].contains(label) { return false }
            case "AXSeparator", kAXStaticTextRole: continue
            default: return false
            }
        }
        return count == 1
    }
}
