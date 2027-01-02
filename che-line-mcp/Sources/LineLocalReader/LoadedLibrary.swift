import CryptoKit
import Darwin
import Foundation

package struct LoadedTranscript: Sendable, Equatable {
    package let rows: [BackgroundRow]
    package let skipped: Int
    package let title: String?

    package init(_ rows: [BackgroundRow], skipped: Int = 0, title: String? = nil) {
        self.rows = rows
        self.skipped = skipped
        self.title = title
    }
}

package struct LoadedSummary: Sendable, Encodable {
    package let source = "line-background"
    package let accessPath = "background-file"
    package let coverage = "loaded_rows"
    package let completeHistory = false
    package let partial = true
    package let partialReasons: [String]
    package let status: String
    package let matched: Int
    package let added: Int
    package let messages: Int
    package let skipped: Int

    enum CodingKeys: String, CodingKey {
        case source, accessPath, status, partial, partialReasons, coverage, completeHistory
        case matched = "matched_count", added = "added_count", messages = "message_count", skipped = "skipped_count"
    }

    package init(status: String, matched: Int, added: Int, messages: Int, skipped: Int) {
        self.status = status
        self.matched = matched
        self.added = added
        self.messages = messages
        self.skipped = skipped
        var reasons = ["loaded_messages_only"]
        if status == "created" { reasons.append("no_verified_baseline") }
        if skipped > 0 { reasons.append("unparsed_rows") }
        self.partialReasons = reasons
    }
}

package struct LoadedLibrary: Sendable {
    let root: URL
    private let readZone: @Sendable () -> TimeZone
    static let journalName = ".loaded-history.json"
    /// The advertisement text in the header of LINE 26.7, which earlier
    /// builds stored as the title of every chat (#170). It names no chat.
    package static let advertisementLabel = "AD"

    package init(root: URL = ExportReader.defaultFolder,
                 zone: @autoclosure @escaping @Sendable () -> TimeZone = .mac) {
        self.root = root
        readZone = zone
    }

    private struct Entry: Codable {
        let row: BackgroundRow
        let observed: Date
        /// Where `row.minute` was read. Absent: the journal's time zone.
        var zone: String?
    }

    private struct Record: Codable {
        let id: String
        let baseRevision: String?
        var title: String?
        var entries: [Entry]
    }

    private struct Journal: Codable {
        /// 2 when a row or an export has another time zone than `zone`. Earlier readers, which know
        /// one time zone per file, refuse it.
        var schema = 1
        let zone: String
        var records = [Record]()
        /// The time zone in which an export matched LINE, so the one it was
        /// saved in, by the export's content revision. An export with a
        /// record and no value here matched in the journal's time zone.
        var exportZones: [String: String]?

        func zone(_ own: String?) throws -> TimeZone {
            guard let known = TimeZone(identifier: own ?? zone) else { throw ReadFailure("invalid_journal") }
            return known
        }
    }

    private struct State {
        /// The Mac's time zone, in which LINE displays every row now.
        let zone: TimeZone
        let raw: AccountSnapshot?
        let versions: [String: String]
        let data: Data?
        var book: Journal
        var chats: [Chat]
    }

    private func folder(create: Bool) throws -> OutputDirectory {
        if create && root.path == ExportReader.defaultFolder.path {
            let support = root.deletingLastPathComponent().deletingLastPathComponent()
            let base = try OutputDirectory(root: support, excluding: NativeProbe.storeDirectory)
            return try base.child("che-line-mcp").child("exports")
        }
        var info = stat()
        if !create && lstat(root.path, &info) != 0 && errno == ENOENT { throw ReadFailure("export_missing") }
        let folder = try OutputDirectory(root: root, excluding: NativeProbe.storeDirectory)
        try folder.confirmPrivateLocation()
        return folder
    }

    private func raw(in zone: TimeZone, _ book: Journal) throws -> (AccountSnapshot?, [String: String]) {
        var zones = [String: TimeZone]()
        for revision in book.records.compactMap(\.baseRevision) { zones[revision] = try book.zone(nil) }
        for (revision, name) in book.exportZones ?? [:] { zones[revision] = try book.zone(name) }
        do { return try ExportReader(root: root, zone: zone).indexedSnapshot(zones: zones) }
        catch let error as ReadFailure where error.reason == "export_missing" { return (nil, [:]) }
    }

    private func valid(_ row: BackgroundRow) -> Bool {
        !row.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            row.text.utf8.count <= 256 * 1024 && (0..<1440).contains(row.minute ?? -1)
    }

    /// Only additions are written. Each branch is bound to the original
    /// export's content revision, independent of other files in the library.
    private func load(_ dir: OutputDirectory) throws -> State {
        try dir.confirmPrivateLocation()
        let zone = readZone()
        let data = try dir.read(Self.journalName, maxSize: 32 * 1024 * 1024)
        var journal = Journal(zone: zone.identifier)
        if let data {
            guard let saved = try? JSONDecoder().decode(Journal.self, from: data), (1...2).contains(saved.schema),
                  TimeZone(identifier: saved.zone) != nil, saved.records.count <= 256,
                  Set(saved.records.map(\.id)).count == saved.records.count else {
                throw ReadFailure("invalid_journal")
            }
            journal = saved
        }
        let (account, versions) = try raw(in: zone, journal)
        var chats = account?.chats ?? []
        if data != nil {
            for record in journal.records {
                let index = chats.firstIndex { $0.chatID == record.id }
                let original = index.map { chats[$0] }
                if let revision = record.baseRevision {
                    guard original != nil, versions[record.id] == revision else { throw ReadFailure("source_changed") }
                } else {
                    guard original == nil, record.id.hasPrefix("loaded_"),
                          UUID(uuidString: String(record.id.dropFirst(7))) != nil else { throw ReadFailure("invalid_journal") }
                }
                guard (1...100_000).contains(record.entries.count), (record.title?.utf8.count ?? 0) <= 1024 else {
                    throw ReadFailure("invalid_journal")
                }
                var messages = original?.messages ?? []
                var previous = messages.first?.sentAt ?? .distantPast
                for (offset, item) in record.entries.enumerated() {
                    guard item.observed >= previous, valid(item.row) else { throw ReadFailure("invalid_journal") }
                    previous = item.observed
                    let displayedZone = try journal.zone(item.zone).identifier
                    messages.append(Message("\(record.id):loaded:\(offset)", at: item.observed, order: messages.count,
                                            text: item.row.text, type: "unknown", observationOnly: true,
                                            displayedMinute: item.row.minute, displayedZone: displayedZone))
                }
                let merged = Chat(record.id, title: original?.title ?? record.title, messages: messages,
                                  senderUnavailable: true)
                if let index { chats[index] = merged } else { chats.append(merged) }
            }
        }
        try dir.confirmPrivateLocation()
        return State(zone: zone, raw: account, versions: versions, data: data, book: journal, chats: chats)
    }

    package func snapshot() throws -> AccountSnapshot {
        let state = try load(folder(create: false))
        if let data = state.data, !state.book.records.isEmpty {
            let revision = (state.raw?.revision ?? "") + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return AccountSnapshot("exports", revision: revision, timeZone: state.zone,
                                   chats: state.chats, origin: .background)
        }
        guard let raw = state.raw else { throw ReadFailure("export_missing") }
        return raw
    }

    /// The stored rows of `chat`, with the times LINE displays now.
    private func known(_ chat: Chat, in state: State) throws -> [BackgroundRow] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = state.zone
        let original = try chat.messages.reversed().filter { !$0.observationOnly }.map { message in
            guard let text = message.text else { throw ReadFailure("incomplete_base") }
            let clock = calendar.dateComponents([.hour, .minute], from: message.sentAt)
            let minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
            return BackgroundRow(message.sender.displayName.map { $0 + " " + text } ?? text, minute: minute)
        }
        // The original parser knows whether a comma is a sender delimiter
        // or punctuation. Never infer that distinction from the stored text.
        let entries = state.book.records.first { $0.id == chat.chatID }?.entries ?? []
        return try original + entries.map {
            try $0.row.displayed(in: state.zone, from: state.book.zone($0.zone), observed: $0.observed)
        }
    }

    /// A newly expanded LINE list may include older rows in front of the
    /// entire stored fragment. Only an exact, unique occurrence of the full
    /// fragment allows skipping that prefix. Never import older rows as new.
    private func overlap(_ history: [BackgroundRow], _ visible: [BackgroundRow]) throws -> Overlap.Match {
        if history.count >= 3, history.count < visible.count {
            let before = history.map(\.comparison)
            let current = visible.map(\.comparison)
            let starts = (0...(visible.count - history.count)).filter { index in
                current[index..<(index + history.count)].elementsEqual(before)
            }
            guard starts.count <= 1 else { throw ReadFailure("ambiguous_overlap") }
            if let offset = starts.first, offset > 0 {
                let length = try Overlap.verified(before, Array(current.dropFirst(offset)))
                guard length == before.count else { throw ReadFailure("ambiguous_overlap") }
                return Overlap.Match(consumed: offset + length, exact: length)
            }
        }
        return try Overlap.desktop(history, visible)
    }

    /// The chat `input` continues. A chat stored under the advertisement
    /// label has no known name. When the capture has a name, the chat with
    /// that name comes first: beside it, both would overlap. A match that
    /// no name confirms has to be the only one among all chats.
    private func match(_ input: LoadedTranscript, in state: State) throws -> (Chat, Overlap.Match)? {
        let unnamed = state.chats.filter { $0.title == Self.advertisementLabel }
        let named = state.chats.filter { $0.title != Self.advertisementLabel }
        let (found, knownTitle) = try match(input, among: named, in: state)
        if let found, input.title != nil, found.0.title == input.title { return found }
        let (fragment, unnamedInput) = try match(input, among: unnamed, untitled: true, in: state)
        guard found == nil || fragment == nil else { throw ReadFailure("ambiguous_overlap") }
        if found == nil && fragment == nil && (knownTitle || unnamedInput) { throw ReadFailure("history_gap") }
        return found ?? fragment
    }

    /// The one chat of `chats` that `input` overlaps, and whether one has
    /// its title. `untitled`: their titles are not names.
    private func match(_ input: LoadedTranscript, among chats: [Chat], untitled: Bool = false,
                       in state: State) throws -> (found: (Chat, Overlap.Match)?, knownTitle: Bool) {
        var found: (Chat, Overlap.Match)?
        var conflict = false
        var knownTitle = false
        for chat in chats {
            let title = untitled ? nil : chat.title
            if let name = input.title, let existing = title, name != existing { continue }
            if input.title == title { knownTitle = true }
            guard chat.undecodable == 0 else { continue }
            do {
                let overlap = try overlap(known(chat, in: state), input.rows)
                if found != nil { conflict = true }
                found = (chat, overlap)
            } catch let error as ReadFailure {
                switch error.reason {
                case "ambiguous_overlap": conflict = true
                case "history_gap", "insufficient_overlap": continue
                default: throw error
                }
            }
        }
        guard !conflict else { throw ReadFailure("ambiguous_overlap") }
        return (found, knownTitle)
    }

    /// Serialize the read as well as the write. `validate` runs after the
    /// read and again right before the write. No AX on query paths.
    package func update(at timestamp: Date? = nil, read: () throws -> LoadedTranscript,
                        validate: () throws -> Void = {}) throws -> LoadedSummary {
        let dir = try folder(create: true)
        return try dir.withArchiveLock {
            var state = try load(dir)
            let input = try read()
            let now = timestamp ?? Date()
            try validate()
            guard (3...256).contains(input.rows.count) else { throw ReadFailure("insufficient_overlap") }
            guard input.rows.allSatisfy(valid), input.skipped >= 0, (input.title?.utf8.count ?? 0) <= 1024
            else { throw ReadFailure("unreadable_row") }
            let pair = try match(input, in: state)
            let extra = input.rows.dropFirst(pair?.1.consumed ?? 0)
            let status = extra.isEmpty ? "current" : (pair == nil ? "created" : "updated")
            let result = LoadedSummary(status: status, matched: pair?.1.exact ?? 0,
                                       added: extra.count, messages: input.rows.count, skipped: input.skipped)
            func validateBeforeWrite() throws {
                try dir.confirmPrivateLocation()
                guard readZone().identifier == state.zone.identifier,
                      try raw(in: state.zone, state.book).1 == state.versions,
                      try dir.read(Self.journalName, maxSize: 32 * 1024 * 1024) == state.data
                else { throw ReadFailure("source_changed") }
                try validate()
                try dir.confirmPrivateLocation()
            }
            // A verified capture gives its name to a fragment stored under
            // the advertisement label, also when it brings no new message.
            let naming = input.title != nil && state.book.records.contains {
                $0.id == pair?.0.chatID && $0.title == Self.advertisementLabel
            }
            let moved = state.zone.identifier == state.book.zone ? nil : state.zone.identifier
            // The first match of an export says which time zone it is in.
            let matched = pair.flatMap { state.versions[$0.0.chatID] }
            let pinning = matched.map { revision in
                state.book.exportZones?[revision] == nil && !state.book.records.contains { $0.baseRevision == revision }
            } ?? false
            guard !extra.isEmpty || naming || pinning else { try validateBeforeWrite(); return result }
            if pinning, let matched {
                // Keep the value of a file that is away: it may come back.
                var zones = state.book.exportZones ?? [:]
                if zones.count >= 4096 {
                    let present = Set(state.versions.values)
                    zones = zones.filter { present.contains($0.key) }
                }
                zones[matched] = state.zone.identifier
                state.book.exportZones = zones
                if moved != nil { state.book.schema = 2 }
            }
            if !extra.isEmpty || naming {
                if let latest = pair?.0.messages.first?.sentAt, latest > now { throw ReadFailure("clock_changed") }
                let id = pair?.0.chatID ?? "loaded_" + UUID().uuidString
                if !state.book.records.contains(where: { $0.id == id }) {
                    guard state.book.records.count < 256 else { throw ReadFailure("journal_full") }
                    state.book.records.append(Record(id: id, baseRevision: state.versions[id],
                                                     title: input.title, entries: []))
                }
                guard let index = state.book.records.firstIndex(where: { $0.id == id }),
                      state.book.records[index].entries.count + extra.count <= 100_000
                else { throw ReadFailure("journal_full") }
                if naming { state.book.records[index].title = input.title }
                state.book.records[index].entries += extra.map { Entry(row: $0, observed: now, zone: moved) }
                if moved != nil && !extra.isEmpty { state.book.schema = 2 }
            }
            let bytes = try JSONEncoder().encode(state.book)
            guard bytes.count <= 32 * 1024 * 1024 else { throw ReadFailure("journal_full") }
            try validateBeforeWrite()
            try dir.write(Self.journalName, data: bytes, replacing: state.data != nil)
            return result
        }
    }
}
