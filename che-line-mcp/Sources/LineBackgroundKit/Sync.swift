import Foundation
import LineLocalReader

struct SyncEngine {
    let store: BackgroundStore

    /// Apply the same interpretation to a whole column. Only candidates
    /// matching the original conversation may reach the private journal.
    static func candidates(_ samples: [PanelSample]) throws -> [[BackgroundRow]] {
        guard !samples.isEmpty else { throw ReadFailure("empty_view") }
        guard !samples.contains(where: { $0.unavailable }) else { throw ReadFailure("unsupported_row") }
        var choices: [[BackgroundRow]] = []
        for key in PassiveLINE.knownFields.sorted() {
            let values = samples.compactMap { $0.fields[key] }
            guard values.count == samples.count, !values.contains(where: { $0.isEmpty }) else { continue }
            let timed = values.compactMap(timedRow)
            let rows: [BackgroundRow]
            if timed.count == values.count { rows = timed }
            else if timed.isEmpty { rows = values.map { BackgroundRow($0) } }
            else { continue }
            if !choices.contains(rows) { choices.append(rows) }
        }
        guard !choices.isEmpty else { throw ReadFailure("text_unavailable") }
        return choices
    }

    private static func timedRow(_ text: String) -> BackgroundRow? {
        let prefix = Array(text.utf8.prefix(6))
        guard prefix.count == 6, prefix[2] == 58, [32, 9].contains(prefix[5]),
              [0, 1, 3, 4].allSatisfy({ (48...57).contains(prefix[$0]) }) else { return nil }
        let h = Int(prefix[0] - 48) * 10 + Int(prefix[1] - 48)
        let m = Int(prefix[3] - 48) * 10 + Int(prefix[4] - 48)
        guard h < 24, m < 60 else { return nil }
        var remainder = String(decoding: text.utf8.dropFirst(6), as: UTF8.self)
        if prefix[5] == 9, let split = remainder.firstIndex(of: "\t") {
            remainder.replaceSubrange(split...split, with: " ")
        }
        return BackgroundRow(remainder, minute: h * 60 + m)
    }

    func poll(commit: Bool, read: () throws -> [PanelSample]) throws -> BackgroundSummary {
        try store.validateSelection()
        return try poll(sample: read(), commit: commit, read: read)
    }

    func poll(sample: [PanelSample], commit: Bool, read: () throws -> [PanelSample]) throws -> BackgroundSummary {
        let tail = try TranscriptLine.continuousTail(sample)
        let choices = try tail.map { [$0] } ?? Self.candidates(sample)
        return try store.update(choices: choices, desktop: tail != nil, commit: commit) {
            guard try read() == sample else { throw ReadFailure("view_changed") }
        }
    }
}

struct Watch {
    let engine: SyncEngine
    private var last: [PanelSample]?

    init(engine: SyncEngine) { self.engine = engine }

    mutating func poll(frontmost: Bool?, read: () throws -> [PanelSample]) throws -> BackgroundSummary? {
        guard let frontmost else { throw ReadFailure("line_not_identified") }
        guard !frontmost else { last = nil; return nil }
        try engine.store.validateSelection()
        let rows = try read()
        guard rows != last else { return nil }
        let report = try engine.poll(sample: rows, commit: true, read: read)
        last = rows
        return report
    }
}
