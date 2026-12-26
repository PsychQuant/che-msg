import Foundation

/// The send results of one call's files, with the files Telegram's rate limit held back sent
/// again after the wait TDLib gives (PsychQuant/che-msg#181).
///
/// One loop decides everything: it takes results as they arrive, sends a waiting group again when
/// its wait is over, and at the deadline decides all files in one step (#142). No request is made
/// after the deadline: the caller may by then send the files reported failed itself, and the
/// other side would get them twice. None is made after the call was cancelled either, but the
/// uploads that are under way are still waited for: the server may close TDLib once a call ends.
struct FileSends {
    /// One message TDLib created for a file. `group` is the album (or single message) it is in.
    struct File {
        let index: Int
        let group: Int
        let key: SendKey
        let state: SendState
        let resendable: ResendableMessage?
    }

    struct Result: Equatable {
        var outcome: SendOutcome
        /// How long the file waited for the rate limit before it was sent again; nil when it was not.
        var waitedSeconds: Int?
    }

    static let maxResends = 5

    let waiter: SendResultWaiter
    var now: () -> ContinuousClock.Instant = { .now }
    /// In a task of its own, so that a cancelled call does not turn the loop into a busy one.
    var sleep: (Duration) async -> Void = { time in await Task { try? await Task.sleep(for: time) }.value }
    /// TDLib's raw answer to `resendMessages`: a chat id, and failed messages in increasing order.
    let resend: (Int64, [Int64]) async throws -> Data

    private enum Stage {
        case waiting(SendKey)
        case held(ResendableMessage, chatId: Int64, since: ContinuousClock.Instant, until: ContinuousClock.Instant, failure: SendOutcome)
        case done(SendOutcome)
    }

    private struct Entry {
        let index: Int
        let group: Int
        var stage: Stage
        var waited: Duration = .zero
        var resends = 0

        var pendingKey: SendKey? { if case .waiting(let key) = stage { return key } else { return nil } }
        var hasFailed: Bool { if case .done(.failed) = stage { return true } else { return false } }
        var heldUntil: ContinuousClock.Instant? { if case .held(_, _, _, let until, _) = stage { return until } else { return nil } }
    }

    /// The result of each file by its index, all within `timeout`.
    func settle(_ files: [File], timeout: Duration) async -> [Int: Result] {
        let deadline = now() + timeout
        var entries = files.map { file in
            var entry = Entry(index: file.index, group: file.group, stage: .waiting(file.key))
            switch file.state {
            case .sent: entry.stage = .done(.sent(messageId: file.key.messageId))
            case .failed(let code, let text):
                entry.stage = stage(after: .failure(code: code, message: text), file.resendable, chatId: file.key.chatId,
                                    resends: 0, deadline: deadline)
            case .pending: break
            }
            return entry
        }
        while true {
            keepAlbumsWhole(&entries)
            let keys = entries.compactMap(\.pendingKey)
            let due = dueTimes(entries)
            guard !keys.isEmpty || !due.isEmpty else { break }
            let left = min(due.values.min() ?? deadline, deadline) - now()
            if keys.isEmpty {
                if left > .zero { await sleep(left) }
            } else {
                await takeResults(of: keys, within: max(left, .zero), into: &entries, deadline: deadline)
            }
            keepAlbumsWhole(&entries)
            // Looked up again: a result that has just come can make its group wait longer.
            for (group, time) in dueTimes(entries).sorted(by: { $0.key < $1.key }) where time <= now() {
                guard now() < deadline else { break }
                if Task.isCancelled {
                    giveUp(group, in: &entries)
                } else {
                    await sendAgain(group, in: &entries, deadline: deadline)
                }
            }
            guard now() < deadline else { break }
        }
        // A result that came while a request was under way, or together with the last one read.
        let keys = entries.compactMap(\.pendingKey)
        if !keys.isEmpty { await takeResults(of: keys, within: .zero, into: &entries, deadline: deadline) }
        return Dictionary(uniqueKeysWithValues: entries.map { ($0.index, result(of: $0)) })
    }

    /// When each group with held files can be sent again: TDLib refuses the whole request while
    /// the wait of one message is not over, and a group does not overtake an earlier one that waits.
    private func dueTimes(_ entries: [Entry]) -> [Int: ContinuousClock.Instant] {
        let own: [Int: ContinuousClock.Instant] = entries.reduce(into: [:]) { due, entry in
            guard let until = entry.heldUntil else { return }
            due[entry.group] = max(due[entry.group] ?? until, until)
        }
        return own.reduce(into: [:]) { due, group in
            due[group.key] = own.filter { $0.key <= group.key }.values.max()
        }
    }

    /// Sends nothing of an album again once one of its files has failed for good. When the upload of
    /// one file is limited, TDLib fails the others with "Group send failed", which it does not send
    /// again: the limited file alone would leave the album, and the caption, behind.
    private func keepAlbumsWhole(_ entries: inout [Entry]) {
        for group in Set(entries.filter(\.hasFailed).map(\.group)) { giveUp(group, in: &entries) }
    }

    private func takeResults(of keys: [SendKey], within time: Duration, into entries: inout [Entry],
                             deadline: ContinuousClock.Instant) async {
        let results = await waiter.results(for: keys, timeout: time, untilFirst: true)
        for position in entries.indices {
            guard let key = entries[position].pendingKey, let outcome = results[key], outcome != .unconfirmed else { continue }
            entries[position].stage = stage(after: outcome, waiter.resendable(for: key), chatId: key.chatId,
                                            resends: entries[position].resends, deadline: deadline)
        }
    }

    /// What follows a result: a failure TDLib lets us send again is held until then, if that is
    /// before the deadline; anything else is final.
    private func stage(after outcome: SendOutcome, _ message: ResendableMessage?, chatId: Int64, resends: Int,
                       deadline: ContinuousClock.Instant) -> Stage {
        guard case .failed = outcome, let message, resends < Self.maxResends else { return .done(outcome) }
        let start = now()
        // The next full second, because TDLib refuses a request that comes a moment early. Compared
        // as a number first: a `Duration` cannot hold every value TDLib's JSON can.
        let seconds = message.retryAfter.rounded(.down) + 1
        guard seconds < (deadline - start) / .seconds(1) else { return .done(outcome) }
        return .held(message, chatId: chatId, since: start, until: start + .seconds(seconds), failure: outcome)
    }

    /// The held files of `group` keep their failure.
    private func giveUp(_ group: Int, in entries: inout [Entry]) {
        for position in entries.indices where entries[position].group == group {
            if case .held(_, _, _, _, let failure) = entries[position].stage { entries[position].stage = .done(failure) }
        }
    }

    private func sendAgain(_ group: Int, in entries: inout [Entry], deadline: ContinuousClock.Instant) async {
        let held = entries.indices.compactMap { position -> (position: Int, chatId: Int64, id: Int64, since: ContinuousClock.Instant, failure: SendOutcome)? in
            guard entries[position].group == group,
                  case .held(let message, let chatId, let since, _, let failure) = entries[position].stage else { return nil }
            return (position, chatId, message.messageId, since, failure)
        }.sorted { $0.id < $1.id }
        guard let chatId = held.first?.chatId else { return }
        let start = now()
        // Nil when TDLib refused the request: nothing was sent.
        let items = (try? await resend(chatId, held.map(\.id))).map { ForwardResult.read($0, count: held.count) }
        for (offset, file) in held.enumerated() {
            entries[file.position].waited += start - file.since
            entries[file.position].resends += 1
            let resends = entries[file.position].resends
            switch items?[offset] {
            case nil, .notForwarded: entries[file.position].stage = .done(file.failure)
            case .unreadable: entries[file.position].stage = .done(.unconfirmed)
            case .forwarded(let key, .pending, _): entries[file.position].stage = .waiting(key)
            case .forwarded(let key, .sent, _): entries[file.position].stage = .done(.sent(messageId: key.messageId))
            case .forwarded(let key, .failed(let code, let text), let message):
                entries[file.position].stage = stage(
                    after: .failure(code: code, message: text), message.flatMap(ResendableMessage.init),
                    chatId: key.chatId, resends: resends, deadline: deadline)
            }
        }
    }

    private func result(of entry: Entry) -> Result {
        let waited = entry.resends > 0 ? max(1, Int((entry.waited / .seconds(1)).rounded())) : nil
        switch entry.stage {
        case .waiting: return Result(outcome: .unconfirmed, waitedSeconds: waited)
        case .held(_, _, _, _, let failure): return Result(outcome: failure, waitedSeconds: waited)
        case .done(let outcome): return Result(outcome: outcome, waitedSeconds: waited)
        }
    }
}
