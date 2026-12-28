import Darwin
import Foundation

/// The sync process's end of the socket (telegram-sync-process, "Two archive requests are handed to the sync
/// process"; PsychQuant/che-msg#62). It takes connections at once and runs their requests one after the other, each
/// to its end, whether or not the client still waits, unless TDLib is given up. It has nothing to do with the loop
/// that writes heartbeats.
final class SyncRelay: @unchecked Sendable {
    /// A request is a handful of fields; the longest is a list of message ids.
    private static let longestRequest = 1 << 20
    /// Seconds a client gets to send its request, or to take a part of its answer.
    private static let patience = 5

    private typealias Waiting = (request: SyncRequest, client: UnixStream)

    private let peerUserID: @Sendable (Int32) -> uid_t?
    private let owner: uid_t
    private let run: @Sendable (SyncRequest) async throws -> String
    private let connections = DispatchQueue(label: "telegram-all.sync.relay", attributes: .concurrent)

    private let lock = NSLock()
    private var waiting: [Waiting] = []
    private var isWorking = false
    private var worker: Task<Void, Never>?
    /// The client of the request that runs.
    private var served: UnixStream?
    private var hasStopped = false
    private var listener: (source: DispatchSourceRead, socket: SyncSocket)?

    init(peerUserID: @escaping @Sendable (Int32) -> uid_t? = SyncSocket.peerUserID, owner: uid_t = getuid(),
         run: @escaping @Sendable (SyncRequest) async throws -> String) {
        self.peerUserID = peerUserID
        self.owner = owner
        self.run = run
    }

    /// Whether a request runs or its answer is being sent.
    var isRunning: Bool { lock.withLock { isWorking } }
    /// Whether it takes no more requests and none runs.
    var hasEnded: Bool { lock.withLock { hasStopped && !isWorking } }
    var waitingCount: Int { lock.withLock { waiting.count } }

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
        lock.withLock { listener = (source, socket) }
        source.resume()
    }

    /// Takes the socket away and refuses what waits. The request that runs goes on.
    func stopAccepting() {
        let (listener, refused) = lock.withLock { () -> ((source: DispatchSourceRead, socket: SyncSocket)?, [Waiting]) in
            hasStopped = true
            defer { self.listener = nil; waiting = [] }
            return (self.listener, waiting)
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
        let (worker, client) = lock.withLock { (self.worker, served) }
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
        let isTaken = lock.withLock {
            guard !hasStopped else { return false }
            waiting.append(next)
            if !isWorking {
                isWorking = true
                worker = Task { await work() }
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
        lock.withLock {
            let next = waiting.isEmpty ? nil : waiting.removeFirst()
            served = next?.client
            isWorking = next != nil
            return next
        }
    }

    /// A client that has gone away gets no answer; what was done stays done.
    private static func send(_ answer: SyncAnswer, to client: UnixStream) {
        guard let line = try? answer.line() else { return }
        try? client.write(line)
    }
}
