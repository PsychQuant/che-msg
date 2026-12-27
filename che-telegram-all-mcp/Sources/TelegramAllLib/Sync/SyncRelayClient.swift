import Darwin
import Foundation

/// The MCP server's end of the socket (telegram-chat-archive, "The sync process archives for the server";
/// PsychQuant/che-msg#62).
public enum SyncRelayClient {
    public enum Outcome: Equatable, Sendable {
        case answered(SyncAnswer)
        /// The sync process has not started the request and will not; the text says why.
        case notTaken(String)
        /// The request was sent and the connection ended without an answer: it can still be running.
        case lost
    }

    /// Hands `request` to the sync process and waits for the answer, however long that takes. The end of the sync
    /// process ends the connection, and with it the wait.
    public static func ask(_ request: SyncRequest, at socket: SyncSocket,
                           peerUserID: @escaping @Sendable (Int32) -> uid_t? = SyncSocket.peerUserID,
                           owner: uid_t = getuid()) async -> Outcome {
        await withCheckedContinuation { done in
            // A thread of its own: the wait would keep one of the few that run every other task.
            Thread.detachNewThread {
                done.resume(returning: outcome(of: request, at: socket, peerUserID: peerUserID, owner: owner))
            }
        }
    }

    private static func outcome(of request: SyncRequest, at socket: SyncSocket, peerUserID: (Int32) -> uid_t?,
                                owner: uid_t) -> Outcome {
        let stream: UnixStream
        do {
            stream = try socket.connect()
        } catch {
            return .notTaken(error.localizedDescription)
        }
        guard peerUserID(stream.descriptor) == owner else {
            return .notTaken("its socket belongs to a process of another user")
        }
        // A line that did not go out whole has no newline, so the sync process does not take it for a request.
        guard let line = try? request.line(), (try? stream.write(line)) != nil else {
            return .notTaken("the request could not be sent")
        }
        guard let answer = stream.readLine(limit: .max).flatMap({ try? SyncAnswer(line: $0) }) else { return .lost }
        if case .refused(let reason) = answer { return .notTaken("it refused the request: \(reason)") }
        return .answered(answer)
    }
}
