import ApplicationServices
import Foundation
import LineLocalReader

final class PaneIdentity {
    private var first: CFTypeRef?

    func verify(_ current: CFTypeRef) throws {
        if let first {
            guard CFEqual(first, current) else { throw ReadFailure("view_changed") }
        } else { first = current }
    }
}

struct MessagePane {
    static func acceptsLeaf(role: String, childCount: Int) -> Bool {
        [kAXCellRole, kAXStaticTextRole].contains(role) && childCount == 0
    }

    // A contact list can sit next to a search field. Only the list sharing
    // its own split group with the chat editor qualifies. No editor values.
    static func locate(_ nodes: [Outline]) throws -> [Int] {
        guard !nodes.contains(where: { $0.role == "AXSheet" || $0.role == "AXMenu" ||
            ($0.path.count == 1 && $0.role != "AXWindow") }) else { throw ReadFailure("panel_open") }
        var candidates: [[Int]] = []
        for group in nodes where group.role == "AXSplitGroup" {
            let siblings = nodes.filter { $0.path.dropLast().elementsEqual(group.path) }
            guard siblings.filter({ $0.role == "AXTextArea" }).count == 1 else { continue }
            candidates += siblings.filter { $0.role == "AXList" }.map(\.path)
        }
        guard let value = candidates.first else { throw ReadFailure("pane_missing") }
        guard candidates.count == 1 else { throw ReadFailure("pane_ambiguous") }
        return value
    }
}

struct PanelSample: Equatable {
    // Fixed column names only, never used as a loggable/encodable value.
    let fields: [String: String]
    var unavailable = false
}

struct PanelProfile: Encodable {
    var status = "visible_rows"
    let rows: Int
    var unsupported = 0
    var empty = 0
    var populated: [String: Int] = [:]
    var withTime: [String: Int] = [:]
    var withDate: [String: Int] = [:]
    var multiline: [String: Int] = [:]
    var withComma: [String: Int] = [:]
    var withTab: [String: Int] = [:]
    var withSpaces: [String: Int] = [:]
    var layouts: [String: Int] = [:]

    init(_ samples: [PanelSample]) {
        rows = samples.count
        for sample in samples {
            if sample.unavailable { unsupported += 1; continue }
            let values = ["cell_value", "cell_title", "cell_description", "row_value", "row_title", "row_description"]
                .compactMap { sample.fields[$0] }.filter { !$0.isEmpty }
            if let representative = values.first { classify(representative) } else { empty += 1 }
            for (key, text) in sample.fields where !text.isEmpty {
                guard PassiveLINE.knownFields.contains(key) else { continue }
                populated[key, default: 0] += 1
                if text.range(of: #"[0-9]{1,2}[:：][0-9]{2}"#, options: .regularExpression) != nil {
                    withTime[key, default: 0] += 1
                }
                if text.range(of: #"[0-9]{1,2}[/月.-][0-9]{1,2}"#, options: .regularExpression) != nil {
                    withDate[key, default: 0] += 1
                }
                if text.contains("\n") { multiline[key, default: 0] += 1 }
                if text.contains(",") || text.contains("，") { withComma[key, default: 0] += 1 }
                if text.contains("\t") { withTab[key, default: 0] += 1 }
                if text.contains(" ") { withSpaces[key, default: 0] += 1 }
            }
        }
        if populated.isEmpty { status = "text_unavailable" }
    }

    // Aggregate only fixed structural categories. No variable label, date,
    // sender, body or per-row signature is sent to diagnostic output.
    private mutating func classify(_ text: String) {
        func has(_ value: String, _ pattern: String) -> Bool {
            value.range(of: pattern, options: .regularExpression) != nil
        }
        let clock = #"[0-9]{1,2}[:：][0-9]{2}"#
        guard has(text, clock) else {
            let isDate = TranscriptLine.isDay(text)
            layouts[isDate ? "date_separator" : "untimed", default: 0] += 1
            return
        }
        if text.contains(", ") { layouts["comma_space", default: 0] += 1 }
        if text.contains("，") { layouts["wide_comma", default: 0] += 1 }
        let fields = text.components(separatedBy: CharacterSet(charactersIn: ",，"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        layouts["fields_\(min(fields.count, 5))", default: 0] += 1
        guard let index = fields.lastIndex(where: { has($0, clock) }) else { return }
        let part = fields[index]
        if index == 0 { layouts["clock_first", default: 0] += 1 }
        if index == fields.count - 1 { layouts["clock_last", default: 0] += 1 }
        else if index > 0 { layouts["clock_inside", default: 0] += 1 }
        if has(part, "^" + clock + "$") { layouts["clock_only", default: 0] += 1 }
        if has(part, #"(?:上午|下午|AM|PM)"#) { layouts["period", default: 0] += 1 }
        if fields.contains(where: { has($0, #"^(?:已讀|未讀|Read)(?:\s*[0-9]+)?$"#) }) {
            layouts["receipt_field", default: 0] += 1
        }
    }
}

extension PassiveLINE {
    private static let columns = [("title", kAXTitleAttribute), ("value", kAXValueAttribute),
                                  ("description", kAXDescriptionAttribute)]
    static let knownFields = Set(["row", "cell"].flatMap { kind in columns.map { kind + "_" + $0.0 } })

    private func requireBackground() throws {
        guard frontmost == false, LineClientIdentity.isLine(pid) else { throw ReadFailure("line_not_background") }
    }

    private func list() throws -> AXUIElement {
        try requireBackground()
        let outline = inspect()
        guard outline.windows <= 3, outline.nodes.count < 384,
              outline.frontmostBefore == false, outline.frontmostAfter == false else {
            throw ReadFailure("pane_ambiguous")
        }
        let path = try MessagePane.locate(outline.nodes)
        let roots = windows
        guard let first = path.first, roots.indices.contains(first) else { throw ReadFailure("view_changed") }
        var current = roots[first]
        for part in path.dropFirst().dropLast() {
            guard let next = ReadAX.children(current, start: part, count: 1).first else {
                throw ReadFailure("view_changed")
            }
            current = next
        }
        // The view may have been rebuilt between inspection and resolution.
        // Verify the editor/list relationship again before any row values.
        guard ReadAX.role(current) == kAXSplitGroupRole, let index = path.last else {
            throw ReadFailure("view_changed")
        }
        let siblings = ReadAX.children(current, count: ReadAX.count(current))
        guard siblings.indices.contains(index), ReadAX.role(siblings[index]) == kAXListRole,
              siblings.filter({ ReadAX.role($0) == kAXListRole }).count == 1,
              siblings.filter({ ReadAX.role($0) == kAXTextAreaRole }).count == 1
        else { throw ReadFailure("view_changed") }
        let list = siblings[index]
        try identity.verify(list)
        return list
    }

    fileprivate func snapshot(_ list: AXUIElement) throws -> [PanelSample] {
        try requireBackground()
        let n = ReadAX.count(list)
        guard n > 0 else { throw ReadFailure("empty_view") }
        let count = min(n, 256)
        let elements = ReadAX.children(list, start: n - count, count: count)
        guard elements.count == count else { throw ReadFailure("view_changed") }
        var result: [PanelSample] = []
        var bytes = 0
        for row in elements {
            if ReadAX.role(row) == kAXColumnRole { continue }
            guard ReadAX.role(row) == kAXRowRole, ReadAX.count(row) == 1,
                  let cell = ReadAX.children(row, count: 1).first,
                  MessagePane.acceptsLeaf(role: ReadAX.role(cell), childCount: ReadAX.count(cell)) else {
                // Do not read any unknown control. Keep a barrier at this
                // position so a partial profile cannot become a valid update.
                result.append(PanelSample(fields: [:], unavailable: true))
                continue
            }
            var fields: [String: String] = [:]
            for (kind, e) in [("row", row), ("cell", cell)] {
                var owner: pid_t = 0
                guard AXUIElementGetPid(e, &owner) == .success, owner == pid else { throw ReadFailure("view_changed") }
                for (label, key) in Self.columns {
                    let value = ReadAX.read(e, key)
                    guard let text = (value as? String) ?? (value as? NSAttributedString)?.string,
                          !text.isEmpty else { continue }
                    bytes += text.utf8.count
                    guard bytes <= 4 * 1024 * 1024 else { throw ReadFailure("view_too_large") }
                    fields[kind + "_" + label] = text
                }
            }
            result.append(PanelSample(fields: fields))
        }
        guard !result.isEmpty else { throw ReadFailure("empty_view") }
        return result
    }

    func stableRows() throws -> [PanelSample] {
        let firstList = try list()
        let first = try snapshot(firstList)
        let secondList = try list()
        guard CFEqual(firstList, secondList), first == (try snapshot(secondList)) else {
            throw ReadFailure("view_changed")
        }
        try requireBackground()
        return first
    }
}

package enum LoadedPane {
    static func decode(_ samples: [PanelSample], title: String?) throws -> LoadedTranscript {
        let usable: [BackgroundRow]
        if let tail = try TranscriptLine.continuousTail(samples) {
            usable = tail
        } else {
            let options = try SyncEngine.candidates(samples).filter { $0.allSatisfy { $0.minute != nil } }
            guard options.count == 1, let exact = options.first else { throw ReadFailure("text_unavailable") }
            usable = exact
        }
        guard usable.count >= 3 else { throw ReadFailure("insufficient_overlap") }
        let records = samples.filter { sample in
            switch TranscriptLine.parse(sample) {
            case .date, .banner: return false
            default: return true
            }
        }
        return LoadedTranscript(usable, skipped: max(0, records.count - usable.count), title: title)
    }

    /// Read only the list resolved inside the requested window, even when
    /// several independent LINE windows are open. The caller checks the
    /// selected header, process and foreground before each sample.
    package static func read(pid: pid_t, title: String?,
                             resolve: () throws -> AXUIElement) throws -> LoadedTranscript {
        let client = try PassiveLINE()
        guard client.pid == pid else { throw ReadFailure("view_changed") }
        func validated() throws -> AXUIElement {
            let list = try resolve()
            var owner: pid_t = 0
            guard AXUIElementGetPid(list, &owner) == .success, owner == pid,
                  ReadAX.role(list) == kAXListRole else { throw ReadFailure("view_changed") }
            return list
        }
        let first = try validated()
        let rows = try client.snapshot(first)
        Thread.sleep(forTimeInterval: 0.2)
        let next = try validated()
        guard CFEqual(first, next), try client.snapshot(next) == rows,
              CFEqual(first, try validated()) else { throw ReadFailure("view_changed") }
        return try decode(rows, title: title)
    }
}
