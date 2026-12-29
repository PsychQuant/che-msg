import Darwin
import Foundation
import os

/// The sync process's end of the socket (telegram-sync-process, "Requests are handed to the sync process";
/// PsychQuant/che-msg#62, #216). It takes connections at once. Archives and media downloads run one after the other,
/// each to its end, whether or not the client still waits, unless TDLib is given up. A call runs at once, beside
/// them and beside other calls, and is cancelled when its client goes away, as the server cancels its own. It has
/// nothing to do with the loop that writes heartbeats.
final class SyncRelay: Sendable {
    /// A request is a handful of fields; the longest is a list of message ids.
    private static let longestRequest = 1 << 20
    /// Seconds a client gets to send its request, or to take a part of its answer.
    private static let patience = 5

    private typealias Waiting = (request: SyncRequest, client: UnixStream)
    private typealias Listener = (source: DispatchSourceRead, socket: SyncSocket)
    /// A call that runs. `departure` tells when its client goes away.
    private typealias Call = (task: Task<Void, Never>, client: UnixStream, departure: DispatchSourceRead)

    private struct State {
        var waiting: [Waiting] = []
        var isWorking = false
        var worker: Task<Void, Never>?
        /// The client of the archive or download that runs.
        var served: UnixStream?
        var calls: [UUID: Call] = [:]
        var hasStopped = false
        var listener: Listener?
    }

    private let peerUserID: @Sendable (Int32) -> uid_t?
    private let owner: uid_t
    private let run: @Sendable (SyncRequest) async throws -> String
    private let connections = DispatchQueue(label: "telegram-all.sync.relay", attributes: .concurrent)
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(peerUserID: @escaping @Sendable (Int32) -> uid_t? = SyncSocket.peerUserID, owner: uid_t = getuid(),
         run: @escaping @Sendable (SyncRequest) async throws -> String) {
        self.peerUserID = peerUserID
        self.owner = owner
        self.run = run
    }

    /// Whether a request runs or its answer is being sent.
    var isRunning: Bool { state.withLock { $0.isWorking || !$0.calls.isEmpty } }
    /// The same for an archive or a download, which writes files, also when TDLib is closed.
    var isArchiving: Bool { state.withLock { $0.isWorking } }
    /// Whether it takes no more requests and none runs.
    var hasEnded: Bool { state.withLock { $0.hasStopped && !$0.isWorking && $0.calls.isEmpty } }
    /// Archives and downloads that wait for the one that runs.
    var waitingCount: Int { state.withLock { $0.waiting.count } }

    func start(at socket: SyncSocket) throws {
        let descriptor = try socket.listen()
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: connections)
        source.setEventHandler { [weak self] in
            while true {
                let accepted = accept(descriptor, nil, nil)
                guard accepted >= 0 else { return }
                let client = UnixStream(descriptor: accepted)
                self?.connections.async { [weak self] in self?.receive(from: client) }
            }
        }
        source.setCancelHandler { close(descriptor) }
        state.withLock { $0.listener = (source, socket) }
        source.resume()
    }

    /// Takes the socket away and refuses what waits. What runs goes on.
    func stopAccepting() {
        let (listener, refused) = state.withLock { state -> (Listener?, [Waiting]) in
            state.hasStopped = true
            defer { state.listener = nil; state.waiting = [] }
            return (state.listener, state.waiting)
        }
        if let listener {
            listener.socket.remove()
            listener.source.cancel()
        }
        for (_, client) in refused { Self.send(Self.releasing, to: client) }
    }

    /// Ends the connections of the clients whose requests run, which then know that no answer comes, and cancels the
    /// requests. In this order, so that the error a cancelled request ends with cannot be sent as its answer.
    func abandon() {
        let (worker, served, calls) = state.withLock { ($0.worker, $0.served, Array($0.calls.values)) }
        for client in calls.map(\.client) + [served].compactMap({ $0 }) { shutdown(client.descriptor, SHUT_RDWR) }
        worker?.cancel()
        for call in calls { call.task.cancel() }
    }

    private static let releasing = SyncAnswer.refused("the sync process is releasing TDLib")

    private func receive(from client: UnixStream) {
        guard peerUserID(client.descriptor) == owner else { return }
        client.setTimeout(seconds: Self.patience)
        do {
            guard let line = client.readLine(limit: Self.longestRequest) else {
                throw SyncRequest.Refusal(reason: "the request cannot be read")
            }
            let request = try SyncRequest(line: line)
            if case .call = request { start(request, for: client) } else { enqueue((request, client)) }
        } catch {
            Self.send(SyncAnswer(error: error), to: client)
        }
    }

    private func enqueue(_ next: Waiting) {
        let isTaken = state.withLock { state in
            guard !state.hasStopped else { return false }
            state.waiting.append(next)
            if !state.isWorking {
                state.isWorking = true
                state.worker = Task { await work() }
            }
            return true
        }
        if !isTaken { Self.send(Self.releasing, to: next.client) }
    }

    private func work() async {
        while let (request, client) = nextRequest() { await answer(request, for: client) }
    }

    /// Runs a call in a task of its own. One whose client has already gone is not started: nobody waits for it.
    private func start(_ request: SyncRequest, for client: UnixStream) {
        guard !client.peerHasEnded() else { return }
        let id = UUID()
        let departure = DispatchSource.makeReadSource(fileDescriptor: client.descriptor, queue: connections)
        departure.setEventHandler { [weak self] in
            guard client.peerHasEnded() else { return }
            departure.cancel()
            self?.state.withLock { $0.calls[id]?.task }?.cancel()
        }
        // Keeps the descriptor open for as long as the source looks at it.
        departure.setCancelHandler { withExtendedLifetime(client) {} }
        let isTaken = state.withLock { state in
            guard !state.hasStopped else { return false }
            let task = Task {
                await answer(request, for: client)
                departure.cancel()
                self.state.withLock { _ = $0.calls.removeValue(forKey: id) }
            }
            state.calls[id] = (task, client, departure)
            return true
        }
        // A source has to be activated before it is released, also one that is not used.
        if !isTaken { departure.cancel() }
        departure.activate()
        if !isTaken { Self.send(Self.releasing, to: client) }
    }

    private func answer(_ request: SyncRequest, for client: UnixStream) async {
        let answer: SyncAnswer
        do {
            // It can have waited behind a long one, and directories and links change.
            try request.checkOutputDirectory()
            answer = .result(try await run(request))
        } catch { answer = SyncAnswer(error: error) }
        await withCheckedContinuation { done in
            connections.async {
                Self.send(answer, to: client)
                done.resume()
            }
        }
    }

    private func nextRequest() -> Waiting? {
        state.withLock { state in
            let next = state.waiting.isEmpty ? nil : state.waiting.removeFirst()
            state.served = next?.client
            state.isWorking = next != nil
            return next
        }
    }

    /// A client that has gone away gets no answer; what was done stays done.
    private static func send(_ answer: SyncAnswer, to client: UnixStream) {
        guard let line = try? answer.line() else { return }
        try? client.write(line)
    }
}
