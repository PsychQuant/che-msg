import ApplicationServices
import Foundation
import LineLocalReader

struct Outline: Encodable {
    static let roles: Set<String> = [
        "AXWindow", "AXSheet", "AXSplitGroup", "AXScrollArea", "AXList", "AXTable", "AXOutline",
        "AXRow", "AXCell", "AXColumn", "AXGroup", "AXStaticText", "AXTextArea", "AXButton", "AXRadioButton",
        "AXTextField", "AXImage", "AXUnknown", "AXScrollBar", "AXCheckBox", "AXMenu", "AXSplitter",
        "AXToolbar", "AXPopUpButton", "AXLink", "AXLayoutArea", "AXListItem", "AXHeading"
    ]
    static let allowed: Set<String> = [
        "AXRows", "AXSelectedRows", "AXVisibleRows", "AXTitle", "AXValue", "AXDescription", "AXIdentifier",
        "AXVisibleChildren", "AXSelectedChildren", "AXHelp", "AXLabel", "AXRoleDescription", "AXSelected",
        "AXNumberOfCharacters", "AXVerticalScrollBar", "AXLinkedUIElements"
    ]
    let role: String
    let attributes: [String]
    let path: [Int]
    let count: Int

    init(_ role: String, names: [String], path: [Int] = [], count: Int = 0) {
        self.role = Self.roles.contains(role) ? role : "other"
        attributes = Self.allowed.intersection(names).sorted()
        self.path = path
        self.count = count
    }
}

enum ReadAX {
    typealias Element = AXUIElement

    static func read(_ e: Element, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func role(_ e: Element) -> String {
        read(e, kAXRoleAttribute) as? String ?? ""
    }

    static func names(_ e: Element) -> [String] {
        var list: CFArray?
        guard AXUIElementCopyAttributeNames(e, &list) == .success else { return [] }
        return list as? [String] ?? []
    }

    static func count(_ e: Element, _ key: String = kAXChildrenAttribute) -> Int {
        var n: CFIndex = 0
        guard AXUIElementGetAttributeValueCount(e, key as CFString, &n) == .success else { return 0 }
        return n
    }

    static func children(_ e: Element, _ key: String = kAXChildrenAttribute, start: Int = 0,
                         count: Int) -> [Element] {
        guard count > 0, count <= 512, start >= 0 else { return [] }
        var list: CFArray?
        guard AXUIElementCopyAttributeValues(e, key as CFString, start, count, &list) == .success else { return [] }
        return list as? [Element] ?? []
    }
}

struct RowDiagnostics: Encodable {
    var roleCounts: [String: Int] = [:]
    var checked = 0
    var readable = 0
    mutating func countRole(_ role: String, error: AXError) {
        let category: String
        switch error {
        case .success: category = Outline.roles.contains(role) ? role : "other"
        case .invalidUIElement: category = "invalid_element"
        case .cannotComplete: category = "unavailable"
        case .attributeUnsupported: category = "unsupported"
        case .noValue: category = "missing"
        default: category = "error"
        }
        roleCounts[category, default: 0] += 1
    }

    private mutating func role(_ e: AXUIElement) -> String {
        var value: CFTypeRef?
        let code = AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &value)
        let name = value as? String ?? ""
        countRole(name, error: code)
        return code == .success ? name : ""
    }

    private mutating func inspect(_ e: AXUIElement) {
        checked += 1
        let kind = role(e)
        if kind == kAXRowRole {
            guard ReadAX.count(e) == 1, let cell = ReadAX.children(e, count: 1).first else { return }
            if MessagePane.acceptsLeaf(role: role(cell), childCount: ReadAX.count(cell)) { readable += 1 }
        } else if MessagePane.acceptsLeaf(role: kind, childCount: ReadAX.count(e)) {
            readable += 1
        }
    }

    static func measure(_ list: AXUIElement) -> [String: Self] {
        var result: [String: Self] = [:]
        for (label, key) in [("children", kAXChildrenAttribute), ("rows", kAXRowsAttribute),
                             ("visible_rows", kAXVisibleRowsAttribute), ("visible_children", kAXVisibleChildrenAttribute)] {
            let count = ReadAX.count(list, key)
            guard count > 0, count <= 256 else { continue }
            var summary = Self()
            for item in ReadAX.children(list, key, count: count) { summary.inspect(item) }
            result[label] = summary
        }
        var parameters: CFArray?
        if AXUIElementCopyParameterizedAttributeNames(list, &parameters) == .success,
           (parameters as? [String])?.contains(kAXCellForColumnAndRowParameterizedAttribute) == true {
            var summary = Self()
            for index in 0..<min(ReadAX.count(list, kAXRowsAttribute), 256) {
                var value: CFTypeRef?
                let status = AXUIElementCopyParameterizedAttributeValue(list,
                    kAXCellForColumnAndRowParameterizedAttribute as CFString, [0, index] as CFArray, &value)
                if status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
                    summary.inspect(value as! AXUIElement)
                }
            }
            result["indexed_cells"] = summary
        }
        return result
    }
}

struct Inspection: Encodable {
    let status = "inspected"
    let frontmostBefore: Bool?
    let frontmostAfter: Bool?
    let windows: Int
    let truncated: Bool
    let nodes: [Outline]
    var rowAccess: [String: RowDiagnostics]?
}

final class PassiveLINE {
    let pid: pid_t
    let app: AXUIElement
    let identity = PaneIdentity()

    init() throws {
        guard LinePermission.granted else { throw ReadFailure("accessibility_required") }
        pid = try LineClientIdentity.runningPID()
        app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
    }

    var frontmost: Bool? { ReadAX.read(app, kAXFrontmostAttribute) as? Bool }
    var windows: [AXUIElement] { ReadAX.read(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] }

    static func sampleIndices(role: String, count: Int, detail: Bool) -> [Int] {
        guard count > 0 else { return [] }
        if detail && role == kAXListRole && count <= 96 { return Array(0..<count) }
        return Set([0, count - 1]).sorted()
    }

    /// Never ask for AXValue, AXTitle, AXDescription or other content.
    /// The default pass samples the boundaries, and an explicit structural
    /// diagnostic can examine the middle rows of a bounded list as well.
    func inspect(detail: Bool = false) -> Inspection {
        let before = frontmost, roots = windows
        var result: [Outline] = []
        var lists: [[Int]: AXUIElement] = [:]
        var truncated = false
        func walk(_ e: AXUIElement, _ path: [Int]) {
            guard result.count < 384, path.count <= 12 else { truncated = true; return }
            let role = ReadAX.role(e), count = ReadAX.count(e)
            if detail, role == kAXListRole { lists[path] = e }
            result.append(Outline(role, names: ReadAX.names(e), path: path, count: count))
            guard count > 0, !["AXTextField", "AXTextArea", "AXSecureTextField", "AXMenu", "AXSheet"].contains(role)
            else { return }
            if ["AXList", "AXTable", "AXOutline"].contains(role) || count > 96 {
                let indices = Self.sampleIndices(role: role, count: count, detail: detail)
                for i in indices {
                    if let child = ReadAX.children(e, start: i, count: 1).first { walk(child, path + [i]) }
                }
                if count > indices.count { truncated = true }
            } else {
                for (i, child) in ReadAX.children(e, count: count).enumerated() {
                    walk(child, path + [i])
                }
            }
        }
        for (i, w) in roots.prefix(3).enumerated() { walk(w, [i]) }
        let access = (try? MessagePane.locate(result)).flatMap { lists[$0] }.map(RowDiagnostics.measure)
        return Inspection(frontmostBefore: before, frontmostAfter: frontmost,
                          windows: roots.count, truncated: truncated, nodes: result, rowAccess: access)
    }
}
