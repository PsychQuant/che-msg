import Foundation

/// The requests of one call and the send results of its files, with what Telegram's rate limit held
/// back sent again after the wait TDLib gives (PsychQuant/che-msg#181, #205).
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
        /// Nil when TDLib's answer does not tell whether it created the message.
        let state: SendState?
        let resendable: ResendableMessage?
        /// When TDLib returned the message, for one it returned already failed.
        var createdAt: ContinuousClock.Instant?
        /// The waits of the request that created the message, and how often it was made again.
        var waited: Duration = .zero
        var resends = 0
    }

    /// One message of TDLib's answer to a request that creates a group.
    struct Created {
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
    var sleep: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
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
        /// Failed for good, or accepted by TDLib with an answer that could not be read.
        var keepsAlbumBack: Bool {
            switch stage {
            case .done(.failed), .done(.unconfirmed): return true
            default: return false
            }
        }
        var heldUntil: ContinuousClock.Instant? { if case .held(_, _, _, let until, _) = stage { return until } else { return nil } }
    }

    /// Sends `groups` in order, one request each by `create`, and settles the files. `timeout` starts
    /// with the first request and covers every wait. Sending stops at a group without an answer and
    /// when the call is cancelled: the groups after it are not sent.
    func send(_ groups: [SendGroup], timeout: Duration, create: (SendGroup) async throws -> [Created]) async -> [Int: Result] {
        let deadline = now() + timeout
        var files: [File] = []
        var stopped: [Int: Result] = [:]
        for (position, group) in groups.enumerated() {
            let request = await request(group, deadline: deadline, create: create)
            guard let created = request.created else {
                stopped = SendReport.stopped(at: groups[position...], request.outcome).mapValues { Result(outcome: $0) }
                let waited = Self.waitedSeconds(request.waited, resends: request.resends)
                for file in group.files { stopped[file.index]?.waitedSeconds = waited }
                break
            }
            for (offset, file) in group.files.enumerated() {
                let message = offset < created.count ? created[offset] : nil
                files.append(File(index: file.index, group: position, key: message?.key ?? SendKey(chatId: 0, messageId: 0),
                                  state: message?.state, resendable: message?.resendable, createdAt: now(),
                                  waited: request.waited, resends: request.resends))
            }
        }
        return await settle(files, timeout: deadline - now()).merging(stopped) { $1 }
    }

    /// What became of the request for one group: the messages TDLib created, or the outcome of its files.
    private struct Request {
        var created: [Created]?
        var outcome: SendOutcome
        var waited: Duration = .zero
        var resends = 0
    }

    /// Makes the request for `group`, and makes it again while the rate limit refuses it, by the rules
    /// for a failed message. Without TDLib's refusal the files may have been sent.
    private func request(_ group: SendGroup, deadline: ContinuousClock.Instant,
                         create: (SendGroup) async throws -> [Created]) async -> Request {
        var request = Request(outcome: .failed(code: 0, message: SendReport.cancelledMessage))
        while !Task.isCancelled {
            do {
                request.created = try await create(group)
                return request
            } catch {
                guard let refusal = TDLibClient.refusal(error) else {
                    request.outcome = .unconfirmed
                    return request
                }
                request.outcome = .failure(code: refusal.code, message: refusal.message)
                let start = now()
                guard request.resends < Self.maxResends, let seconds = refusal.retryAfter,
                      let until = Self.end(ofWait: seconds, from: start, before: deadline) else { return request }
                await sleep(until - start)
                guard !Task.isCancelled, now() < deadline else { return request }
                request.waited += now() - start
                request.resends += 1
            }
        }
        return request
    }

    /// The result of each file by its index, all within `timeout`.
    func settle(_ files: [File], timeout: Duration) async -> [Int: Result] {
        let deadline = now() + timeout
        var entries = files.map { file in
            var entry = Entry(index: file.index, group: file.group, stage: .waiting(file.key),
                              waited: file.waited, resends: file.resends)
            switch file.state {
            case .sent: entry.stage = .done(.sent(messageId: file.key.messageId))
            case .failed(let code, let text):
                entry.stage = stage(after: .failure(code: code, message: text), file.resendable, chatId: file.key.chatId,
                                    resends: file.resends, since: file.createdAt ?? now(), deadline: deadline)
            case nil: entry.stage = .done(.unconfirmed)
            case .pending: break
            }
            return entry
        }
        while true {
            // Before the wait below, which ends at once in a cancelled call.
            if Task.isCancelled { giveUpAll(in: &entries) }
            keepAlbumsWhole(&entries)
            let keys = entries.compactMap(\.pendingKey)
            let due = dueTimes(entries)
            guard !keys.isEmpty || !due.isEmpty else { break }
            let left = min(due.values.min() ?? deadline, deadline) - now()
            if keys.isEmpty {
                if left > .zero { await sleep(left) }
            } else {
                _ = await waiter.results(for: keys, timeout: max(left, .zero), untilFirst: true)
            }
            // Looked up again for each request: a result that came during the last one can make a
            // group wait longer, and the later groups with it.
            takeResults(into: &entries, deadline: deadline)
            while !Task.isCancelled, now() < deadline,
                  let next = dueTimes(entries).filter({ $0.value <= now() }).keys.min() {
                await sendAgain(next, in: &entries, deadline: deadline)
                takeResults(into: &entries, deadline: deadline)
            }
            guard now() < deadline else { break }
        }
        // One that was recorded in time while the others were read.
        takeResults(into: &entries, deadline: deadline)
        return Dictionary(uniqueKeysWithValues: entries.map { ($0.index, result(of: $0)) })
    }

    /// When each group with held files can be sent again: TDLib refuses the whole request while
    /// the wait of one message is not over, and a group does not overtake an earlier one that waits.
    /// An album in which a file has no result yet cannot be sent again: TDLib can still fail that
    /// file for good. Neither it nor a later group has a time then.
    private func dueTimes(_ entries: [Entry]) -> [Int: ContinuousClock.Instant] {
        var due: [Int: ContinuousClock.Instant] = [:]
        var latest: ContinuousClock.Instant?
        for (group, files) in Dictionary(grouping: entries, by: \.group).sorted(by: { $0.key < $1.key }) {
            guard let own = files.compactMap(\.heldUntil).max() else { continue }
            guard files.allSatisfy({ $0.pendingKey == nil }) else { break }
            latest = max(latest ?? own, own)
            due[group] = latest
        }
        return due
    }

    /// Sends nothing of an album again once one of its files has failed for good or has an unknown
    /// result. When the upload of
    /// one file is limited, TDLib fails the others with "Group send failed", which it does not send
    /// again: the limited file alone would leave the album, and the caption, behind.
    private func keepAlbumsWhole(_ entries: inout [Entry]) {
        for group in Set(entries.filter(\.keepsAlbumBack).map(\.group)) { giveUp(group, in: &entries) }
    }

    /// Takes the results recorded by the deadline; a later one changes nothing (#142).
    private func takeResults(into entries: inout [Entry], deadline: ContinuousClock.Instant) {
        for position in entries.indices {
            guard let key = entries[position].pendingKey, let result = waiter.recorded(for: key), result.at <= deadline else { continue }
            entries[position].stage = stage(after: result.outcome, result.resendable, chatId: key.chatId,
                                            resends: entries[position].resends, since: result.at, deadline: deadline)
        }
        keepAlbumsWhole(&entries)
    }

    /// What follows a result that came at `start`: a failure TDLib lets us send again is held until
    /// its wait is over, if that is before the deadline; anything else is final.
    private func stage(after outcome: SendOutcome, _ message: ResendableMessage?, chatId: Int64, resends: Int,
                       since start: ContinuousClock.Instant, deadline: ContinuousClock.Instant) -> Stage {
        guard case .failed = outcome, let message, resends < Self.maxResends,
              let until = Self.end(ofWait: message.retryAfter, from: start, before: deadline) else { return .done(outcome) }
        return .held(message, chatId: chatId, since: start, until: until, failure: outcome)
    }

    /// When a wait of `seconds` that began at `start` is over, or nil when that is not before `deadline`.
    private static func end(ofWait seconds: Double, from start: ContinuousClock.Instant,
                            before deadline: ContinuousClock.Instant) -> ContinuousClock.Instant? {
        // The next full second, because TDLib refuses a request that comes a moment early. Compared
        // as a number first: a `Duration` cannot hold every value TDLib's JSON can.
        let seconds = seconds.rounded(.down) + 1
        return seconds < (deadline - start) / .seconds(1) ? start + .seconds(seconds) : nil
    }

    /// The held files of `group` keep their failure.
    private func giveUp(_ group: Int, in entries: inout [Entry]) {
        for position in entries.indices where entries[position].group == group {
            if case .held(_, _, _, _, let failure) = entries[position].stage { entries[position].stage = .done(failure) }
        }
    }

    private func giveUpAll(in entries: inout [Entry]) {
        for group in Set(entries.map(\.group)) { giveUp(group, in: &entries) }
    }

    private func sendAgain(_ group: Int, in entries: inout [Entry], deadline: ContinuousClock.Instant) async {
        let held = entries.indices.compactMap { position -> (position: Int, chatId: Int64, id: Int64, since: ContinuousClock.Instant, failure: SendOutcome)? in
            guard entries[position].group == group,
                  case .held(let message, let chatId, let since, _, let failure) = entries[position].stage else { return nil }
            return (position, chatId, message.messageId, since, failure)
        }.sorted { $0.id < $1.id }
        guard let chatId = held.first?.chatId else { return }
        let start = now()
        guard start < deadline, !Task.isCancelled else { return }   // the files keep their failure
        // Nil when TDLib refused the request: nothing was sent. Any other error tells nothing about it.
        var items: [ForwardResult.Item]?
        var refusal: TDLibClient.Refusal?
        do {
            items = ForwardResult.read(try await resend(chatId, held.map(\.id)), count: held.count)
        } catch {
            refusal = TDLibClient.refusal(error)
            if refusal == nil { items = held.map { _ in .unreadable } }
        }
        for (offset, file) in held.enumerated() {
            entries[file.position].waited += start - file.since
            entries[file.position].resends += 1
            let resends = entries[file.position].resends
            switch items?[offset] {
            case nil where refusal?.retryAfter != nil:   // the message can still be sent again, later
                entries[file.position].stage = stage(
                    after: .failure(code: refusal?.code ?? 0, message: refusal?.message ?? ""),
                    ResendableMessage(messageId: file.id, canRetry: true, retryAfter: refusal?.retryAfter),
                    chatId: chatId, resends: resends, since: now(), deadline: deadline)
            case nil, .notForwarded: entries[file.position].stage = .done(file.failure)
            case .unreadable: entries[file.position].stage = .done(.unconfirmed)
            case .forwarded(let key, .pending, _): entries[file.position].stage = .waiting(key)
            case .forwarded(let key, .sent, _): entries[file.position].stage = .done(.sent(messageId: key.messageId))
            case .forwarded(let key, .failed(let code, let text), let message):
                entries[file.position].stage = stage(
                    after: .failure(code: code, message: text), message.flatMap(ResendableMessage.init),
                    chatId: key.chatId, resends: resends, since: now(), deadline: deadline)
            }
        }
    }

    private static func waitedSeconds(_ waited: Duration, resends: Int) -> Int? {
        resends > 0 ? max(1, Int((waited / .seconds(1)).rounded())) : nil
    }

    private func result(of entry: Entry) -> Result {
        let waited = Self.waitedSeconds(entry.waited, resends: entry.resends)
        switch entry.stage {
        case .waiting: return Result(outcome: .unconfirmed, waitedSeconds: waited)
        case .held(_, _, _, _, let failure): return Result(outcome: failure, waitedSeconds: waited)
        case .done(let outcome): return Result(outcome: outcome, waitedSeconds: waited)
        }
    }
}
