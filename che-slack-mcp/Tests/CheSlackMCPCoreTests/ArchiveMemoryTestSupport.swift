import Foundation
import CheMCPKit
@testable import CheSlackMCPCore
import SlackWebLib

/// One server process over several tool calls: its handler, and so what it
/// remembers, stays, while the fake Slack may change from call to call.
/// `BudgetedArchive` makes a new handler for every call instead, as a
/// server that is restarted between them.
struct RunningServer {
    /// A fake Slack whose answers a test replaces between calls.
    private final class Slack: SlackTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var inner = MethodTransport([:])

        func use(_ transport: MethodTransport) { lock.withLock { inner = transport } }
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            try await lock.withLock { inner }.send(request)
        }
    }

    private let slack = Slack()
    let keychain: MemoryKeychain
    var handler: SlackToolHandler

    init(now: Int = ArchiveManifestTests.firstRun) async throws {
        keychain = try await MemoryKeychain.with([Fake.alpha])
        handler = ArchiveManifestTests.at(now, SlackToolHandler(
            store: SlackCredentialStore(reader: keychain, writer: keychain),
            client: SlackWebClient(transport: slack,
                                   pacing: SlackPacingConfig(minIntervalMilliseconds: 0, maxConcurrency: 1)!,
                                   clock: InstantClock())))
    }

    /// One archive call. With `limit`, its request of that number ends with
    /// `failure`; by default the call's task is cancelled there, as a client
    /// with a fixed time limit cancels it.
    func archive(stoppedAt limit: Int? = nil, by failure: ScriptedAnswer = .fail(CancellationError()),
                 _ arguments: [String: Value] = [:], into output: TemporaryDirectory,
                 _ respond: @escaping MethodTransport.Responder) async -> ArchiveCallOutcome {
        let counter = ArchiveSavedProgressTests.CallCounter()
        let transport = MethodTransport { call in
            guard counter.next() + 1 == limit else { return respond(call) }
            if case .fail(let error) = failure, error is CancellationError {
                withUnsafeCurrentTask { $0?.cancel() }
            }
            return failure
        }
        slack.use(transport)
        let handler = handler
        let merged = ArchiveManifestTests.lookback30.merging(arguments) { $1 }
        let result = await Task { await ArchiveToolTests.archive(handler, into: output, merged) }.value
        return ArchiveCallOutcome(result: result, calls: transport.calls)
    }

    /// Calls until one is complete and listed its whole window; at most
    /// `calls` times.
    func untilComplete(stoppedAt limit: Int, into output: TemporaryDirectory, calls: Int = 8,
                       _ respond: @escaping MethodTransport.Responder) async -> [ArchiveCallOutcome] {
        var outcomes: [ArchiveCallOutcome] = []
        while outcomes.count < calls {
            let outcome = await archive(stoppedAt: limit, into: output, respond)
            outcomes.append(outcome)
            if outcome.complete && outcome.lookbackComplete { break }
        }
        return outcomes
    }
}

extension ArchiveCallOutcome {
    /// The users asked for with `users.info`, in order.
    var lookedUp: [String] { asked("users.info", "user") }
    /// The parents asked for with `conversations.replies`, in order.
    var threads: [String] { asked("conversations.replies", "ts") }

    private func asked(_ method: String, _ parameter: String) -> [String] {
        calls.filter { $0.method == method }.map { $0.parameters[parameter] ?? "" }
    }
}
