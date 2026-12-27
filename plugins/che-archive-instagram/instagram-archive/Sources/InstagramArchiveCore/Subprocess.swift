import Foundation

enum Subprocess {
    struct TimedOut: Error, CustomStringConvertible { let description: String }

    /// Runs a program to its end and gives its output without the white space around it. Throws when the
    /// program has not ended, or something it started still holds its output open, after `timeout` seconds.
    static func run(
        _ executable: URL, _ arguments: [String], environment: [String: String]? = nil, timeout: TimeInterval
    ) throws -> (code: Int32, output: String, errors: String) {
        let process = Process()
        // One signal each for the end of the program and of its two outputs.
        let ended = DispatchSemaphore(value: 0)
        let output = Received(ended)
        let errors = Received(ended)
        defer { output.stop(); errors.stop() }
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output.pipe
        process.standardError = errors.pipe
        process.terminationHandler = { _ in ended.signal() }
        try process.run()

        let deadline = DispatchTime.now() + timeout
        guard (0..<3).allSatisfy({ _ in ended.wait(timeout: deadline) == .success }) else {
            stop(process)
            throw TimedOut(description: "\(executable.lastPathComponent) 在 \(Int(timeout)) 秒內沒有結束。")
        }
        return (process.terminationStatus, output.text, errors.text)
    }

    /// Asks the program to end, and ends it when it has not after two seconds.
    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        for _ in 0..<20 where process.isRunning { Thread.sleep(forTimeInterval: 0.1) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    /// What arrives in one pipe, taken as it comes: a full pipe would stop the program.
    private final class Received: @unchecked Sendable {
        let pipe = Pipe()
        private let lock = NSLock()
        private var data = Data()

        init(_ ended: DispatchSemaphore) {
            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let chunk = handle.availableData
                guard chunk.isEmpty else {
                    self?.lock.withLock { self?.data.append(chunk) }
                    return
                }
                handle.readabilityHandler = nil
                ended.signal()
            }
        }

        func stop() { pipe.fileHandleForReading.readabilityHandler = nil }

        var text: String {
            lock.withLock { String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }
}
