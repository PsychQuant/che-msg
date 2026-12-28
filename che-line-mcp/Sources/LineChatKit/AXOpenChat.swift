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
        window = try ChatWindow.select(Self.chatWindows(ui), title: title, titleOf: ChatWindow.title)
        self.ui = ui
        self.monitor = monitor
        try check()
    }

    private static func chatWindows(_ ui: AXClient) throws -> [AXUIElement] {
        guard let windows = AX.attribute(ui.app, kAXWindowsAttribute) as? [AXUIElement],
              (1...12).contains(windows.count) else { throw ReadFailure("window_unconfirmed") }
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

    func check() throws {
        try monitor.check()
        guard !AX.flag(window, kAXMinimizedAttribute),
              AX.attribute(ui.app, kAXHiddenAttribute) as? Bool == false,
              try Self.chatWindows(ui).contains(where: { AX.same($0, window) })
        else { throw ReadFailure("window_unconfirmed") }
    }

    func selected() throws -> String? {
        try check()
        return ChatWindow.title(of: window)
    }

    func currentList() throws -> AXUIElement {
        try check()
        guard let list = ChatControls.live.chatList(in: AX.children(window)), ui.belongsToLine(list)
        else { throw ReadFailure("chat_unconfirmed") }
        return list
    }
}
