import Foundation

/// Writes one line of diagnostics to standard error, or loses it: a line that
/// cannot be written must not change how the process goes on or exits (#176).
public enum DiagnosticLine {
    /// `write(_:)` would raise an Objective-C exception Swift cannot catch, and
    /// a pipe whose reader has gone sends SIGPIPE, so that signal is ignored
    /// from the first line on. Putting it back would race with another line
    /// being written. A flag on the descriptor would stay on a pipe that other
    /// processes share.
    public static func write(_ line: String, to output: FileHandle = .standardError) {
        _ = signal(SIGPIPE, SIG_IGN)
        try? output.write(contentsOf: Data((line + "\n").utf8))
    }
}
