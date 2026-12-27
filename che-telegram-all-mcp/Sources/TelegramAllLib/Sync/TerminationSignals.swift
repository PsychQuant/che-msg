import Foundation

/// SIGTERM (launchd, `kill`) and SIGINT (Control-C) as a cancellation, so that TDLib is closed before the process
/// ends (PsychQuant/che-msg#62).
public enum TerminationSignals {
    private static let numbers = [SIGTERM, SIGINT]

    /// Runs `operation` in a task that either signal cancels, and returns its result. The signals do their usual
    /// work again afterwards.
    public static func cancelling<T: Sendable>(_ operation: @escaping @Sendable () async -> T) async -> T {
        let cancellation = Cancellation()
        var sources: [DispatchSourceSignal] = []
        for number in numbers { sources.append(await watch(number) { cancellation.cancel() }) }
        // Only now: until a source watches, a signal has to end the process as usual, or it would be lost.
        let previous = numbers.map { signal($0, SIG_IGN) }
        let task = Task.detached { await operation() }
        cancellation.attach { task.cancel() }
        let result = await task.value
        sources.forEach { $0.cancel() }
        for (number, handler) in zip(numbers, previous) { signal(number, handler) }
        return result
    }

    /// Returns once the source is registered with the kernel.
    private static func watch(_ number: Int32, _ handler: @escaping @Sendable () -> Void) async -> DispatchSourceSignal {
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
        source.setEventHandler(handler: handler)
        await withCheckedContinuation { continuation in
            source.setRegistrationHandler { continuation.resume() }
            source.resume()
        }
        return source
    }

    /// A cancellation that can come before there is anything to cancel.
    private final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var isCancelled = false
        private var action: (@Sendable () -> Void)?

        func cancel() {
            lock.withLock { isCancelled = true; return action }?()
        }

        func attach(_ action: @escaping @Sendable () -> Void) {
            if lock.withLock({ self.action = action; return isCancelled }) { action() }
        }
    }
}
