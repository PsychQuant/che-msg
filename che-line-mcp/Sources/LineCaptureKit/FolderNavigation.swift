import ApplicationServices
import Foundation
import LineLocalReader
import LineChatKit

struct FolderPrompt {
    let attached, owned, focused, unique, editable: Bool
    let labels: [String]
    var allowed: Bool {
        guard attached, owned, focused, unique, editable else { return false }
        let accepted: Set<String> = ["前往檔案夾", "前往資料夾", "前往此檔案夾", "前往下列檔案夾",
                                     "gotofolder", "gotothefolder", "nsnavgotofoldertextfield",
                                     "gotofoldertextfield", "nsnavgotofolderfield", "フォルダへ移動"]
        return labels.contains { text in
            let token = text.lowercased().filter { !$0.isWhitespace && !":：.…".contains($0) }
            return accepted.contains(token)
        }
    }
}

struct FolderStatus: Encodable {
    var attached = false
    var focusedField = false
    var matchedLabel = false
    var writableFields = 0
    var confirm = false
    var goButtons = 0
    var submitted = false
    // Each probe needs independent proof that its sheet belongs to the same save panel.
    mutating func beginScan() { self = Self() }
}

extension LineAccessibility {
    func belongsToLine(_ e: AXUIElement) -> Bool {
        var owner: pid_t = 0
        return AXUIElementGetPid(e, &owner) == .success && owner == pid
    }

    /// This shortcut can only open the native folder prompt. It is never
    /// used in a chat, a menu, a different panel or another application.
    func openFolderPrompt(_ previous: Observation, destination: CaptureFile) throws {
        let now = observe(inspecting: false, file: destination.file, stagingName: destination.stagingName)
        guard case .sheet = now.view, let field = now.field, AX.same(now.window, previous.window),
              AX.same(previous.field, field), AX.same(previous.target, now.target),
              now.report.panelOwnedByLine == true, now.report.folderPopups == 1,
              now.report.nameFieldFocused == true, destination.stagingName != nil,
              Self.isLine(pid), let send = prepareShortcut?(.goToFolder)
        else { throw ReadFailure("unexpected_panel") }
        try destination.requireAbsent()
        guard AX.same(AX.element(app, kAXFocusedUIElementAttribute), field),
              AX.flag(app, kAXFrontmostAttribute) else { throw ReadFailure("focus_changed") }
        send(pid)
    }

    /// Restrict inspection to a newly attached sheet. No file list, recent
    /// directories or arbitrary label values leave this function.
    func folderField(parent: AXUIElement, status: inout FolderStatus) -> (AXUIElement, AXUIElement?)? {
        status.beginScan()
        guard let focused = AX.element(app, kAXFocusedUIElementAttribute) else { return nil }
        var ancestor = focused
        var child: AXUIElement?
        for _ in 0..<12 {
            guard let next = AX.element(ancestor, kAXParentAttribute) else { break }
            if AX.same(next, parent) { status.attached = child != nil; break }
            if AX.role(next) == kAXSheetRole { child = next }
            ancestor = next
        }
        guard status.attached, let sheet = child, belongsToLine(sheet) else { return nil }
        var labels = [AX.string(sheet, kAXTitleAttribute), AX.string(sheet, kAXIdentifierAttribute)]
        var pending = [sheet], fields: [AXUIElement] = [], buttons: [AXUIElement] = []
        var remaining = 80
        while let current = pending.popLast() {
            for e in AX.children(current) {
                remaining -= 1
                guard remaining > 0 else { return nil }
                switch AX.role(e) {
                case kAXGroupRole, kAXSplitGroupRole: pending.append(e)
                case kAXTextFieldRole, kAXComboBoxRole:
                    if AX.writable(e, kAXValueAttribute) { fields.append(e) }
                case kAXStaticTextRole:
                    labels.append(AX.string(e, kAXValueAttribute))
                case kAXButtonRole:
                    if AX.panelButton(e, labels: ["Go", "前往", "移動"]) { buttons.append(e) }
                default: break
                }
            }
        }
        status.writableFields = fields.count
        status.goButtons = buttons.count
        guard let field = fields.first else { return nil }
        status.focusedField = AX.same(field, focused)
        status.confirm = AX.actions(field).contains(kAXConfirmAction)
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute, kAXPlaceholderValueAttribute] {
            labels.append(AX.string(field, key))
        }
        let check = FolderPrompt(attached: status.attached, owned: belongsToLine(field),
                                 focused: status.focusedField, unique: fields.count == 1, editable: true,
                                 labels: labels)
        status.matchedLabel = check.allowed
        guard check.allowed else { return nil }
        return (field, buttons.count == 1 ? buttons.first : nil)
    }

    func selectFolder(_ initial: Observation, destination: CaptureFile, status: inout FolderStatus) throws {
        guard let panel = initial.window else { throw ReadFailure("unexpected_panel") }
        try openFolderPrompt(initial, destination: destination)
        let deadline = ContinuousClock.now + .seconds(5)
        repeat {
            Thread.sleep(forTimeInterval: 0.25)
            guard let (field, button) = folderField(parent: panel, status: &status) else { continue }
            let path = destination.file.deletingLastPathComponent().path
            try destination.requireAbsent()
            guard Self.isLine(pid), AX.flag(app, kAXFrontmostAttribute),
                  AX.same(field, AX.element(app, kAXFocusedUIElementAttribute)),
                  AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, path as CFString) == .success
            else { throw ReadFailure("folder_entry_unconfirmed") }
            Thread.sleep(forTimeInterval: 0.4)
            guard let (again, selected) = folderField(parent: panel, status: &status), AX.same(again, field),
                  AX.string(field, kAXValueAttribute) == path, AX.flag(app, kAXFrontmostAttribute)
            else { throw ReadFailure("folder_entry_unconfirmed") }
            if let button, AX.same(selected, button), belongsToLine(button), AX.flag(button, kAXEnabledAttribute),
               AX.actions(button).contains(kAXPressAction) {
                status.submitted = AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
            } else if status.confirm {
                status.submitted = AXUIElementPerformAction(field, kAXConfirmAction as CFString) == .success
            }
            // No Return key, even if the panel does not advertise Go.
            let ready = ContinuousClock.now + .seconds(6)
            repeat {
                Thread.sleep(forTimeInterval: 0.3)
                let current = observe(inspecting: false, file: destination.file, stagingName: destination.stagingName)
                if AX.same(panel, current.window), current.report.directoryVerified,
                   AX.same(initial.field, current.field), AX.same(initial.target, current.target) { return }
            } while ContinuousClock.now < ready
            throw ReadFailure("folder_change_unconfirmed")
        } while ContinuousClock.now < deadline
        throw ReadFailure("folder_prompt_unconfirmed")
    }
}

struct ManualFolder {
    enum State { case waiting, ready, wrongPanel }
    let name: String

    init?(stagingName: String?) {
        guard let stagingName, CaptureFile.isStagingName(stagingName) else { return nil }
        name = stagingName
    }

    var hint: String { "~/Library/Application Support/che-line-mcp/exports/" + name }

    func check(displayed: String, frontmost: Bool, original: Bool) -> State {
        guard frontmost, displayed == name else { return .waiting }
        return original ? .ready : .wrongPanel
    }

    func showPrompt(guided: Bool) throws {
        // A fixed home-relative prefix and a fresh token only. No source name.
        let start = guided ? "先複製下方整行路徑。切回選好的 LINE 聊天室並展開「⋮」，等候儲存視窗出現。\n" : ""
        let instruction = "只在儲存視窗按 ⌘⇧G。看到「前往檔案夾」欄位才貼上路徑並確認。回到儲存視窗後請勿按鍵。\n"
        try FileHandle.standardError.write(contentsOf: Data((start + instruction + hint + "\n").utf8))
    }

    /// The user navigates the native file panel. No shortcut, mouse, input
    /// field write or activation until the original location control matches.
    func waitForSelection(in ui: LineAccessibility, original: Observation, destination: CaptureFile) throws {
        guard let popup = original.folderPopup, ui.belongsToLine(popup),
              let window = original.window, destination.stagingName == name else {
            throw ReadFailure("unexpected_panel")
        }
        try destination.requireAbsent()
        let deadline = ContinuousClock.now + .seconds(300)
        repeat {
            Thread.sleep(forTimeInterval: 0.35)
            guard AX.flag(ui.app, kAXFrontmostAttribute) else { continue }
            guard LineAccessibility.isLine(ui.pid), ui.belongsToLine(popup) else {
                throw ReadFailure("focus_changed")
            }
            let displayed = AX.string(popup, kAXValueAttribute)
            guard displayed == name else { continue }
            let current = ui.observe(inspecting: false, file: destination.file, stagingName: name)
            guard case let .sheet(sheet) = current.view else {
                if current.view == .conflict { throw ReadFailure("replacement_refused") }
                continue
            }
            let same = AX.same(window, current.window) && AX.same(popup, current.folderPopup)
                && AX.same(original.field, current.field) && AX.same(original.target, current.target)
            switch check(displayed: displayed, frontmost: current.report.frontmost, original: same) {
            case .ready:
                guard sheet.directoryVerified else { throw ReadFailure("destination_unconfirmed") }
                try destination.requireAbsent()
                return
            case .wrongPanel: throw ReadFailure("focus_changed")
            case .waiting: continue
            }
        } while ContinuousClock.now < deadline
        throw ReadFailure("folder_change_unconfirmed")
    }
}
