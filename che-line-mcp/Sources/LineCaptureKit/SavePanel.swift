import ApplicationServices
import Foundation
import LineLocalReader
import LineChatKit

struct PanelLocation {
    var paths = Set<String>()
    var invalidLocation = false
    mutating func add(_ value: Any?) {
        let url = (value as? URL) ?? (value as? String).flatMap {
            $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : URL(string: $0)
        }
        guard let url else { return }
        guard url.isFileURL, (url.host ?? "").isEmpty, url.path.hasPrefix("/") else {
            if url.scheme != nil { invalidLocation = true }
            return
        }
        paths.insert(url.path)
    }
    static func downloadsLabel(_ label: String) -> Bool { ["下載項目", "Downloads"].contains(label) }

    static func loadedMenu<Node>(wait: () throws -> Void,
                                 read: () -> [Node]) throws -> Node? {
        for _ in 0..<20 {
            try wait()
            let matches = read()
            if !matches.isEmpty { return matches.count == 1 ? matches.first : nil }
        }
        return nil
    }

    static func verifiedAfterDismissal(matches: Bool, sameSelection: Bool, retainedMenuMatches: Bool?) -> Bool {
        matches && sameSelection && retainedMenuMatches != false
    }

    static func checkedLocation(names: [String], home: String) -> Bool {
        names.count == 3 && !home.isEmpty && downloadsLabel(names[0]) && names[1] == home &&
            ["使用者", "Users"].contains(names[2])
    }

    func confirmsDownloads(_ folder: URL, displayed: String?) -> Bool {
        guard !invalidLocation, paths == [folder.path] else { return false }
        return displayed.map(Self.downloadsLabel) ?? true
    }
    func confirms(_ directory: URL, stagingName: String? = nil, displayed: String? = nil) -> Bool {
        if !paths.isEmpty { return paths == [directory.path] }
        // A generic folder name alone never grants permission. A fresh
        // UUID directory is pinned and rechecked by CaptureFile at save.
        guard let stagingName, CaptureFile.isStagingName(stagingName) else { return false }
        return directory.lastPathComponent == stagingName && displayed == stagingName
    }
}

extension LineAccessibility {
    /// Traverse panel layout groups only. Never visit the file browser or
    /// read a field in a normal chat window.
    func observeSheet(_ panel: AXUIElement, file: URL?, result initial: Observation,
                      inspecting: Bool, stagingName: String?, background: Bool = false,
                      pinnedControls: [AXUIElement]? = nil, cancelOnly: Bool = false) -> Observation {
        var result = initial
        result.window = panel
        var nodes = pinnedControls ?? []
        var pending = pinnedControls == nil ? [(panel, 0)] : []
        var nested: [AXUIElement] = []
        while let (parent, depth) = pending.popLast() {
            guard depth < 9, nodes.count < 180 else { return result }
            for e in AX.children(parent) {
                let role = AX.role(e)
                if role == kAXSheetRole { nested.append(e); continue }
                if [kAXGroupRole, kAXSplitGroupRole].contains(role) {
                    pending.append((e, depth + 1))
                } else { nodes.append(e) }
            }
        }
        let save = nodes.filter { AX.panelButton($0, labels: ["儲存", "存檔", "Save", "保存"]) }
        let cancel = nodes.filter { AX.panelButton($0, labels: ["取消", "Cancel", "キャンセル"]) }
        let replace = nodes.filter { AX.panelButton($0, labels: ["取代", "替換", "覆蓋", "覆寫", "Replace"]) }
        if !nested.isEmpty || !replace.isEmpty {
            result.view = .conflict
            result.report.surface = "conflict"
            if background, nested.count == 1, let alert = nested.first, belongsToLine(alert) {
                let children = AX.children(alert)
                let buttons = children + children.filter { AX.role($0) == kAXGroupRole }.flatMap(AX.children)
                let abort = buttons.filter { AX.panelButton($0, labels: ["取消", "Cancel", "キャンセル"]) }
                let overwrite = buttons.filter { AX.panelButton($0, labels: ["取代", "替換", "覆蓋", "覆寫", "Replace"]) }
                if abort.count == 1 && overwrite.count == 1 { result.cancel = abort.first }
            } else if nested.isEmpty && replace.count == 1 && cancel.count == 1 {
                result.cancel = cancel.first
            }
            return result
        }
        let names = nodes.filter { e in
            guard AX.role(e) == kAXTextFieldRole, AX.writable(e, kAXValueAttribute) else { return false }
            let id = AX.string(e, kAXIdentifierAttribute)
            return ["saveAsNameTextField", "NSSavePanelFileNameTextField", "NSNavSaveAsTextField"].contains(id)
        }
        result.report.panelButtons = save.count
        result.report.cancelButtons = cancel.count
        result.report.fileFields = names.count
        result.report.writableFields = nodes.filter {
            AX.role($0) == kAXTextFieldRole && AX.writable($0, kAXValueAttribute)
        }.count
        guard save.count == 1, cancel.count == 1, names.count == 1,
              let button = save.first, let field = names.first,
              AX.actions(button).contains(kAXPressAction) else { return result }
        let popups = nodes.filter { AX.role($0) == kAXPopUpButtonRole }
        let paths = nodes.filter { AX.role($0) == "AXPathControl" }
        result.report.folderPopups = popups.count
        result.report.pathControls = paths.count
        result.report.panelOwnedByLine = [button, field, panel, cancel[0]].allSatisfy { e in
            var owner: pid_t = 0
            return AXUIElementGetPid(e, &owner) == .success && owner == pid
        }
        var locations = PanelLocation()
        let targetFolder = file?.deletingLastPathComponent() ?? ExportReader.defaultFolder
        result.report.nameFieldFocused = AX.same(AX.element(app, kAXFocusedUIElementAttribute), field)
        var displayed: String?
        if popups.count == 1, let location = popups.first {
            let menus = AX.children(location).filter { AX.role($0) == kAXMenuRole }
            result.report.folderMenuItems = menus.flatMap(AX.children).count
            let label = AX.string(location, kAXValueAttribute)
            result.folderPopup = location
            displayed = label
            result.report.downloadsLabel = PanelLocation.downloadsLabel(label)
            let identifier = AX.string(location, kAXIdentifierAttribute)
            result.report.nativeFolderControl = identifier.hasPrefix("NSNav") || identifier.hasPrefix("com.apple.")
            result.report.folderPress = AX.actions(location).contains(kAXPressAction)
            result.report.folderShowMenu = AX.actions(location).contains(kAXShowMenuAction)
            for key in [kAXTitleAttribute, kAXHelpAttribute, kAXDescriptionAttribute] {
                let hint = AX.string(location, key)
                if hint.hasPrefix("/") || hint.hasPrefix("file:") { locations.add(hint) }
            }
            result.report.folderHasPath = !locations.paths.isEmpty
            result.report.folderValuePresent = !label.isEmpty
            result.report.folderValueMatches = label == targetFolder.lastPathComponent
        }
        for e in [panel] + popups + paths {
            for key in [kAXDocumentAttribute, kAXURLAttribute, "AXPath", "AXFilename"] {
                locations.add(AX.attribute(e, key))
            }
        }
        result.report.panelLocations = locations.paths.count
        result.invalidLocation = locations.invalidLocation
        result.downloads = background && locations.confirmsDownloads(CaptureFile.downloadsFolder, displayed: displayed)
        let verified = background ? (result.downloads || (!locations.invalidLocation &&
            locations.confirms(ExportReader.defaultFolder))) :
            locations.confirms(targetFolder, stagingName: stagingName, displayed: displayed)
        result.report.directoryVerified = verified
        if inspecting {
            if result.report.panelOwnedByLine == true {
                let text = AX.string(field, kAXValueAttribute)
                result.report.lineFilename = text.hasPrefix("[LINE]") && !text.contains("/")
                result.report.generatedFilename = text.hasSuffix(".txt") && UUID(uuidString: String(text.dropLast(4))) != nil
                result.report.generatedStem = UUID(uuidString: text) != nil
                result.report.doubleExtension = text.hasSuffix(".txt.txt") && UUID(uuidString: String(text.dropLast(8))) != nil
                result.report.filenameBlank = text.isEmpty
            }
            result.report.surface = "save_controls"
            return result
        }
        guard result.report.panelOwnedByLine == true else { return result }
        let name = AX.string(field, kAXValueAttribute)
        let matched = name == file?.lastPathComponent
        result.report.lineFilename = name.hasPrefix("[LINE]") && !name.contains("/")
        result.report.generatedFilename = name.hasSuffix(".txt") &&
            CaptureFile.isStagingName("LINE-" + String(name.dropLast(4)))
        guard matched || result.report.lineFilename == true ||
                (cancelOnly && result.report.generatedFilename == true) else { return result }
        result.cancel = cancel.first
        result.view = .sheet(Sheet(directoryVerified: verified, nameMatched: matched,
                                   canSave: AX.flag(button, kAXEnabledAttribute)))
        result.report.surface = "save_panel"
        result.field = field
        result.target = button
        return result
    }
}
