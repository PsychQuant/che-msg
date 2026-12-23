import Foundation

package enum LineAppState: String, Sendable {
    case closed, running, unknown

    /// Match the exact CFBundleExecutable from the desktop client. Never
    /// launch LINE or keep the process IDs, names or arguments of other apps.
    package static func current() -> Self {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        child.arguments = ["-x", "LINE"]
        child.environment = ["LC_ALL": "C"]
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        child.standardError = errors
        let done = DispatchSemaphore(value: 0)
        child.terminationHandler = { _ in done.signal() }
        do {
            try child.run()
            guard done.wait(timeout: .now() + 2) == .success else {
                if child.isRunning { child.terminate() } // Only the pgrep child.
                return .unknown
            }
            guard child.terminationReason == .exit else { return .unknown }
            let diagnostics = try errors.fileHandleForReading.readToEnd()
            return classify(exitCode: child.terminationStatus, hasDiagnostics: diagnostics?.isEmpty == false)
        } catch {
            return .unknown
        }
    }

    static func classify(exitCode: Int32, hasDiagnostics: Bool) -> Self {
        if exitCode == 0 { return .running }
        // A process-list error can produce no matches. It does not prove exit.
        return exitCode == 1 && !hasDiagnostics ? .closed : .unknown
    }

    package var refusal: String? {
        switch self {
        case .running: "line_running"
        case .unknown: "line_state_unknown"
        case .closed: nil
        }
    }
}
