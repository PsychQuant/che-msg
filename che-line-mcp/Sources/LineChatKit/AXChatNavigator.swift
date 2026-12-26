import ApplicationServices
import Foundation
import LineLocalReader

/// A bounded visit to a single existing LINE process. No side effects in
/// init. Window enumeration never walks into either list's message values.
final class AXChatNavigator: ChatNavigator {
    private let ui: AXClient
    private let monitor: ActivationMonitor
    private let window: AXUIElement
    private let sidebar: AXUIElement?
    private var originalCell: AXUIElement?
    private var targetCell: AXUIElement?
    private var originalName: String?

    init(title: String?) throws {
        if let title, !ChatWindow.validTitle(title) { throw ReadFailure("invalid_arguments") }
        let ui = try AXClient()
        let monitor = try ActivationMonitor(ui)
        try monitor.check()
        let windows = try Self.chatWindows(ui)
        let root: AXUIElement
        do {
            root = try ChatWindow.select(windows, title: title, titleOf: ChatWindow.title)
        } catch let failure as ReadFailure where failure.reason == "chat_window_not_found" {
            let selectable = windows.filter { ChatControls.live.sidebar(in: $0) != nil }
            guard selectable.count == 1, let only = selectable.first else { throw failure }
            root = only
        }
        self.ui = ui
        self.monitor = monitor
        self.window = root
        self.sidebar = ChatControls.live.sidebar(in: root)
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

    private func rows() throws -> [AXUIElement] {
        try check()
        guard let sidebar, ui.belongsToLine(sidebar),
              AX.same(sidebar, ChatControls.live.sidebar(in: window)) else { throw ReadFailure("view_changed") }
        var count: CFIndex = 0
        let key = kAXChildrenAttribute as CFString
        guard AXUIElementGetAttributeValueCount(sidebar, key, &count) == .success,
              (1...2048).contains(count) else { throw ReadFailure("sidebar_unavailable") }
        var result: CFArray?
        guard AXUIElementCopyAttributeValues(sidebar, key, 0, count, &result) == .success,
              let result = result as? [AXUIElement], result.count == count else {
            throw ReadFailure("sidebar_unavailable")
        }
        return result
    }

    private func cell(in rows: [AXUIElement], title: String) throws -> AXUIElement {
        let button = try ChatControls.live.namedCell(rows, title: title).cell
        try requirePress(button)
        return button
    }

    private func requirePress(_ button: AXUIElement) throws {
        guard ui.belongsToLine(button), AX.flag(button, kAXEnabledAttribute),
              AX.actions(button).contains(kAXPressAction) else { throw ReadFailure("press_required") }
    }

    func validatePair(original: String, target: String) throws {
        let candidates = try rows()
        let first = try cell(in: candidates, title: original)
        let second = try cell(in: candidates, title: target)
        guard !AX.same(first, second) else { throw ReadFailure("chat_ambiguous") }
        originalCell = first
        targetCell = second
        originalName = original
    }

    func select(_ title: String, from expected: String) throws {
        guard let control = title == originalName ? originalCell : targetCell else { throw ReadFailure("view_changed") }
        let label = try ChatControls.live.checkedCell(control, in: rows(), title: title) { AX.same($0, $1) }
        try requirePress(control)
        guard try selected() == expected else { throw ReadFailure("view_changed") }
        try monitor.check()
        // Never retry an unconfirmed action or change the focused element.
        let code = AXUIElementPerformAction(control, kAXPressAction as CFString)
        guard code == .success || code == .cannotComplete else { throw ReadFailure("action_unconfirmed") }
        let deadline = ContinuousClock.now + .seconds(5)
        var watch = SelectionWatch(expected: expected, title: title, label: label)
        repeat {
            monitor.wait(0.15)
            try monitor.check()
            switch try watch.observe(ChatWindow.title(of: window)) {
            case .waiting: continue
            case .opened: try check(); return
            case .other(let other): try check(); throw OtherChatOpened(title: other)
            }
        } while ContinuousClock.now < deadline
        throw ReadFailure("selection_unconfirmed")
    }
}
