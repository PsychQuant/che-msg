import Foundation
import Testing
@testable import SlackWebLib

/// spec: slack-web-client — Requirement "Cancelled calls". Each test ends on
/// its own even when a cancelled caller is never resumed: it polls with a
/// deadline before it awaits that caller, and opens the gate first.
@Suite("Cancelled calls")
struct CallCancellationTests {
    static let team = "T01"
    static let credential = SlackCredential(teamID: team, token: "xoxc-1", cookie: "abc")

    static func client(_ transport: any SlackTransport, slots: Int = 1) -> SlackWebClient {
        SlackWebClient(transport: transport,
                       pacing: SlackPacingConfig(minIntervalMilliseconds: 0, maxConcurrency: slots)!,
                       clock: VirtualClock())
    }

    /// Starts one call of `method` and returns once the pacer has queued it,
    /// so callers join the queue in a known order.
    static func queued(_ method: String, on client: SlackWebClient) async -> Task<Data, any Error> {
        let before = await client.pacer.queuedCount(workspace: team)
        let task = Task { try await client.call(method, parameters: [:], credential: credential) }
        #expect(await eventually { await client.pacer.queuedCount(workspace: team) == before + 1 })
        return task
    }

    // spectra-scenario: slack-web-client / A queued call is cancelled / a queued caller leaves while the slot stays taken
    @Test("a queued call that is cancelled ends at once, with no slot released; the calls behind it keep their order")
    func queuedCallLeaves() async throws {
        let transport = GatedTransport()
        let client = Self.client(transport)
        let holder = Task { try await client.call("m.holder", parameters: [:], credential: Self.credential) }
        #expect(await eventually { await transport.gate.inFlight == 1 })
        let cancelled = await Self.queued("m.cancelled", on: client)
        let second = await Self.queued("m.second", on: client)
        let third = await Self.queued("m.third", on: client)

        cancelled.cancel()
        let left = await eventually { await client.pacer.queuedCount(workspace: Self.team) == 2 }

        #expect(left, "the cancelled caller is still queued")
        #expect(await transport.gate.inFlight == 1, "no slot was released")
        if left { await #expect(throws: CancellationError.self) { try await cancelled.value } }
        await transport.gate.open()
        _ = try await holder.value
        _ = try await second.value
        _ = try await third.value
        _ = try? await cancelled.value
        #expect(transport.methods == ["m.holder", "m.second", "m.third"])
        #expect(await transport.gate.maxInFlight == 1)
        #expect(await client.pacer.inFlightCount(workspace: Self.team) == 0)
    }

    // spectra-scenario: slack-web-client / A cancelled call is not sent / a caller cancelled before a free slot
    @Test("a call cancelled before it takes a free slot sends nothing and uses up no start")
    func cancelledBeforeStart() async throws {
        let transport = RecordingTransport()
        let clock = VirtualClock()
        let client = SlackWebClient(transport: transport,
                                    pacing: SlackPacingConfig(minIntervalMilliseconds: 1000, maxConcurrency: 1)!,
                                    clock: clock)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.call("auth.test", parameters: [:], credential: Self.credential)
        }

        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(await transport.requests.isEmpty)

        _ = try await client.call("auth.test", parameters: [:], credential: Self.credential)
        #expect(await transport.starts == [.zero], "the cancelled call used up a start")
        #expect(await client.pacer.inFlightCount(workspace: Self.team) == 0)
    }

    @Test("a call cancelled before it can queue ends without waiting for a slot")
    func cancelledBeforeQueueing() async throws {
        let transport = GatedTransport()
        let client = Self.client(transport)
        let holder = Task { try await client.call("m.holder", parameters: [:], credential: Self.credential) }
        #expect(await eventually { await transport.gate.inFlight == 1 })
        let ended = Flag()
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            defer { ended.set() }
            return try await client.call("m.cancelled", parameters: [:], credential: Self.credential)
        }

        #expect(await eventually { ended.isSet }, "the cancelled caller is still waiting")
        await transport.gate.open()
        _ = try await holder.value
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(transport.methods == ["m.holder"])
    }

    /// `URLSession` ends a cancelled request with `URLError(.cancelled)`,
    /// not `CancellationError`.
    // spectra-scenario: slack-web-client / A request in flight is cancelled / URLError.cancelled in a cancelled task
    @Test("a request in flight when the call is cancelled ends in CancellationError, not a network error",
          arguments: [URLError(.cancelled), URLError(.networkConnectionLost)])
    func cancelledInFlight(error: URLError) async throws {
        let client = Self.client(FailsWhenCancelled(error: error))
        let call = Task { try await client.call("auth.test", parameters: [:], credential: Self.credential) }
        #expect(await eventually { await client.pacer.inFlightCount(workspace: Self.team) == 1 })

        call.cancel()

        await #expect(throws: CancellationError.self) { try await call.value }
        #expect(await client.pacer.inFlightCount(workspace: Self.team) == 0)
    }

    @Test("URLError.cancelled without a cancelled call stays a network error")
    func cancelledByTheTransport() async {
        let client = Self.client(RecordingTransport([.fail(URLError(.cancelled))]))

        await #expect(throws: SlackError.network(URLError(.cancelled).localizedDescription)) {
            try await client.call("auth.test", parameters: [:], credential: Self.credential)
        }
    }

    @Test("an answer that arrived is returned although the call was cancelled meanwhile")
    func answeredAlthoughCancelled() async throws {
        let transport = GatedTransport()
        let client = Self.client(transport)
        let call = Task { try await client.call("auth.test", parameters: [:], credential: Self.credential) }
        #expect(await eventually { await transport.gate.inFlight == 1 })

        call.cancel()
        await transport.gate.open()

        #expect(String(decoding: try await call.value, as: UTF8.self) == #"{"ok":true}"#)
    }

    @Test("postMessage tells a call cancelled in flight from one that sent nothing")
    func postMessageCancellation() async throws {
        let sent = Self.client(FailsWhenCancelled(error: URLError(.cancelled)))
        let inFlight = Task { try await sent.postMessage(channel: "C01", text: "x", credential: Self.credential) }
        #expect(await eventually { await sent.pacer.inFlightCount(workspace: Self.team) == 1 })
        inFlight.cancel()
        await #expect(throws: SlackCancelledInFlight.self) { try await inFlight.value }

        let unsent = Self.client(RecordingTransport())
        let before = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await unsent.postMessage(channel: "C01", text: "x", credential: Self.credential)
        }
        await #expect(throws: CancellationError.self) { try await before.value }
    }
}

/// Holds each request until its task is cancelled, then throws `error`.
struct FailsWhenCancelled: SlackTransport {
    let error: URLError

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try? await Task.sleep(for: .seconds(3600))
        throw error
    }
}

/// A value set once from another task.
final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
