import Darwin
import Foundation
import os

/// The MCP server's end of the socket (telegram-sync-process, "Requests are handed to the sync process";
/// PsychQuant/che-msg#62, #216).
public enum SyncRelayClient {
    public enum Outcome: Equatable, Sendable {
        case answered(SyncAnswer)
        /// The sync process has not started the request and will not; the text says why.
        case notTaken(String)
        /// The request was sent and the connection ended without an answer: it can still be running.
        case lost
    }

    /// Hands `request` to the sync process and waits for the answer, however long that takes. The end of the sync
    /// process ends the connection, and with it the wait. So does a cancelled task: the sync process then cancels a
    /// call, and goes on with an archive.
    public static func ask(_ request: SyncRequest, at socket: SyncSocket,
                           peerUserID: @escaping @Sendable (Int32) -> uid_t? = SyncSocket.peerUserID,
                           owner: uid_t = getuid()) async -> Outcome {
        let connection = Connection()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                // A thread of its own: the wait would keep one of the few that run every other task.
                Thread.detachNewThread {
                    done.resume(returning: outcome(of: request, at: socket, connection, peerUserID: peerUserID, owner: owner))
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    /// The connection of one request, which a cancelled task ends from another thread.
    private final class Connection: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: (stream: UnixStream?.none, isCancelled: false))

        /// False when the task was cancelled before.
        func begin(_ stream: UnixStream) -> Bool {
            state.withLock { state in
                state.stream = stream
                return !state.isCancelled
            }
        }

        func cancel() {
            state.withLock { state in
                state.isCancelled = true
                if let stream = state.stream { shutdown(stream.descriptor, SHUT_RDWR) }
            }
        }
    }

    private static func outcome(of request: SyncRequest, at socket: SyncSocket, _ connection: Connection,
                                peerUserID: (Int32) -> uid_t?, owner: uid_t) -> Outcome {
        let stream: UnixStream
        do {
            stream = try socket.connect()
        } catch {
            return .notTaken(error.localizedDescription)
        }
        guard peerUserID(stream.descriptor) == owner else {
            return .notTaken("its socket belongs to a process of another user")
        }
        guard connection.begin(stream) else { return .notTaken("the call was cancelled") }
        guard let line = try? request.line() else { return .notTaken("the request could not be sent") }
        guard line.count <= SyncRequest.longestLine else {
            return .notTaken("the request has \(line.count) bytes and the limit is \(SyncRequest.longestLine) bytes, so it was "
                + "not sent and nothing was done")
        }
        // A line that did not go out whole has no newline, so the sync process does not take it for a request.
        guard (try? stream.write(line)) != nil else {
            return .notTaken("the request could not be sent")
        }
        guard let answer = stream.readLine(limit: .max).flatMap({ try? SyncAnswer(line: $0) }) else { return .lost }
        if case .refused(let reason) = answer { return .notTaken("it refused the request: \(reason)") }
        return .answered(answer)
    }
}
