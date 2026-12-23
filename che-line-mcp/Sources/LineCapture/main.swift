import CoreGraphics
import Darwin
import LineCaptureKit

/// Only this executable links keyboard synthesis for explicit legacy
/// controls. The caller rechecks the focused element before invoking send.
func prepare(_ command: GuidedShortcut) -> ((pid_t) -> Void)? {
    let key: CGKeyCode
    let flags: CGEventFlags
    switch command {
    case .down: key = 125; flags = []
    case .space: key = 49; flags = []
    case .goToFolder: key = 5; flags = [.maskCommand, .maskShift]
    }
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false) else { return nil }
    down.flags = flags
    up.flags = flags
    return { pid in
        down.postToPid(pid)
        up.postToPid(pid)
    }
}

exit(Capture.run(Array(CommandLine.arguments.dropFirst()), prepareShortcut: prepare))
