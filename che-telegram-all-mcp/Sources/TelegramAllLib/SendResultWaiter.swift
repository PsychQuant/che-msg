import Foundation

/// A sent message's key while it is pending: its chat and the temporary id
/// TDLib returned when the message was created.
public struct SendKey: Hashable, Sendable {
    public let chatId: Int64
    public let messageId: Int64

    public init(chatId: Int64, messageId: Int64) {
        self.chatId = chatId
        self.messageId = messageId
    }
}

/// What became of one sent file.
public enum SendOutcome: Equatable, Sendable {
    case sent(messageId: Int64)
    case failed(code: Int, message: String)
    case deleted
    case unconfirmed

    /// A failure with TDLib's code and message. The message of code 406 must
    /// not be shown (TDLib's rule, applied by `tdlibCall` to refused requests),
    /// so it is dropped here too, for failures that arrive as updates or on a
    /// message TDLib returns already failed (#130).
    public static func failure(code: Int, message: String) -> SendOutcome {
        .failed(code: code, message: code == 406 ? "" : message)
    }
}

/// Reads send results from TDLib's raw update JSON (#116), using only the
/// fields it needs: a full `Update` decode also decodes the whole `Message`,
/// and an update whose message does not decode is dropped by the client's
/// update callback, so a result would be lost to an unrelated field.
public enum SendResultUpdate {
    private static let markers = ["\"updateMessageSend", "\"updateDeleteMessages\""].map { Data($0.utf8) }

    private struct Payload: Decodable {
        struct TDError: Decodable { let code: Int; let message: String }
        let type: String
        let oldMessageId: Int64?
        let message: MessageKeys?
        let error: TDError?
        let chatId: Int64?
        let messageIds: [Int64]?
        let fromCache: Bool?

        enum CodingKeys: String, CodingKey {
            case type = "@type", oldMessageId = "old_message_id", message, error
            case chatId = "chat_id", messageIds = "message_ids", fromCache = "from_cache"
        }
    }

    private struct MessageKeys: Decodable {
        /// The new message id. Only a success needs it, so an id that is
        /// missing or not a number does not lose a failure (#145).
        let id: Int64?
        let chatId: Int64
        enum CodingKeys: String, CodingKey { case id, chatId = "chat_id" }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try? container.decode(Int64.self, forKey: .id)
            chatId = try container.decode(Int64.self, forKey: .chatId)
        }
    }

    /// The send results `data` carries: one for `updateMessageSendSucceeded`
    /// and `updateMessageSendFailed`, one per id for `updateDeleteMessages`
    /// whose `from_cache` is false, none for anything else.
    public static func read(_ data: Data) -> [(key: SendKey, outcome: SendOutcome)] {
        guard markers.contains(where: { data.range(of: $0) != nil }),
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else { return [] }
        switch payload.type {
        case "updateMessageSendSucceeded":
            guard let old = payload.oldMessageId, let message = payload.message, let new = message.id else { return [] }
            return [(SendKey(chatId: message.chatId, messageId: old), .sent(messageId: new))]
        case "updateMessageSendFailed":
            guard let old = payload.oldMessageId, let message = payload.message else { return [] }
            let error = payload.error
            return [(SendKey(chatId: message.chatId, messageId: old),
                     .failure(code: error?.code ?? 0, message: error?.message ?? "send failed"))]
        case "updateDeleteMessages":
            guard payload.fromCache == false, let chat = payload.chatId else { return [] }
            return (payload.messageIds ?? []).map { (SendKey(chatId: chat, messageId: $0), .deleted) }
        default:
            return []
        }
    }
}

/// Keeps the send results TDLib reports and hands them to the calls that wait
/// for them (#116).
///
/// - The first result of a message stays: a later update does not replace it
///   (#141), and reading it does not use it up, so every wait gets it (#143).
/// - A call waits once for all its messages. At its deadline those without a
///   result are `unconfirmed`, all in one step (#142); nothing is cancelled.
/// - A result is kept for an hour, and longer while a send that was in
///   progress when it arrived has not ended (#144). Results of `send_message`
///   and of other clients' messages are recorded too.
///
/// A class with a lock and not an actor, so that TDLib's update handler can
/// record a result before it returns: updates reach the handler in TDLib's
/// order, and a task per update would not keep it (#146).
public final class SendResultWaiter: @unchecked Sendable {
    public static let unclaimedLifetime: TimeInterval = 3600

    /// A send in progress, from `beginSend()` to `endSend(_:)`.
    public struct SendInProgress: Hashable, Sendable {
        fileprivate let id = UUID()
    }

    /// One call of `results(for:timeout:)` that is still waiting.
    private struct Wait {
        var missing: Set<SendKey>
        var results: [SendKey: SendOutcome]
        let continuation: CheckedContinuation<[SendKey: SendOutcome], Never>
        var deadline: Task<Void, Never>?

        /// Answers the call; what is still missing is `unconfirmed`. Never
        /// called while the lock is held.
        func finish() {
            deadline?.cancel()
            continuation.resume(returning: results.merging(missing.map { ($0, .unconfirmed) }) { result, _ in result })
        }
    }

    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async -> Void
    /// Protects everything below.
    private let lock = NSLock()
    /// How many results have been stored: what is newer than a send is told by
    /// this and not by the clock, which can be set back.
    private var storedCount = 0
    private var stored: [SendKey: (outcome: SendOutcome, at: Date, number: Int)] = [:]
    private var waits: [UUID: Wait] = [:]
    /// The sends in progress, each with `storedCount` when it began.
    private var sends: [SendInProgress: Int] = [:]

    public convenience init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(now: now, sleep: { try? await Task.sleep(for: $0) })
    }

    /// `sleep` waits for a call's deadline; tests decide when it passes.
    init(now: @escaping @Sendable () -> Date = { Date() }, sleep: @escaping @Sendable (Duration) async -> Void) {
        self.now = now
        self.sleep = sleep
    }

    /// Records `outcome` for `key`, unless `key` already has a result, and
    /// answers the calls it completes.
    public func record(_ outcome: SendOutcome, for key: SendKey) {
        record([(key, outcome)])
    }

    /// Records the results of one update. Old results are looked for once and
    /// not once per message: a deletion can name thousands, and TDLib's other
    /// answers wait until this returns.
    func record(_ results: [(SendKey, SendOutcome)]) {
        guard !results.isEmpty else { return }
        let completed = lock.withLock { () -> [Wait] in
            let time = dropOldResults()
            return results.flatMap { store($0.1, for: $0.0, at: time) }
        }
        completed.forEach { $0.finish() }
    }

    /// Stores a first result and returns the calls it completes. Call with the
    /// lock held.
    private func store(_ outcome: SendOutcome, for key: SendKey, at time: Date) -> [Wait] {
        guard stored[key] == nil else { return [] }
        storedCount += 1
        stored[key] = (outcome, time, storedCount)
        var completed: [Wait] = []
        for (id, var wait) in waits where wait.missing.remove(key) != nil {
            wait.results[key] = outcome
            waits[id] = wait.missing.isEmpty ? nil : wait
            if wait.missing.isEmpty { completed.append(wait) }
        }
        return completed
    }

    /// The outcome of every key in `keys`, waiting at most `timeout` in all.
    public func results(for keys: [SendKey], timeout: Duration) async -> [SendKey: SendOutcome] {
        let wanted = Set(keys)
        let id = UUID()
        return await withCheckedContinuation { continuation in
            let known = lock.withLock { () -> [SendKey: SendOutcome] in
                let known = stored.filter { wanted.contains($0.key) }.mapValues(\.outcome)
                if known.count < wanted.count {
                    waits[id] = Wait(missing: wanted.subtracting(known.keys), results: known, continuation: continuation)
                }
                return known
            }
            guard known.count < wanted.count else { return continuation.resume(returning: known) }
            // Started only now, so that the deadline always finds the wait.
            let deadline = Task { [self, sleep] in
                await sleep(timeout)
                guard !Task.isCancelled else { return }
                lock.withLock { waits.removeValue(forKey: id) }?.finish()
            }
            let isOver = lock.withLock { () -> Bool in
                waits[id]?.deadline = deadline
                return waits[id] == nil
            }
            if isOver { deadline.cancel() }
        }
    }

    /// Marks the start of a send: until `endSend(_:)`, no result recorded from
    /// now on is dropped for its age.
    public func beginSend() -> SendInProgress {
        let send = SendInProgress()
        lock.withLock { sends[send] = storedCount }
        return send
    }

    public func endSend(_ send: SendInProgress) {
        lock.withLock { sends[send] = nil }
    }

    /// Drops the results that are too old now, and returns the time it went by.
    /// Call with the lock held.
    private func dropOldResults() -> Date {
        let time = now()
        let anHourAgo = time.addingTimeInterval(-Self.unclaimedLifetime)
        let beforeEverySend = sends.values.min() ?? .max
        stored = stored.filter { $0.value.at >= anHourAgo || $0.value.number > beforeEverySend }
        return time
    }

    var unclaimedCount: Int { lock.withLock { stored.count } }
    var waitingCount: Int { lock.withLock { waits.count } }
}
