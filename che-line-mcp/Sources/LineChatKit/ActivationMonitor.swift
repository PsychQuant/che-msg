import ApplicationServices
import Foundation
import LineLocalReader

struct ActivationState {
    var activated = false
    mutating func observe(_ frontmost: Bool?) throws {
        if frontmost == true { activated = true }
        if activated { throw ReadFailure("line_activated") }
        guard frontmost != nil else { throw ReadFailure("background_unconfirmed") }
    }
}

/// One synchronous download owns this run loop source. An activation
/// queued while AXPress is blocking must survive until the next check.
package final class ActivationMonitor {
    private final class Signal { var state = ActivationState() }
    private let signal = Signal()
    private let observer: AXObserver
    private let ui: AXClient
    private let runLoop: CFRunLoop

    package init(_ ui: AXClient) throws {
        var monitor: AXObserver?
        let created = AXObserverCreate(ui.pid, { _, _, _, context in
            guard let context else { return }
            Unmanaged<Signal>.fromOpaque(context).takeUnretainedValue().state.activated = true
        }, &monitor)
        guard created == .success, let monitor,
              AXObserverAddNotification(monitor, ui.app, kAXApplicationActivatedNotification as CFString,
                                        Unmanaged.passUnretained(signal).toOpaque()) == .success
        else { throw ReadFailure("activation_monitor_unavailable") }
        self.ui = ui
        self.observer = monitor
        runLoop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(runLoop, AXObserverGetRunLoopSource(monitor), .defaultMode)
    }

    deinit {
        CFRunLoopRemoveSource(runLoop, AXObserverGetRunLoopSource(observer), .defaultMode)
        AXObserverRemoveNotification(observer, ui.app, kAXApplicationActivatedNotification as CFString)
    }

    package func wait(_ seconds: TimeInterval) {
        CFRunLoopRunInMode(.defaultMode, seconds, false)
    }

    package func check() throws {
        wait(0.002)
        guard LineClientIdentity.isLine(ui.pid) else { throw ReadFailure("line_not_identified") }
        let foreground = AX.attribute(ui.app, kAXFrontmostAttribute) as? Bool
        try signal.state.observe(foreground)
    }
}
