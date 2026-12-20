import ApplicationServices
import Foundation
import LineLocalReader
import LineChatKit

extension LineAccessibility {
    /// Re-resolve the live elements just before each action. A matching label
    /// in a new window isn't sufficient. Never retry an uncertain action.
    func perform(_ command: Command, expected: Observation, destination: CaptureFile?) throws {
        let now = observe(inspecting: false, file: destination?.file, stagingName: destination?.stagingName)
        guard now.view == expected.view, AX.same(now.window, expected.window),
              let target = now.target, AX.same(target, expected.target),
              Self.isLine(pid), AX.flag(app, kAXFrontmostAttribute)
        else { throw ReadFailure("focus_changed") }
        var owner: pid_t = 0
        guard AXUIElementGetPid(target, &owner) == .success, owner == pid,
              AX.flag(target, kAXEnabledAttribute) else { throw ReadFailure("focus_changed") }

        func invoke(_ action: String) throws {
            guard AX.actions(target).contains(action),
                  AXUIElementPerformAction(target, action as CFString) == .success
            else { throw ReadFailure("action_unconfirmed") }
        }
        switch command {
        case .openMenu, .press:
            try invoke(kAXPressAction)
        case .pick:
            try invoke(kAXPickAction)
        case .confirm:
            try invoke(kAXConfirmAction)
        case .focus:
            guard case .menu = now.view, AX.writable(target, kAXFocusedAttribute),
                  AXUIElementSetAttributeValue(target, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
            else { throw ReadFailure("focus_unavailable") }
        case .down, .space:
            guard case .menu = now.view, let focused = now.focused,
                  AX.same(expected.focused, focused),
                  command != .space || AX.same(focused, target) else { throw ReadFailure("focus_changed") }
            // The only possible virtual keys are Down Arrow and Space.
            // In particular, there is no Return, global event or text entry.
            guard let send = prepareShortcut?(command == .down ? .down : .space)
            else { throw ReadFailure("keyboard_unavailable") }
            guard AX.same(AX.element(app, kAXFocusedWindowAttribute), now.window),
                  AX.same(AX.element(app, kAXFocusedUIElementAttribute), focused),
                  AX.flag(app, kAXFrontmostAttribute) else { throw ReadFailure("focus_changed") }
            send(pid)
        case .name, .save:
            guard case let .sheet(sheet) = now.view, sheet.directoryVerified,
                  let field = now.field, AX.same(field, expected.field), let destination
            else { throw ReadFailure("destination_unconfirmed") }
            try destination.requireAbsent()
            if command == .name {
                guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString,
                                                    destination.file.lastPathComponent as CFString) == .success
                else { throw ReadFailure("name_unconfirmed") }
            } else {
                guard sheet.nameMatched && sheet.canSave else { throw ReadFailure("destination_unconfirmed") }
                try invoke(kAXPressAction)
            }
        }
    }
}
