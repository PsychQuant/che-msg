import AppKit
import ApplicationServices
import Foundation
import LineLocalReader
import LineChatKit

enum PanelBinding {
    static func useDirectControls(hidden: Bool, treeEmpty: Bool, originalSheet: Bool,
                                  fieldsVerified: Bool, panelClosing: Bool) -> Bool {
        hidden && treeEmpty && originalSheet && fieldsVerified && !panelClosing
    }

    static func valid(listStillAvailable: Bool, hidden: Bool, originalPanel: Bool, sameControls: Bool) -> Bool {
        (listStillAvailable || hidden) && originalPanel && sameControls
    }
}

/// A single transaction. This instance and its AX observer stay on the
/// calling thread from initial validation through the final event drain.
final class AXDownloadSession: DownloadSession {
    private let ui: LineAccessibility
    private let monitor: ActivationMonitor
    private let file: CaptureFile
    private let chatTitle: String?
    private var main: AXUIElement?
    private var chat: AXUIElement?
    private var panel: AXUIElement?
    private var previous: Observation?
    private var originalSheet: Observation?
    private var verifiedPopup: AXUIElement?
    private var inspectedLocation = false
    private var closeRequested = false
    private var cancelOnly = false
    private var shielding = false
    private var hiddenByUs = false
    private(set) var panelReport: Inspection?
    private(set) var actions = [String]()

    init(chatTitle: String? = nil) throws {
        if let chatTitle, !ChatWindow.validTitle(chatTitle) { throw ReadFailure("invalid_arguments") }
        self.chatTitle = chatTitle
        let client = try LineAccessibility()
        let observer = try ActivationMonitor(client.client)
        try observer.check()
        guard AX.attribute(client.app, kAXHiddenAttribute) as? Bool != nil,
              AX.writable(client.app, kAXHiddenAttribute)
        else { throw ReadFailure("background_protection_unavailable") }
        self.ui = client
        self.monitor = observer
        self.file = try CaptureFile()
    }

    func run(testPanel: Bool, checkName: Bool = false) throws -> DownloadReceipt {
        try file.exclusively { try DownloadFlow.run(self, testPanel: testPanel, checkName: checkName) }
    }

    /// A diagnostic recovery can only cancel an existing, verified LINE
    /// save panel. It never enters the download or name-writing states.
    func cancelCurrentPanel() throws -> DownloadReceipt {
        try file.exclusively {
            cancelOnly = true
            guard case .sheet = try observe(), panelReport?.lineFilename == true || panelReport?.generatedFilename == true else {
                throw ReadFailure("unexpected_panel")
            }
            let result = Result {
                _ = try observe()
                try protect()
                try perform(.cancel)
                wait(0.6)
                try check()
            }
            let restoration = Result { try restore() }
            try result.get()
            try restoration.get()
            wait(0.55)
            try check()
            guard case .window = try observe() else { throw ReadFailure("cancel_unconfirmed") }
            return DownloadReceipt(status: "panel_cancelled")
        }
    }

    private var hidden: Bool? { AX.attribute(ui.app, kAXHiddenAttribute) as? Bool }

    func wait(_ seconds: TimeInterval) { monitor.wait(seconds) }

    func check() throws {
        try monitor.check()
        if shielding && hidden != true { throw ReadFailure("background_protection_lost") }
    }

    func protect() throws {
        try monitor.check()
        guard panel != nil, let alreadyHidden = hidden else { throw ReadFailure("background_unconfirmed") }
        if !alreadyHidden {
            let code = AXUIElementSetAttributeValue(ui.app, kAXHiddenAttribute as CFString, kCFBooleanTrue)
            hiddenByUs = code == .success
            guard hiddenByUs else { throw ReadFailure("background_protection_unavailable") }
            actions.append("hide")
            wait(0.35)
        }
        guard hidden == true else { throw ReadFailure("background_protection_unavailable") }
        shielding = true
        try check()
    }

    func restore() throws {
        shielding = false
        guard hiddenByUs else { return }
        hiddenByUs = false
        try monitor.check()
        guard let stillHidden = hidden else { throw ReadFailure("visibility_unconfirmed") }
        guard stillHidden else { return }
        // Unhide is a separate operation from activating an application.
        guard let running = NSRunningApplication(processIdentifier: ui.pid),
              running.bundleIdentifier == "jp.naver.line.mac" else {
            actions.append("unrecognizedHost")
            throw ReadFailure("visibility_unconfirmed")
        }
        _ = running.unhide()
        let deadline = ContinuousClock.now + .seconds(2)
        repeat {
            wait(0.1)
            try monitor.check()
            if hidden == false { actions.append("visible"); return }
        } while ContinuousClock.now < deadline
        throw ReadFailure("visibility_unconfirmed")
    }

    /// LINE removes its chat pane from the visible tree when hidden. Only
    /// re-read the pinned sheet, never choose another panel by its labels.
    private func pinnedSheet(_ original: Observation, _ sheet: AXUIElement) throws -> Observation {
        guard hidden == true else { throw ReadFailure("background_protection_lost") }
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(sheet, kAXRoleAttribute as CFString, &value)
        if closeRequested && status == .invalidUIElement {
            var closed = Observation()
            closed.view = .window(canOpen: false)
            return closed
        }
        guard status == .success, ui.belongsToLine(sheet),
              [kAXSheetRole, kAXWindowRole].contains(value as? String ?? "")
        else { throw ReadFailure("panel_unconfirmed") }
        var current = ui.observeSheet(sheet, file: file.file, result: Observation(),
                                      inspecting: false, stagingName: nil, background: true, cancelOnly: cancelOnly)
        if current.view == .unknown, let button = original.target, let field = original.field,
           let cancel = original.cancel {
            let controls = [button, field, cancel] + [original.folderPopup].compactMap { $0 }
            let attached = controls.allSatisfy { ui.belongsToLine($0) && !AX.role($0).isEmpty }
            if PanelBinding.useDirectControls(hidden: hidden == true,
                                              treeEmpty: current.report.panelButtons == 0 &&
                                                  current.report.cancelButtons == 0 && current.report.fileFields == 0,
                                              originalSheet: AX.same(sheet, original.window),
                                              fieldsVerified: attached, panelClosing: closeRequested) {
                // AppKit can remove descendants from AXChildren while keeping
                // the original handles alive. Re-validate their current roles,
                // button titles, enabled state, filename ID and folder evidence.
                current = ui.observeSheet(sheet, file: file.file, result: Observation(),
                                          inspecting: false, stagingName: nil, background: true,
                                          pinnedControls: controls, cancelOnly: cancelOnly)
            } else if !attached {
                actions.append("controlsUnavailable")
            }
        }
        applyLocationProof(&current)
        panelReport = current.report
        if current.view == .conflict { return current }
        let sameControls = AX.same(original.target, current.target) && AX.same(original.field, current.field)
            && AX.same(original.cancel, current.cancel)
        guard PanelBinding.valid(listStillAvailable: false, hidden: hidden == true,
                                 originalPanel: AX.same(original.window, current.window),
                                 sameControls: sameControls) else { throw ReadFailure("panel_changed") }
        return current
    }

    /// AXFocusedWindow alone can still refer to the main window in a
    /// background app. Select a unique transient surface across AXWindows.
    private func resolve() throws -> Observation {
        if shielding, let originalSheet, let panel { return try pinnedSheet(originalSheet, panel) }
        guard let windows = AX.attribute(ui.app, kAXWindowsAttribute) as? [AXUIElement],
              !windows.isEmpty, windows.count <= 12 else { throw ReadFailure("window_unconfirmed") }
        var candidates = [(AXUIElement, AXUIElement)]()
        var dialogs = [AXUIElement]()
        var sheetOwners = [AXUIElement]()
        func include(_ node: AXUIElement) {
            if !dialogs.contains(where: { AX.same($0, node) }) { dialogs.append(node) }
        }
        for window in windows {
            guard ui.belongsToLine(window) else { throw ReadFailure("window_unconfirmed") }
            let role = AX.role(window)
            let subrole = AX.string(window, kAXSubroleAttribute)
            if [kAXMenuRole, kAXUnknownRole, kAXSheetRole].contains(role) ||
                [kAXDialogSubrole, kAXSystemDialogSubrole].contains(subrole) {
                include(window)
                continue
            }
            guard role == kAXWindowRole else { throw ReadFailure("window_unconfirmed") }
            let children = AX.children(window)
            let sheets = children.filter { AX.role($0) == kAXSheetRole }
            if let list = ChatControls.live.chatList(in: children) {
                candidates.append((window, list))
                if !sheets.isEmpty { sheetOwners.append(window) }
                sheets.forEach(include)
            } else if !sheets.isEmpty || AX.flag(window, kAXModalAttribute) {
                throw ReadFailure("unexpected_panel")
            }
        }
        let (root, list) = try ChatWindow.select(candidates, title: chatTitle) { ChatWindow.header(of: $0.0) }
        guard ui.belongsToLine(list), !AX.flag(root, kAXMinimizedAttribute),
              sheetOwners.allSatisfy({ AX.same($0, root) }) else { throw ReadFailure("chat_unconfirmed") }
        if let main {
            guard AX.same(main, root), AX.same(chat, list) else { throw ReadFailure("view_changed") }
        } else {
            main = root
            chat = list
        }
        guard dialogs.count <= 1 else { throw ReadFailure("unexpected_panel") }
        var view = ui.observe(inspecting: false, file: file.file, backgroundWindow: dialogs.first ?? root, cancelOnly: cancelOnly)
        if case .sheet = view.view {
            if candidates.count > 1 && sheetOwners.isEmpty {
                guard let owner = view.window.flatMap({ AX.element($0, kAXParentAttribute) }), AX.same(owner, root)
                else { throw ReadFailure("unexpected_panel") }
            }
            guard let current = view.window, panel == nil || AX.same(panel, current)
            else { throw ReadFailure("view_changed") }
            applyLocationProof(&view)
            if originalSheet == nil { originalSheet = view }
            panel = current
        }
        if view.report.surface == "dialog" || view.report.surface == "save_panel" || view.view == .conflict {
            panelReport = view.report
        }
        return view
    }

    /// With a compact save panel the popup can be the only source of
    /// directory evidence. Inspect its current breadcrumb only, never the
    /// file browser or recent locations, and never select another folder.
    private func proveDownloads(_ sheet: Observation) throws {
        guard !inspectedLocation, !shielding, !sheet.invalidLocation,
              sheet.report.panelLocations == 0, sheet.report.downloadsLabel == true,
              let popup = sheet.folderPopup, ui.belongsToLine(popup),
              AX.actions(popup).contains(kAXShowMenuAction),
              FileManager.default.homeDirectoryForCurrentUser.deletingLastPathComponent().path == "/Users"
        else { return }
        inspectedLocation = true
        // The AX sheet appears during the panel's opening animation.
        // Re-resolve its original controls after AppKit attaches them.
        wait(0.85)
        try check()
        let ready = try resolve()
        guard AX.same(sheet.window, ready.window), AX.same(sheet.field, ready.field),
              AX.same(sheet.target, ready.target), AX.same(popup, ready.folderPopup),
              ready.report.downloadsLabel == true, !ready.invalidLocation,
              AX.flag(popup, kAXEnabledAttribute) else { return }
        try check()
        let opened = AXUIElementPerformAction(popup, kAXShowMenuAction as CFString)
        guard opened == .success || opened == .cannotComplete else { return }
        actions.append("showLocation")
        let openedMenu = try PanelLocation.loadedMenu(wait: {
            wait(0.1)
            try check()
        }, read: { AX.children(popup).filter { AX.role($0) == kAXMenuRole } })
        guard let menu = openedMenu, ui.belongsToLine(menu) else {
            actions.append("noLocationMenu")
            return
        }
        let entries = AX.children(menu)
        var names = [String]()
        for item in entries.prefix(3) {
            guard ui.belongsToLine(item), AX.role(item) == kAXMenuItemRole else { break }
            let label = AX.string(item, kAXTitleAttribute)
            if label.isEmpty || (names.isEmpty && !PanelLocation.downloadsLabel(label)) { break }
            names.append(label)
        }
        let matches = PanelLocation.checkedLocation(names: names,
            home: FileManager.default.homeDirectoryForCurrentUser.lastPathComponent)
        actions.append(matches ? "downloadsHierarchy" : "locationUnverified")
        try check()
        guard AX.actions(menu).contains(kAXCancelAction),
              AXUIElementPerformAction(menu, kAXCancelAction as CFString) == .success else {
            actions.append("locationDismissUnavailable")
            return
        }
        actions.append("dismissLocation")
        wait(0.15)
        try check()
        let retained = AX.children(popup).filter { AX.role($0) == kAXMenuRole }
        let same = AX.string(popup, kAXValueAttribute) == names.first
        let stillValid: Bool? = retained.isEmpty ? nil : retained.count == 1 && AX.same(menu, retained.first)
        if PanelLocation.verifiedAfterDismissal(matches: matches, sameSelection: same,
                                                retainedMenuMatches: stillValid) {
            verifiedPopup = popup
        }
    }

    private func applyLocationProof(_ view: inout Observation) {
        guard case .sheet(var state) = view.view, let verifiedPopup,
              AX.same(verifiedPopup, view.folderPopup), !view.invalidLocation,
              view.report.panelLocations == 0, view.report.downloadsLabel == true else { return }
        state.directoryVerified = true
        view.view = .sheet(state)
        view.downloads = true
        view.report.directoryVerified = true
        view.report.folderMenuPath = true
    }

    func observe() throws -> Surface {
        try check()
        var observation = try resolve()
        if case .sheet = observation.view, !inspectedLocation, !shielding, previous != nil {
            try proveDownloads(observation)
            if inspectedLocation { observation = try resolve() }
        }
        previous = observation
        return observation.view
    }

    func perform(_ action: DownloadAction) throws {
        guard !cancelOnly || action == .cancel else { throw ReadFailure("unexpected_panel") }
        guard let expected = previous else { throw ReadFailure("view_changed") }
        let now = try resolve()
        guard AX.same(now.window, expected.window), now.view == expected.view,
              now.downloads == expected.downloads else { throw ReadFailure("view_changed") }
        let target: AXUIElement
        switch action {
        case .openMenu:
            guard case .window(canOpen: true) = now.view, let button = now.target,
                  AX.same(button, expected.target) else { throw ReadFailure("chat_menu_unavailable") }
            target = button
        case .saveChat:
            guard case .menu = now.view, now.report.targets == 1, now.report.press,
                  let button = now.target, AX.same(button, expected.target),
                  LineAccessibility.isSaveTitle(AX.string(button, kAXTitleAttribute))
            else { throw ReadFailure("press_required") }
            target = button
        case .cancel:
            guard shielding, AX.same(panel, now.window), let cancel = now.cancel,
                  AX.same(cancel, expected.cancel) else { throw ReadFailure("cancel_unconfirmed") }
            target = cancel
        case .name, .save:
            guard (action == .name ? !shielding : shielding), AX.same(panel, now.window), case .sheet(let sheet) = now.view,
                  sheet.directoryVerified, let field = now.field, AX.same(field, expected.field),
                  let button = now.target, AX.same(button, expected.target),
                  (now.folderPopup == nil && expected.folderPopup == nil) || AX.same(now.folderPopup, expected.folderPopup)
            else { throw ReadFailure("destination_unconfirmed") }
            if action == .name, now.downloads { try file.useDownloads() }
            let directory = now.downloads ? CaptureFile.downloadsFolder : ExportReader.defaultFolder
            guard file.file.deletingLastPathComponent().path == directory.path else {
                throw ReadFailure("destination_unconfirmed")
            }
            try file.requireAbsent()
            if action == .name {
                guard !sheet.nameMatched, ui.belongsToLine(field), AX.writable(field, kAXValueAttribute) else {
                    throw ReadFailure("name_unconfirmed")
                }
                try check()
                guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString,
                                                   file.file.lastPathComponent as CFString) == .success
                else { throw ReadFailure("name_unconfirmed") }
                actions.append("name")
                return
            }
            guard sheet.nameMatched, sheet.canSave else { throw ReadFailure("destination_unconfirmed") }
            target = button
        }
        guard ui.belongsToLine(target), AX.flag(target, kAXEnabledAttribute),
              AX.actions(target).contains(kAXPressAction) else { throw ReadFailure("press_required") }
        try check()
        let result = AXUIElementPerformAction(target, kAXPressAction as CFString)
        if action == .save || action == .cancel { closeRequested = true }
        if action == .save && result == .cannotComplete { throw ReadFailure("save_unconfirmed") }
        guard result == .success else { throw ReadFailure("action_unconfirmed") }
        actions.append(String(describing: action))
    }

    func verify() throws -> DownloadReceipt? {
        guard let verified = try file.verify(minimumQuiet: .seconds(2)) else { return nil }
        return DownloadReceipt(status: "saved", messageCount: verified.messages, skippedCount: verified.skipped)
    }
}
