import Foundation
import LineLocalReader

/// LINE exposes an accessibility string, not an authoritative message ID.
/// Unknown rows remain boundaries. No accessibility text is included in diagnostics.
enum TranscriptLine: Equatable {
    case boundary, date, banner, message(BackgroundRow)

    static func isDay(_ text: String) -> Bool {
        text.range(of: #"^(?:(?:[0-9]{4}[./年-])?[0-9]{1,2}[./月-][0-9]{1,2}日?(?:\s*[（(]?(?:星期|週)[日天一二三四五六][）)]?)?|今天|昨天|前天|Today|Yesterday)\s*$"#,
                   options: .regularExpression) != nil
    }

    static func clock(_ raw: String) -> Int? {
        var text = raw.uppercased().filter { !$0.isWhitespace }
        var period: String?
        for tag in ["上午", "下午", "AM", "PM"] {
            if text.hasPrefix(tag) { period = tag; text.removeFirst(tag.count); break }
            if text.hasSuffix(tag) { period = tag; text.removeLast(tag.count); break }
        }
        let hm = text.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "：" }
        guard hm.count == 2, (1...2).contains(hm[0].count), hm[1].count == 2,
              hm.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              var hour = Int(hm[0]), hour < 24, let minute = Int(hm[1]), minute < 60 else { return nil }
        if let period {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (["下午", "PM"].contains(period) ? 12 : 0)
        }
        return hour * 60 + minute
    }

    static func parse(_ sample: PanelSample) -> Self {
        guard !sample.unavailable, let raw = sample.fields["cell_value"] else { return .boundary }
        if isDay(raw) { return .date }
        if ["以下為尚未閱讀的訊息", "以下是未讀訊息", "未讀訊息", "新訊息", "Unread messages", "New messages"]
            .contains(raw) { return .banner }
        var fields = raw.components(separatedBy: ", ")
        let receipt = fields.last?.range(of: #"^(?:已讀|未讀|Read)(?:\s*[0-9]+)?$"#,
                                         options: .regularExpression) != nil
        if receipt { fields.removeLast() }
        guard fields.count >= 2, let minute = clock(fields.removeLast()) else { return .boundary }
        let text = fields.joined(separator: ", ")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .boundary }
        return .message(BackgroundRow(text, minute: minute, commaDelimited: fields.count > 1 && !receipt))
    }

    /// A missing label is a hard boundary. Only a completely separate,
    /// contiguous run after the last missing row can establish continuity.
    static func continuousTail(_ samples: [PanelSample]) throws -> [BackgroundRow]? {
        var tail: [BackgroundRow] = []
        var desktop = false
        for sample in samples {
            switch parse(sample) {
            case .date, .banner: continue
            case .boundary: tail.removeAll(keepingCapacity: true)
            case let .message(row):
                desktop = true
                tail.append(row)
            }
        }
        guard desktop else { return nil }
        guard tail.count >= 3 else { throw ReadFailure("insufficient_overlap") }
        return tail
    }
}

struct ComparisonCounts: Encodable {
    let status = "compared"
    var verification: String?
    var verifiedMatches: Int?
    var pending: Int?
    var contiguousReferenceRows: Int?
    var blockedByMissingRows: Bool?
    var rows = 0, timed = 0, separators = 0, unknown = 0
    var aligned = 0, competing = 0, referenceEndMatches = 0, trailingKnown = 0
    var trailingUnknown = 0, consecutiveAtEnd = 0, missingReferenceEnd = 0, banners = 0
    var minuteConflicts = 0, longestRun = 0, timedBeforeEnd = 0, fullMinuteMatches = 0
    var exact = 0, suffixOnly = 0, exactInTail = 0, cleanTail = 0, clockIndependent = 0

    init(samples: [PanelSample], history: [BackgroundRow]) {
        let history = history.map(\.comparison)
        let byTime = Dictionary(grouping: history, by: \.minute)
        let texts = Set(history.map(\.text))
        let tail = history.suffix(256)
        rows = samples.count
        var window: [BackgroundRow?] = []
        for item in samples {
            switch TranscriptLine.parse(item) {
            case .boundary:
                unknown += 1
                cleanTail = 0
                window.append(nil)
            case .banner: banners += 1
            case .date: separators += 1
            case let .message(raw):
                let row = raw.comparison
                window.append(row)
                timed += 1
                cleanTail += 1
                let candidates = byTime[row.minute] ?? []
                if texts.contains(row.text) { clockIndependent += 1 }
                if candidates.contains(row) {
                    exact += 1
                    if tail.contains(row) { exactInTail += 1 }
                } else if candidates.contains(where: { $0.text.hasSuffix(" " + row.text) }) {
                    // Descriptive evidence only. Never authorizes a write.
                    suffixOnly += 1
                }
            }
        }

        // Alignment counts are diagnostic only. Isolated matches across a
        // gap never allow SyncEngine to write.
        var votes: [Int: Int] = [:]
        missingReferenceEnd = tail.count
        for (i, maybe) in window.enumerated() {
            guard let row = maybe else { continue }
            for (distance, known) in tail.reversed().enumerated() where row == known {
                votes[i + distance, default: 0] += 1
                missingReferenceEnd = min(missingReferenceEnd, distance)
                if distance == 0 {
                    referenceEndMatches += 1
                    var run = 0
                    for (a, b) in zip(window[...i].reversed(), tail.reversed()) {
                        guard a == b else { break }
                        run += 1
                    }
                    consecutiveAtEnd = max(consecutiveAtEnd, run)
                }
            }
        }
        let ranking = votes.sorted { $0.value > $1.value }
        if let first = ranking.first {
            aligned = first.value
            competing = ranking.dropFirst().first?.value ?? 0
            if aligned > competing {
                var run = 0
                for (i, value) in window.enumerated() where i <= first.key {
                    let j = history.count - 1 - first.key + i
                    guard j >= 0, let value else { run = 0; continue }
                    timedBeforeEnd += 1
                    if history[j].minute != value.minute { minuteConflicts += 1 }
                    else { fullMinuteMatches += 1 }
                    run = history[j] == value ? run + 1 : 0
                    longestRun = max(longestRun, run)
                }
                for item in window.dropFirst(first.key + 1) {
                    if item == nil { trailingUnknown += 1 } else { trailingKnown += 1 }
                }
                // Only describe the boundary if the final known message
                // is unambiguous and agrees with the strongest alignment.
                if referenceEndMatches == 1, window.indices.contains(first.key),
                   let end = window[first.key], end == history.last {
                    let prefix = window[...first.key]
                    let available = prefix.reversed().prefix(while: { $0 != nil }).count
                    contiguousReferenceRows = min(available, history.count)
                    blockedByMissingRows = trailingUnknown > 0 || (available < 3 && prefix.count > available)
                }
            }
        }
    }
}
