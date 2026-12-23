import Foundation
import LineLocalReader

package struct DownloadReceipt: Encodable, Sendable, Equatable {
    package let status: String
    package let messageCount: Int?
    package let skippedCount: Int?

    package init(status: String, messageCount: Int? = nil, skippedCount: Int? = nil) {
        self.status = status
        self.messageCount = messageCount
        self.skippedCount = skippedCount
    }
}

/// The background path has no keyboard, focus, arbitrary value or coordinate command.
enum DownloadAction: Equatable { case openMenu, saveChat, name, save, cancel }

protocol DownloadSession: AnyObject {
    func check() throws
    func observe() throws -> Surface
    func perform(_ action: DownloadAction) throws
    func protect() throws
    func restore() throws
    func verify() throws -> DownloadReceipt?
    func wait(_ seconds: TimeInterval)
}

enum DownloadFlow {
    static func run(_ session: any DownloadSession, testPanel: Bool = false, checkName: Bool = false) throws -> DownloadReceipt {
        let outcome = Result { try capture(session, testPanel: testPanel, checkName: checkName) }
        let restoration = Result { try session.restore() }
        session.wait(0.55)
        // Preserve the original cause if restoration also fails. Activation
        // is always surfaced, including a late event during restoration.
        let last = Result { try session.check() }
        if case .failure(let error) = last, (error as? ReadFailure)?.reason == "line_activated" { throw error }
        let receipt = try outcome.get()
        try restoration.get()
        try last.get()
        return receipt
    }

    private static func capture(_ ui: any DownloadSession, testPanel: Bool, checkName: Bool) throws -> DownloadReceipt {
        func act(_ action: DownloadAction) throws {
            try ui.check()
            try ui.perform(action)
        }
        func next(_ reason: String, accepting: (Surface) -> Bool) throws -> Surface {
            let deadline = ContinuousClock.now + .seconds(6)
            repeat {
                ui.wait(0.12)
                try ui.check()
                let view = try ui.observe()
                if accepting(view) { return view }
                if view == .conflict { throw ReadFailure("unexpected_panel") }
            } while ContinuousClock.now < deadline
            throw ReadFailure(reason)
        }
        var protected = false
        func protect() throws {
            guard !protected else { return }
            try ui.check()
            try ui.protect()
            protected = true
            try ui.check()
        }
        func cancel() throws {
            try protect()
            try act(.cancel)
            _ = try next("cancel_unconfirmed") { if case .window = $0 { true } else { false } }
        }

        try ui.check()
        guard case .window(let canOpen) = try ui.observe() else { throw ReadFailure("unexpected_panel") }
        guard canOpen else { throw ReadFailure("chat_menu_unavailable") }
        try act(.openMenu)
        let menu = try next("menu_unconfirmed") { if case .menu = $0 { true } else { false } }
        guard case .menu(let contents) = menu else { throw ReadFailure("menu_unconfirmed") }
        let matches = contents.items.filter(\.isSave)
        guard matches.count == 1, let item = matches.first, item.enabled, item.action == .press
        else { throw ReadFailure("press_required") }
        try act(.saveChat)
        let panel = try next("panel_unconfirmed") { if case .sheet = $0 { true } else { false } }
        guard case .sheet(let initial) = panel else { throw ReadFailure("panel_unconfirmed") }
        if testPanel && !checkName {
            try cancel()
            return DownloadReceipt(status: "panel_cancelled")
        }
        guard initial.directoryVerified else {
            try cancel()
            throw ReadFailure("destination_unconfirmed")
        }
        do {
            try act(.name)
            // AppKit may rebuild the panel while applying the filename.
            // Confirm its value in the background before hiding the app.
            ui.wait(0.35)
            let named = try next("name_unconfirmed") {
                guard case .sheet(let sheet) = $0 else { return false }
                return !sheet.directoryVerified || (sheet.canSave && sheet.nameMatched)
            }
            guard case .sheet(let sheet) = named, sheet.directoryVerified, sheet.canSave, sheet.nameMatched
            else { throw ReadFailure("destination_unconfirmed") }
            try protect()
            if checkName {
                try cancel()
                return DownloadReceipt(status: "name_verified_and_cancelled")
            }
            try act(.save)
        } catch let error as ReadFailure where error.reason == "save_unconfirmed" {
            // A timed out AXPress might already have submitted. Don't try again.
        } catch {
            try? cancel()
            throw error
        }

        // Once Save has been submitted the exact output still needs to be
        // secured, even if LINE unexpectedly activated. Never touch the UI
        // again after an activation, or turn that incident into success.
        let deadline = ContinuousClock.now + Command.save.responseTimeout
        var failure: Error?
        var closed = false
        repeat {
            ui.wait(0.2)
            if failure == nil {
                do {
                    try ui.check()
                    if !closed {
                        switch try ui.observe() {
                        case .conflict:
                            try cancel()
                            throw ReadFailure("replacement_refused")
                        case .window: closed = true
                        default: break
                        }
                    }
                } catch let error as ReadFailure where ["replacement_refused", "cancel_unconfirmed"].contains(error.reason) {
                    throw error
                } catch { failure = error }
            }
            if closed || failure != nil, let receipt = try ui.verify() {
                if let failure { throw failure }
                try ui.check()
                return receipt
            }
        } while ContinuousClock.now < deadline
        if let failure { throw failure }
        throw ReadFailure("save_unconfirmed")
    }
}
