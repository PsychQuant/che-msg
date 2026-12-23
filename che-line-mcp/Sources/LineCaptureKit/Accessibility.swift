import ApplicationServices
import Darwin
import Foundation
import LineLocalReader
import LineChatKit

/// Intentionally omits AXValue and arbitrary strings from the diagnostics.
struct Inspection: Encodable {
    var surface = "unknown"
    var frontmost = false
    var hasFocusedWindow = false
    var usedWindowList = false
    var controls = 0
    var targets = 0
    var enabled = false
    var press = false
    var pick = false
    var confirm = false
    var focusable = false
    var focusedInMenu = false
    var selectedInMenu = false
    var otherActions = 0
    var targetFocused = false
    var additionalActions: [String] = []
    var panelButtons: Int?
    var cancelButtons: Int?
    var fileFields: Int?
    var writableFields: Int?
    var panelLocations: Int?
    var pathControls: Int?
    var folderPopups: Int?
    var panelOwnedByLine: Bool?
    var folderMenuItems: Int?
    var folderValuePresent: Bool?
    var folderValueMatches: Bool?
    var nameFieldFocused: Bool?
    var focusedRoles: [String]?
    var focusedGroup: String?
    var promptIdentified: Bool?
    var sheetsInOtherWindows: Int?
    var focusedModal: Bool?

    mutating func recordActions(_ actions: [String]) {
        press = actions.contains(kAXPressAction)
        pick = actions.contains(kAXPickAction)
        confirm = actions.contains(kAXConfirmAction)
        additionalActions = actions.compactMap { action in
            switch action {
            case kAXPressAction, kAXPickAction, kAXConfirmAction: return nil
            case "AXSetFocus", "AXFocus", "SetFocus", "setFocus", "Set focus", "set focus": return "focus"
            case "AXShowMenu", "ShowMenu": return "show_menu"
            case "AXRaise": return "raise"
            case "AXScrollToVisible": return "scroll_to_visible"
            case "AXToggle", "Toggle": return "toggle"
            case "Press", "press": return "custom_press"
            default: return "unknown"
            }
        }
        otherActions = additionalActions.count
    }
    var canOpenMenu = false
    var directoryVerified = false
    var downloadsLabel: Bool?
    var nativeFolderControl: Bool?
    var folderHasPath: Bool?
    var folderPress: Bool?
    var folderShowMenu: Bool?
    var folderMenuPath: Bool?
    var hidden: Bool?
    var canHide: Bool?
    var activationMonitor: Bool?
    var chatPane: Bool?
    var sidebar: SidebarCapabilities?
    var canMinimize: Bool?
    var lineFilename: Bool?
    var generatedFilename: Bool?
    var generatedStem: Bool?
    var doubleExtension: Bool?
    var filenameBlank: Bool?
}

struct MenuBarInspection: Encodable {
    var available = false
    var entries = 0
    var sections = 0
    var commands = 0
    var saveTargets = 0
    var savePressable = false
    var saveShortcut = false
}

struct Observation {
    var view: Surface = .unknown
    var report = Inspection()
    var window: AXUIElement?
    var target: AXUIElement?
    var focused: AXUIElement?
    var field: AXUIElement?
    var folderPopup: AXUIElement?
    var cancel: AXUIElement?
    var downloads = false
    var invalidLocation = false
}

/// Implemented by the interactive CLI target only. Neither the MCP
/// executable nor a background download session supplies a keyboard.
package enum GuidedShortcut { case down, space, goToFolder }
package typealias PrepareShortcut = (GuidedShortcut) -> ((pid_t) -> Void)?

final class LineAccessibility {
    let client: AXClient
    var pid: pid_t { client.pid }
    var app: AXUIElement { client.app }

    let prepareShortcut: PrepareShortcut?

    init(prepareShortcut: PrepareShortcut? = nil) throws {
        self.prepareShortcut = prepareShortcut
        client = try AXClient()
    }

    static func isLine(_ pid: pid_t) -> Bool { LineClientIdentity.isLine(pid) }

    static func unavailableSurface(frontmost: Bool?) -> Surface? {
        guard let frontmost else { return .unknown }
        return frontmost ? nil : .background
    }

    func observe(inspecting: Bool, file: URL? = nil, stagingName: String? = nil,
                 panelPreflight: Bool = false, backgroundWindow: AXUIElement? = nil, cancelOnly: Bool = false) -> Observation {
        var result = Observation()
        let frontmost = AX.attribute(app, kAXFrontmostAttribute) as? Bool
        result.report.frontmost = frontmost == true
        if backgroundWindow == nil, !inspecting, !panelPreflight, let unavailable = Self.unavailableSurface(frontmost: frontmost) {
            result.view = unavailable
            result.report.surface = unavailable == .background ? "background" : "unavailable"
            return result
        }
        var active = backgroundWindow ?? AX.element(app, kAXFocusedWindowAttribute)
        result.report.hasFocusedWindow = active != nil
        if inspecting {
            result.report.hidden = AX.attribute(app, kAXHiddenAttribute) as? Bool
            result.report.canHide = AX.writable(app, kAXHiddenAttribute)
            result.report.activationMonitor = (try? ActivationMonitor(client)) != nil
        }
        // Some builds expose a separate menu only in AXWindows. This
        // fallback is read-only. Actions always require a focused window.
        if inspecting, let windows = AX.attribute(app, kAXWindowsAttribute) as? [AXUIElement] {
            let popups = windows.filter(ChatControls.live.isMenu)
            if popups.count == 1, let popup = popups.first, !AX.same(active, popup) {
                active = popup
                result.report.usedWindowList = true
            } else if active == nil {
                active = AX.element(app, kAXMainWindowAttribute) ?? windows.first
                result.report.usedWindowList = active != nil
            }
        }
        guard let window = active else { return result }
        result.window = window
        if inspecting { inspectWindowStructure(window, report: &result.report) }
        let role = AX.role(window)
        let children = AX.children(window)
        if ChatControls.live.isMenu(window) {
            let entries = children.filter { [kAXButtonRole, kAXMenuItemRole].contains(AX.role($0)) }
            guard !entries.isEmpty, entries.count <= 48 else { return result }
            let focused = AX.element(app, kAXFocusedUIElementAttribute)
            let matches = entries.indices.filter { AX.same(focused, entries[$0]) }
            let index = matches.count == 1 ? matches.first : nil
            result.focused = index.map { entries[$0] }
            result.report.surface = "menu"
            result.report.controls = entries.count
            result.report.focusedInMenu = index != nil
            var items: [MenuItem] = []
            for e in entries {
                if AX.flag(e, kAXSelectedAttribute) { result.report.selectedInMenu = true }
                let enabled = AX.flag(e, kAXEnabledAttribute)
                guard Self.isSaveTitle(AX.string(e, kAXTitleAttribute)) else {
                    items.append(MenuItem(enabled: enabled))
                    continue
                }
                let actions = AX.actions(e)
                result.report.targets += 1
                result.target = e
                result.report.enabled = enabled
                result.report.recordActions(actions)
                result.report.targetFocused = AX.same(e, result.focused)
                result.report.focusable = AX.writable(e, kAXFocusedAttribute)
                let action: Command? = result.report.press ? .press :
                    (result.report.pick ? .pick : (result.report.confirm ? .confirm : nil))
                items.append(MenuItem(isSave: true, enabled: enabled, action: action,
                                      focusable: result.report.focusable))
            }
            result.view = .menu(Menu(items: items, focused: index))
            return result
        }
        let sheets = children.filter { AX.role($0) == kAXSheetRole }
        let dialog = [kAXDialogSubrole, kAXSystemDialogSubrole].contains(AX.string(window, kAXSubroleAttribute))
        if !sheets.isEmpty || role == kAXSheetRole || dialog {
            result.report.surface = "dialog"
            guard sheets.count <= 1 else { return result }
            return observeSheet(sheets.first ?? window, file: file, result: result,
                                inspecting: inspecting, stagingName: stagingName, background: backgroundWindow != nil, cancelOnly: cancelOnly)
        }
        guard role == kAXWindowRole else { return result }
        result.report.surface = "window"
        if inspecting {
            result.report.chatPane = ChatControls.live.chatList(in: children) != nil
            result.report.sidebar = ChatControls.live.sidebar(in: window).map(SidebarCapabilities.init)
            result.report.canMinimize = AX.writable(window, kAXMinimizedAttribute)
        }
        // Never descend into a conversation, message list or edit control.
        if let e = ChatControls.live.opener(in: children), AX.flag(e, kAXEnabledAttribute),
           AX.actions(e).contains(kAXPressAction) {
            result.target = e
            result.report.canOpenMenu = true
        }
        result.view = .window(canOpen: result.report.canOpenMenu)
        return result
    }

    private func inspectWindowStructure(_ window: AXUIElement, report: inout Inspection) {
        let roles: Set<String> = ["AXWindow", "AXSheet", "AXGroup", "AXSplitGroup", "AXScrollArea",
                                  "AXTextField", "AXComboBox", "AXButton", "AXApplication", "AXTable",
                                  "AXList", "AXUnknown", "AXMenu", "AXMenuItem", "AXStaticText", "AXTextArea"]
        let subrole = AX.string(window, kAXSubroleAttribute)
        report.focusedModal = AX.flag(window, kAXModalAttribute)
        report.focusedGroup = ["AXDialog", "AXSystemDialog", "AXStandardWindow", "AXFloatingWindow",
                               "AXSystemFloatingWindow", "AXUnknown"].contains(subrole) ? subrole : "other"
        let windows = AX.attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let others = windows.filter { !AX.same($0, window) }
        report.sheetsInOtherWindows = others.filter {
            AX.role($0) == kAXSheetRole || AX.children($0).contains { AX.role($0) == kAXSheetRole }
        }.count
        guard var node = AX.element(app, kAXFocusedUIElementAttribute) else { return }
        var chain: [String] = []
        var hints: [String] = []
        for _ in 0..<12 {
            let role = AX.role(node)
            chain.append(roles.contains(role) ? role : "other")
            if role == kAXTextFieldRole || role == kAXComboBoxRole {
                hints += [AX.string(node, kAXIdentifierAttribute), AX.string(node, kAXPlaceholderValueAttribute)]
            }
            if role == kAXApplicationRole { break }
            guard let parent = AX.element(node, kAXParentAttribute) else { break }
            node = parent
        }
        report.focusedRoles = chain
        report.promptIdentified = FolderPrompt(attached: true, owned: true, focused: true, unique: true,
                                               editable: true, labels: hints).allowed
    }

    static func commandMenu(_ title: String) -> Bool {
        ["LINE", "檢視", "顯示方式", "顯示", "動作", "表示", "View", "Actions",
         "檔案", "編輯", "工具", "聊天", "聊天室", "對話", "訊息",
         "File", "Edit", "Tools", "Chat", "Chats", "Message", "トーク", "ファイル", "編集"].contains(title)
    }

    /// Only the immediate, standard command menus. Do not expand menus,
    /// examine recent items, list windows or return any labels or keys.
    func inspectMenuBar() -> MenuBarInspection {
        var info = MenuBarInspection()
        guard let bar = AX.element(app, kAXMenuBarAttribute) else { return info }
        info.available = true
        let items = AX.children(bar)
        info.entries = items.count
        for entry in items where AX.role(entry) == kAXMenuBarItemRole {
            guard Self.commandMenu(AX.string(entry, kAXTitleAttribute)) else { continue }
            info.sections += 1
            for menu in AX.children(entry) where AX.role(menu) == kAXMenuRole {
                for option in AX.children(menu) where AX.role(option) == kAXMenuItemRole {
                    info.commands += 1
                    guard Self.isSaveTitle(AX.string(option, kAXTitleAttribute)) else { continue }
                    info.saveTargets += 1
                    info.savePressable = AX.flag(option, kAXEnabledAttribute) && AX.actions(option).contains(kAXPressAction)
                    info.saveShortcut = !AX.string(option, kAXMenuItemCmdCharAttribute).isEmpty
                }
            }
        }
        return info
    }

    static func isSaveTitle(_ title: String) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["儲存聊天", "儲存聊天記錄", "儲存聊天紀錄", "Save chat", "Save chat history", "トークを保存"]
            .contains { name == $0 || name == $0 + "…" || name == $0 + "..." }
    }
}
