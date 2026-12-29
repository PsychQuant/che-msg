import ApplicationServices
import Foundation
import LineLocalReader

/// One open chat of the existing LINE process, only read while LINE stays in
/// the background. Pressing a row of the chat list brings LINE 26.7 to the
/// front, so another chat is never opened. Window enumeration never walks
/// into either list's message values.
final class AXOpenChat: OpenChat {
    private let ui: AXClient
    private let monitor: ActivationMonitor
    private let window: AXUIElement

    init(title: String?) throws {
        if let title, !ChatWindow.validTitle(title) { throw ReadFailure("invalid_arguments") }
        let ui = try AXClient()
        let monitor = try ActivationMonitor(ui)
        try monitor.check()
        window = try ChatWindow.select(Self.chatWindows(ui, named: title != nil), title: title, headerOf: ChatWindow.header)
        self.ui = ui
        self.monitor = monitor
        _ = try current()
    }

    private static func chatWindows(_ ui: AXClient, named: Bool = false) throws -> [AXUIElement] {
        let windows = try ChatWindow.listed(AX.attribute(ui.app, kAXWindowsAttribute) as? [AXUIElement], named: named)
        var roots = [AXUIElement]()
        for root in windows {
            guard ui.belongsToLine(root), AX.role(root) == kAXWindowRole, !AX.flag(root, kAXModalAttribute),
                  ![kAXDialogSubrole, kAXSystemDialogSubrole].contains(AX.string(root, kAXSubroleAttribute))
            else { throw ReadFailure("unexpected_panel") }
            let layout = AX.children(root)
            guard !layout.contains(where: { [kAXSheetRole, kAXMenuRole].contains(AX.role($0)) })
            else { throw ReadFailure("unexpected_panel") }
            if ChatControls.live.chatList(in: layout) != nil { roots.append(root) }
        }
        return roots
    }

    var pid: pid_t { ui.pid }

    /// All chat windows, and the index of this one. Throws once LINE has
    /// been in the foreground.
    private func current() throws -> (all: [AXUIElement], own: Int) {
        try monitor.check()
        guard !AX.flag(window, kAXMinimizedAttribute),
              AX.attribute(ui.app, kAXHiddenAttribute) as? Bool == false else { throw ReadFailure("window_unconfirmed") }
        let all = try Self.chatWindows(ui)
        guard let own = all.firstIndex(where: { AX.same($0, window) }) else { throw ReadFailure("window_unconfirmed") }
        return (all, own)
    }

    func headers() throws -> (all: [String?], own: Int) {
        let (all, own) = try current()
        return (all.map(ChatWindow.header), own)
    }

    /// The name of the open chat.
    func selected() throws -> String? {
        _ = try current()
        return ChatWindow.title(of: window)
    }

    func currentList() throws -> AXUIElement {
        _ = try current()
        guard let list = ChatControls.live.chatList(in: AX.children(window)), ui.belongsToLine(list)
        else { throw ReadFailure("chat_unconfirmed") }
        return list
    }
}
