import ApplicationServices
import Darwin
import Foundation
import LineLocalReader

package final class AXClient {
    package let pid: pid_t
    package let app: AXUIElement

    package init() throws {
        guard LinePermission.granted else { throw ReadFailure("accessibility_required") }
        let value = try LineClientIdentity.runningPID()
        pid = value
        app = AXUIElementCreateApplication(value)
        AXUIElementSetMessagingTimeout(app, 0.5)
    }

    package func belongsToLine(_ node: AXUIElement) -> Bool {
        var owner: pid_t = 0
        return AXUIElementGetPid(node, &owner) == .success && owner == pid
    }
}

package enum AX {
    package typealias Element = AXUIElement

    package static func attribute(_ e: Element, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, key as CFString, &result) == .success else { return nil }
        return result
    }
    package static func string(_ e: Element, _ key: String) -> String {
        (attribute(e, key) as? String) ?? ""
    }
    package static func flag(_ e: Element, _ key: String) -> Bool {
        attribute(e, key) as? Bool == true
    }
    package static func element(_ e: Element, _ key: String) -> Element? {
        guard let value = attribute(e, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! Element)
    }
    package static func children(_ e: Element) -> [Element] {
        var count: CFIndex = 0
        if AXUIElementGetAttributeValueCount(e, kAXChildrenAttribute as CFString, &count) != .success {
            guard let items = attribute(e, kAXChildrenAttribute) as? [Element], items.count <= 128 else { return [] }
            return items
        }
        guard count > 0, count <= 128 else { return [] }
        var result: CFArray?
        guard AXUIElementCopyAttributeValues(e, kAXChildrenAttribute as CFString, 0, count, &result) == .success,
              let items = result as? [Element], items.count == count else { return [] }
        return items
    }
    /// All rows of the chat list, which can be far longer than `children` allows.
    static func listRows(_ list: Element) -> [Element]? {
        let key = kAXChildrenAttribute as CFString
        var count: CFIndex = 0
        var result: CFArray?
        guard AXUIElementGetAttributeValueCount(list, key, &count) == .success, (1...2048).contains(count),
              AXUIElementCopyAttributeValues(list, key, 0, count, &result) == .success,
              let rows = result as? [Element], rows.count == count else { return nil }
        return rows
    }
    package static func role(_ e: Element) -> String { string(e, kAXRoleAttribute) }
    package static func actions(_ e: Element) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(e, &names) == .success else { return [] }
        return names as? [String] ?? []
    }
    package static func writable(_ e: Element, _ key: String) -> Bool {
        var value = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(e, key as CFString, &value) == .success && value.boolValue
    }
    package static func same(_ a: Element?, _ b: Element?) -> Bool {
        guard let a, let b else { return false }
        return CFEqual(a, b)
    }
    package static func panelButton(_ e: Element, labels: Set<String>) -> Bool {
        role(e) == kAXButtonRole && labels.contains(string(e, kAXTitleAttribute))
    }
}
