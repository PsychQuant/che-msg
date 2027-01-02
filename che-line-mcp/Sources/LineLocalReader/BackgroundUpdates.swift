import CryptoKit
import Darwin
import Foundation

package struct BackgroundRow: Codable, Equatable, Sendable {
    package let text: String
    package let minute: Int?
    private let commaDelimited: Bool?
    package init(_ text: String, minute: Int? = nil, commaDelimited: Bool = false) {
        self.text = text
        self.minute = minute
        self.commaDelimited = commaDelimited ? true : nil
    }

    // Compare the accessibility delimiter to the export's single space.
    // Keep punctuation intact in the journal and when presenting the row.
    package var comparison: Self {
        guard commaDelimited == true, let separator = text.range(of: ", ") else { return self }
        return Self(text.replacingCharacters(in: separator, with: " "), minute: minute)
    }

    /// The row as LINE displays it in `zone`, when `minute` was read in
    /// `origin`. LINE gives no date, so `observed` stands in for it. Across a
    /// clock change the time can be an hour off: the row then does not
    /// match, except where the same texts repeat exactly an hour apart.
    func displayed(in zone: TimeZone, from origin: TimeZone, observed: Date) -> Self {
        let shift = (zone.secondsFromGMT(for: observed) - origin.secondsFromGMT(for: observed)) / 60
        guard let minute, shift != 0 else { return self }
        return Self(text, minute: (minute + shift + 2880) % 1440, commaDelimited: commaDelimited == true)
    }
}

struct Overlap {
    struct Match {
        let consumed: Int
        let exact: Int
    }

    /// Desktop accessibility labels can omit the sender on the user's
    /// own messages. They must still align by position and minute. Accept
    /// the end only with a unique exact run AND an exact final record.
    static func desktop(_ history: [BackgroundRow], _ visible: [BackgroundRow]) throws -> Match {
        let h = history.map(\.comparison)
        let v = visible.map(\.comparison)
        do {
            let length = try verified(h, v)
            return Match(consumed: length, exact: length)
        } catch let error as ReadFailure where error.reason == "history_gap" {
            // Only a content-representation mismatch is investigated below.
        }
        guard let last = h.last, last.minute != nil, v.allSatisfy({ $0.minute != nil }) else {
            throw ReadFailure("history_gap")
        }
        let lengths = (3...min(h.count, v.count)).filter { n in
            v[n - 1] == last && zip(h.suffix(n), v.prefix(n)).allSatisfy { $0.minute == $1.minute }
        }
        guard let n = lengths.first else { throw ReadFailure("history_gap") }
        guard lengths.count == 1 else { throw ReadFailure("ambiguous_overlap") }
        var exact = 0
        var runStart = 0
        var best = 0..<0
        var clocks = Set<Int>()
        let start = h.count - n
        for i in 0..<n {
            if h[start + i] == v[i] {
                exact += 1
                if let minute = v[i].minute { clocks.insert(minute) }
                if i + 1 - runStart > best.count { best = runStart..<(i + 1) }
            } else {
                runStart = i + 1
            }
        }
        let anchor = v[best]
        guard exact * 2 > n, clocks.count >= 2, best.count >= 3,
              Set(anchor.map(\.text)).count >= 2, anchor.contains(where: { $0.text.utf8.count >= 12 }) else {
            throw ReadFailure("ambiguous_overlap")
        }
        func unique(_ list: [BackgroundRow], expected: Int) -> Bool {
            for i in 0...(list.count - best.count) where i != expected {
                if list[i] == anchor.first && list[i...].starts(with: anchor) { return false }
            }
            return true
        }
        guard unique(h, expected: start + best.lowerBound), unique(v, expected: best.lowerBound) else {
            throw ReadFailure("ambiguous_overlap")
        }
        return Match(consumed: n, exact: exact)
    }

    static func verified(_ history: [BackgroundRow], _ visible: [BackgroundRow]) throws -> Int {
        guard visible.count <= 256, !visible.contains(where: {
            $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            $0.text.utf8.count > 256 * 1024 || !((0..<1440).contains($0.minute ?? 0))
        }) else { throw ReadFailure("unreadable_row") }
        let maximum = min(history.count, visible.count)
        guard maximum >= 3 else { throw ReadFailure("insufficient_overlap") }

        // Match a suffix against a prefix. Deduplicating individual texts
        // or timestamps would lose genuinely repeated messages.
        func matches(_ list: [BackgroundRow], _ start: Int, _ count: Int) -> Bool {
            for i in 0..<count {
                let lhs = list[start + i], rhs = visible[i]
                guard lhs.text == rhs.text else { return false }
                if let a = lhs.minute, let b = rhs.minute, a != b { return false }
            }
            return true
        }

        let lengths = (3...maximum).filter { matches(history, history.count - $0, $0) }
        guard let count = lengths.first else { throw ReadFailure("history_gap") }
        let overlap = visible.prefix(count)
        guard lengths.count == 1, Set(overlap.map(\.text)).count >= 2,
              overlap.contains(where: { $0.text.utf8.count >= 12 }) else {
            throw ReadFailure("ambiguous_overlap")
        }
        for start in 0..<(history.count - count) where matches(history, start, count) {
            throw ReadFailure("ambiguous_overlap")
        }
        if visible.count > count {
            for start in 1...(visible.count - count) where matches(visible, start, count) {
                throw ReadFailure("ambiguous_overlap")
            }
        }
        return count
    }
}

package struct BackgroundSummary: Encodable, Equatable {
    package let status: String
    package let coverage = "loaded_rows"
    package let completeHistory = false
    package let matched: Int
    package let added: Int
    package let pending: Int
}

package struct BackgroundStore: Sendable {
    let source: ExportReader
    let support: URL
    private var boundFile: String?
    init(source: ExportReader, support: URL) {
        self.source = source
        self.support = support
    }

    package init(base: URL? = nil) {
        self.init(source: ExportReader(root: base ?? ExportReader.defaultFolder),
                  support: ExportReader.defaultFolder.deletingLastPathComponent())
    }

    /// A long-lived reader cannot silently select a replacement under
    /// the same path, even before the very first journal entry exists.
    package func pinned() throws -> Self {
        if boundFile != nil {
            try validateSelection()
            return self
        }
        var copy = self
        copy.boundFile = try source.singleFileIdentity()
        return copy
    }

    package func validateSelection() throws {
        guard let boundFile else { return }
        guard (try? source.singleFileIdentity()) == boundFile else { throw ReadFailure("source_changed") }
    }

    private struct Addition: Codable, Equatable {
        let row: BackgroundRow
        let observedAt: Date
        /// Where `row.minute` was read. Absent: the journal's time zone.
        var zone: String?
    }

    private struct Journal: Codable {
        /// 2 when an addition has its own time zone. Earlier readers, which
        /// know one time zone per file, refuse it.
        var schema: Int
        let baseRevision: String
        /// The export matched LINE in this time zone, so it was saved in it.
        let timeZone: String
        var additions: [Addition]
    }

    private struct Baseline {
        let account: AccountSnapshot
        let chat: Chat
        let name: String
    }

    private func reader(in zone: TimeZone) -> ExportReader {
        ExportReader(root: source.root, zone: zone, maxBytes: source.maxBytes)
    }

    private func baseline(in zone: TimeZone, name: String) throws -> Baseline {
        try validateSelection()
        let account = try reader(in: zone).snapshot(requireSingle: true)
        try validateSelection()
        guard let chat = account.chats.first, account.chats.count == 1,
              chat.undecodable == 0, !chat.messages.isEmpty else { throw ReadFailure("incomplete_base") }
        return Baseline(account: account, chat: chat, name: name)
    }

    private func journalName() throws -> String {
        // Identical, equally named transcripts in different host scopes
        // must never share new rows. Do not put the host path in the file.
        let key = SHA256.hash(data: Data((source.root.path + "\0" + (try source.singleChatID())).utf8))
        return key.map { String(format: "%02x", $0) }.joined() + ".json"
    }

    private struct Opened {
        /// The Mac's time zone, in which LINE displays every row now.
        let zone: TimeZone
        let data: Data?
        let base: Baseline
        let state: Journal
    }

    private func open() throws -> Opened {
        let zone = source.zone
        let name = try journalName()
        let data = try directory(create: false)?.read(name, maxSize: 32 * 1024 * 1024)
        let (base, state) = try load(data, name: name, in: zone)
        return Opened(zone: zone, data: data, base: base, state: state)
    }

    private func directory(create: Bool) throws -> OutputDirectory? {
        let folder = support.appendingPathComponent("background", isDirectory: true)
        if create {
            var initial = stat()
            if lstat(support.path, &initial) != 0, errno == ENOENT {
                let parent = try OutputDirectory(root: support.deletingLastPathComponent(),
                                                 excluding: NativeProbe.storeDirectory)
                _ = try parent.child(support.lastPathComponent)
            }
            let base = try OutputDirectory(root: support, excluding: NativeProbe.storeDirectory)
            _ = try base.child("background")
        }
        var info = stat()
        if lstat(folder.path, &info) != 0 {
            if errno == ENOENT && !create { return nil }
            throw ReadFailure("unsafe_output")
        }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0 else {
            throw ReadFailure("unsafe_output")
        }
        return try OutputDirectory(root: folder, excluding: source.root)
    }

    /// The journal, and the export read in the time zone it was saved in.
    /// That zone has to be known first: another one may skip its times.
    private func load(_ data: Data?, name: String, in zone: TimeZone) throws -> (Baseline, Journal) {
        guard let data else {
            let base = try baseline(in: zone, name: name)
            return (base, Journal(schema: 1, baseRevision: base.account.revision,
                                  timeZone: zone.identifier, additions: []))
        }
        guard let state = try? JSONDecoder().decode(Journal.self, from: data),
              (1...2).contains(state.schema), state.additions.count <= 100_000,
              let origin = TimeZone(identifier: state.timeZone),
              state.additions.allSatisfy({ $0.zone.map { TimeZone(identifier: $0) != nil } ?? true })
        else { throw ReadFailure("invalid_journal") }
        let base = try baseline(in: origin, name: name)
        guard state.baseRevision == base.account.revision else { throw ReadFailure("source_changed") }
        var previous = base.chat.messages.first!.sentAt
        for entry in state.additions {
            guard entry.observedAt >= previous, !entry.row.text.isEmpty, entry.row.text.utf8.count <= 256 * 1024,
                  (0..<1440).contains(entry.row.minute ?? 0) else { throw ReadFailure("invalid_journal") }
            previous = entry.observedAt
        }
        return (base, state)
    }

    /// The export and the additions, with the times LINE displays in `zone`.
    private func known(_ base: Baseline, _ state: Journal, in zone: TimeZone) throws -> [BackgroundRow] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var rows = try base.chat.messages.reversed().map { message -> BackgroundRow in
            guard let body = message.text else { throw ReadFailure("incomplete_base") }
            let clock = calendar.dateComponents([.hour, .minute], from: message.sentAt)
            let text = message.sender.displayName.map { $0 + " " + body } ?? body
            return BackgroundRow(text, minute: (clock.hour ?? 0) * 60 + (clock.minute ?? 0))
        }
        rows.append(contentsOf: try state.additions.map { entry in
            guard let origin = TimeZone(identifier: entry.zone ?? state.timeZone) else { throw ReadFailure("invalid_journal") }
            return entry.row.displayed(in: zone, from: origin, observed: entry.observedAt)
        })
        return rows
    }

    package func referenceRows() throws -> [BackgroundRow] {
        let opened = try open()
        return try known(opened.base, opened.state, in: opened.zone)
    }

    package func update(_ visible: [BackgroundRow], at date: Date = Date(), commit: Bool,
                        validate: () throws -> Void = {}) throws -> BackgroundSummary {
        try update(choices: [visible], at: date, commit: commit, validate: validate)
    }

    package func update(choices: [[BackgroundRow]], desktop: Bool = false,
                        at date: Date = Date(), commit: Bool,
                        validate: () throws -> Void) throws -> BackgroundSummary {
        let opened = try open()
        let (zone, data, base) = (opened.zone, opened.data, opened.base)
        var state = opened.state
        let history = try known(base, state, in: zone)
        var matches: [([BackgroundRow], Overlap.Match)] = []
        var rejection = ReadFailure("text_unavailable")
        for view in choices {
            do {
                let count: Overlap.Match
                if desktop {
                    count = try Overlap.desktop(history, view)
                } else {
                    let length = try Overlap.verified(history, view)
                    count = Overlap.Match(consumed: length, exact: length)
                }
                if !matches.contains(where: { $0.0 == view }) { matches.append((view, count)) }
            } catch let failure as ReadFailure { rejection = failure }
        }
        guard let (visible, match) = matches.first else { throw rejection }
        guard matches.count == 1 else { throw ReadFailure("ambiguous_overlap") }
        let extra = visible.dropFirst(match.consumed)
        func confirmRead() throws {
            try validate()
            try validateSelection()
            guard zone.identifier == source.zone.identifier,
                  try directory(create: false)?.read(base.name, maxSize: 32 * 1024 * 1024) == data else {
                throw ReadFailure("source_changed")
            }
        }
        // The first match also says which time zone the export is in, when
        // a time took part in it.
        let pinning = data == nil && commit && visible.prefix(match.consumed).contains { $0.minute != nil }
        if extra.isEmpty && !pinning {
            try confirmRead()
            return BackgroundSummary(status: "current", matched: match.exact, added: 0, pending: 0)
        }
        guard state.additions.count + extra.count <= 100_000 else { throw ReadFailure("journal_full") }
        let latest = state.additions.last?.observedAt ?? base.chat.messages.first!.sentAt
        guard extra.isEmpty || date >= latest else { throw ReadFailure("clock_changed") }
        let moved = zone.identifier == state.timeZone ? nil : zone.identifier
        state.additions += extra.map { Addition(row: $0, observedAt: date, zone: moved) }
        if moved != nil { state.schema = 2 }
        let encoded = try JSONEncoder().encode(state)
        guard encoded.count <= 32 * 1024 * 1024 else { throw ReadFailure("journal_full") }
        if !commit {
            // Run the same size, clock, and schema checks as a real update.
            // Never create a directory, lock, temporary file or journal here.
            let decoded = try load(encoded, name: base.name, in: zone).1
            guard decoded.additions == state.additions else { throw ReadFailure("invalid_journal") }
            try confirmRead()
            return BackgroundSummary(status: "matched", matched: match.exact, added: 0, pending: extra.count)
        }
        guard let folder = try directory(create: true) else { throw ReadFailure("unsafe_output") }
        try folder.withArchiveLock {
            guard try folder.read(base.name, maxSize: 32 * 1024 * 1024) == data,
                  zone.identifier == source.zone.identifier,
                  try reader(in: base.account.timeZone ?? zone).snapshot(requireSingle: true).revision == state.baseRevision else {
                throw ReadFailure("source_changed")
            }
            // Final stability check after parsing, before a single atomic write.
            try validate()
            try validateSelection()
            try folder.write(base.name, data: encoded, replacing: data != nil)
        }
        return BackgroundSummary(status: extra.isEmpty ? "current" : "updated", matched: match.exact, added: extra.count, pending: 0)
    }

    package func snapshot() throws -> AccountSnapshot {
        let opened = try open()
        let (zone, data, base, state) = (opened.zone, opened.data, opened.base, opened.state)
        let count = base.chat.messages.count
        let extra = state.additions.enumerated().map { index, entry in
            Message("\(base.chat.chatID):observed:\(index)", at: entry.observedAt,
                    order: count + index, text: entry.row.text, type: "unknown",
                    observationOnly: true, displayedMinute: entry.row.minute,
                    displayedZone: entry.zone ?? state.timeZone)
        }
        let chat = Chat(base.chat.chatID, title: base.chat.title, type: base.chat.type,
                        messages: base.chat.messages + extra, senderUnavailable: base.chat.senderUnavailable)
        let suffix = SHA256.hash(data: data ?? Data()).map { String(format: "%02x", $0) }.joined()
        return AccountSnapshot("background", revision: base.account.revision + suffix,
                               timeZone: zone, chats: [chat], origin: .background)
    }
}
