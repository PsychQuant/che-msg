import Darwin
import Foundation

/// Resolve only the already running, installed desktop client. This check
/// deliberately does not authorize any read of a native message database.
package enum LineClientIdentity {
    package static func runningPID() throws -> pid_t {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        child.arguments = ["-x", "LINE"]
        child.environment = ["LC_ALL": "C"]
        let output = Pipe()
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        try child.run()
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        child.waitUntilExit()
        let lines = String(decoding: bytes, as: UTF8.self).split(separator: "\n")
        guard child.terminationStatus == 0, lines.count == 1,
              let value = pid_t(lines[0]), value > 0, Self.isLine(value) else {
            throw ReadFailure("line_not_identified")
        }
        return value
    }

    package static func isLine(_ pid: pid_t) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard n > 0, n <= buffer.count else { return false }
        return String(decoding: buffer.prefix(Int(n)), as: UTF8.self) == "/Applications/LINE.app/Contents/MacOS/LINE"
    }
}
