import Foundation

/// Writes one line of diagnostics to standard error, or loses it: a line that
/// cannot be written must not change how the process goes on or exits (#176).
public enum DiagnosticLine {
    /// `write(_:)` would raise an Objective-C exception Swift cannot catch, and
    /// a pipe nobody reads sends SIGPIPE, so that signal is ignored for the
    /// length of the write. It is ignored in this process only: a flag on the
    /// descriptor would stay on a pipe that other processes share.
    public static func write(_ line: String, to output: FileHandle = .standardError) {
        let before = signal(SIGPIPE, SIG_IGN)
        defer { _ = signal(SIGPIPE, before) }
        try? output.write(contentsOf: Data((line + "\n").utf8))
    }
}
