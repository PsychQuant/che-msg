import Darwin
import Foundation
import os

/// The sync process's end of the socket (telegram-sync-process, "Two archive requests are handed to the sync
/// process"; PsychQuant/che-msg#62). It takes connections at once and runs their requests one after the other, each
/// to its end, whether or not the client still waits, unless TDLib is given up. It has nothing to do with the loop
/// that writes heartbeats.
final class SyncRelay: Sendable {
    /// A request is a handful of fields; the longest is a list of message ids.
    private static let longestRequest = 1 << 20
    /// Seconds a client gets to send its request, or to take a part of its answer.
    private static let patience = 5

    private typealias Waiting = (request: SyncRequest, client: UnixStream)
    private typealias Listener = (source: DispatchSourceRead, socket: SyncSocket)

    private struct State {
        var waiting: [Waiting] = []
        var isWorking = false
        var worker: Task<Void, Never>?
        /// The client of the request that runs.
        var served: UnixStream?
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
    var isRunning: Bool { state.withLock { $0.isWorking } }
    /// Whether it takes no more requests and none runs.
    var hasEnded: Bool { state.withLock { $0.hasStopped && !$0.isWorking } }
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

    /// Takes the socket away and refuses what waits. The request that runs goes on.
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

    /// Ends the connection of the client whose request runs, which then knows that no answer comes, and cancels the
    /// request. In this order, so that the error a cancelled request ends with cannot be sent as its answer.
    func abandon() {
        let (worker, client) = state.withLock { ($0.worker, $0.served) }
        if let client { shutdown(client.descriptor, SHUT_RDWR) }
        worker?.cancel()
    }

    private static let releasing = SyncAnswer.refused("the sync process is releasing TDLib")

    private func receive(from client: UnixStream) {
        guard peerUserID(client.descriptor) == owner else { return }
        client.setTimeout(seconds: Self.patience)
        do {
            guard let line = client.readLine(limit: Self.longestRequest) else {
                throw SyncRequest.Refusal(reason: "the request cannot be read")
            }
            enqueue((try SyncRequest(line: line), client))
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
        while let (request, client) = nextRequest() {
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
