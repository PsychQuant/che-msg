import CryptoKit
import Foundation

package enum OutputRequest: Sendable {
    case dump(path: String, since: String? = nil, until: String? = nil, maxMessages: Int = 5000)
    case archive(directory: String)
    case media(directory: String, messageID: String)
}

package struct OutputReport: Sendable, Encodable {
    let accessPath = "path0"
    let source = "local-cache"
    let bookmarkSafe = false
    var complete = true
    var path: String?
    var messageCount = 0
    var newMessages = 0
    var files: [String] = []
    var pendingMedia = 0
    var size: Int?
    var messageID: String?
    var type: String?
    var dateRange: [String: Date]?
}

package struct LocalOutput: Sendable {
    let root: URL
    let sourceRoot: URL

    package init(root: URL, sourceRoot: URL) {
        self.root = root
        self.sourceRoot = sourceRoot
    }

    package func write(_ request: OutputRequest, account: AccountSnapshot, chatID: String) throws -> OutputReport {
        let chat = try account.chat(chatID)
        let output = try OutputDirectory(root: root, excluding: sourceRoot)
        switch request {
        case let .dump(path, since, until, maxMessages):
            let prefix = output.path + "/"
            guard path.hasPrefix(prefix), path.hasSuffix(".md"),
                  !path.dropFirst(prefix.count).contains("/") else { throw ReadFailure("unsafe_output") }
            let name = String(path.dropFirst(prefix.count))
            guard (1...10_000).contains(maxMessages) else { throw ReadFailure("invalid_arguments") }
            let bounds = try CalendarBounds(since, until, timeZone: account.timeZone)
            let format = try ArchiveFormat(account: account, chat: chat)
            let rows = chat.messages.filter { bounds.includes($0.sentAt) }
            let page = rows.prefix(maxMessages)
            var report = OutputReport()
            report.complete = rows.count == page.count && chat.undecodable == 0 && !page.contains(where: \.bodyMissing)
            report.messageCount = page.count
            if let first = page.last, let last = page.first {
                report.dateRange = ["first": first.sentAt, "last": last.sentAt]
            }
            var body = "# " + format.label(chat.title ?? "LINE") + "\n\n"
            body += "來源為本機快取，遠端同步狀態未知。時區為 \(format.zone)。\n\n"
            if !report.complete { body += "本次匯出有缺漏或已達指定上限。\n\n" }
            var day = ""
            for message in page.reversed() {
                let nextDay = format.day.string(from: message.sentAt)
                if day != nextDay {
                    day = nextDay
                    body += "## " + day + "\n\n"
                }
                body += format.render(message) + "\n\n"
            }
            try output.write(name, data: Data(body.utf8))
            report.path = path
            return report

        case let .media(directory, messageID):
            guard directory == output.path else { throw ReadFailure("unsafe_output") }
            guard let message = chat.messages.first(where: { $0.messageID == messageID }) else {
                throw ReadFailure("message_not_found")
            }
            let blob = try bytes(message)
            let dest = try folder(output, account: account, chat: chat)
            return try dest.withArchiveLock {
                var report = OutputReport()
                report.path = try save(blob, message: message, in: dest)
                report.size = blob.count
                report.messageID = message.messageID
                report.type = message.type
                return report
            }

        case let .archive(directory):
            guard directory == output.path else { throw ReadFailure("unsafe_output") }
            let format = try ArchiveFormat(account: account, chat: chat)
            let dest = try folder(output, account: account, chat: chat)
            return try dest.withArchiveLock {
                let marker = Data((format.zone + "\n").utf8)
                if let existing = try dest.read(".line-timezone", maxSize: 256) {
                    guard marker == existing else { throw ReadFailure("timezone_changed") }
                } else {
                    try dest.write(".line-timezone", data: marker)
                }
                var report = OutputReport()
                report.complete = chat.undecodable == 0 && !chat.messages.contains(where: \.bodyMissing)
                report.messageCount = chat.messages.count
                let groups = Dictionary(grouping: chat.messages) { format.day.string(from: $0.sentAt) }
                for day in groups.keys.sorted() {
                    let rows = groups[day] ?? []
                    let name = day + ".md"
                    let existing = try dest.read(name)
                    let merged = try format.merge(day, rows: rows, existing: existing)
                    if merged.data != existing {
                        try dest.write(name, data: merged.data, replacing: existing != nil)
                        report.files.append(dest.path + "/" + name)
                    }
                    report.newMessages += merged.added
                    for message in rows where message.media != nil {
                        do {
                            _ = try save(bytes(message), message: message, in: dest)
                        } catch let reason as ReadFailure where reason.reason == "media_not_cached" {
                            report.pendingMedia += 1
                            report.complete = false
                        }
                    }
                }
                return report
            }
        }
    }

    private func folder(_ output: OutputDirectory, account: AccountSnapshot, chat: Chat) throws -> OutputDirectory {
        try output.child("line-" + identifier(account.accountID)).child("chat-" + identifier(chat.chatID))
    }

    private func bytes(_ message: Message) throws -> Data {
        guard case .complete(let data) = message.media, !data.isEmpty else {
            throw ReadFailure("media_not_cached")
        }
        return data
    }

    private func save(_ data: Data, message: Message, in directory: OutputDirectory) throws -> String {
        let dir = try directory.child("media").child(identifier(message.messageID))
        // Never use a filename supplied by a sender as a filesystem component.
        let name = "content.bin"
        if let existing = try dir.read(name, maxSize: data.count) {
            guard existing == data else { throw ReadFailure("media_conflict") }
        } else {
            try dir.write(name, data: data)
        }
        return dir.path + "/" + name
    }
}

/// On case-insensitive volumes "A" and "a" must still name distinct objects.
private func identifier(_ id: String) -> String {
    SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
}

private struct ArchiveFormat {
    let day: DateFormatter
    let time: DateFormatter
    let zone: String
    let scope: String

    init(account: AccountSnapshot, chat: Chat) throws {
        guard let zone = account.timeZone else { throw ReadFailure("timezone_unknown") }
        self.zone = zone.identifier
        self.scope = identifier(account.accountID) + "/" + identifier(chat.chatID)
        func formatter(_ format: String) -> DateFormatter {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = zone
            formatter.dateFormat = format
            return formatter
        }
        day = formatter("yyyy-MM-dd")
        time = formatter("HH:mm:ss")
    }

    func label(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    func render(_ m: Message) -> String {
        let author = m.isOutgoing == true ? "我" : label(m.sender.displayName ?? "未知傳送者")
        let body = m.text ?? (m.bodyMissing ? "[內文未快取]" : "[\(m.type)]")
        let quoted = body.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines).map { "> " + label($0) }.joined(separator: "\n")
        return "**\(time.string(from: m.sentAt)) \(author)**\n\n" + quoted
    }

    private struct Block {
        let id: String
        let timestamp: Double
        let order: Int
        let pending: Bool
        let raw: String
    }

    func merge(_ date: String, rows: [Message], existing: Data?) throws -> (data: Data, added: Int) {
        let header = "<!-- line-v1 \(scope) \(date) \(zone) -->\n"
        let separator = "\n<!-- msg:"
        var blocks: [String: Block] = [:]
        if let existing {
            guard let old = String(data: existing, encoding: .utf8), !old.contains("\r") else {
                throw ReadFailure("invalid_archive")
            }
            let components = old.components(separatedBy: separator)
            guard components.first == header, components.count > 1 else { throw ReadFailure("invalid_archive") }
            for raw in components.dropFirst() {
                guard let end = raw.range(of: " -->\n**"), raw.hasSuffix("\n") else {
                    throw ReadFailure("invalid_archive")
                }
                let parts = raw[..<end.lowerBound].split(separator: " ").map(String.init)
                guard parts.count == 4, parts[0].count == 64, parts[0].allSatisfy(\.isHexDigit),
                      blocks[parts[0]] == nil, let timestamp = Double(parts[1]), timestamp.isFinite,
                      let order = Int(parts[2]), ["0", "1"].contains(parts[3]) else {
                    throw ReadFailure("invalid_archive")
                }
                blocks[parts[0]] = Block(id: parts[0], timestamp: timestamp, order: order,
                                         pending: parts[3] == "1", raw: raw)
            }
        }
        let oldCount = blocks.count
        var changed = false
        for message in rows {
            let id = identifier(message.messageID)
            if let prior = blocks[id], !prior.pending || message.bodyMissing { continue }
            let seconds = message.sentAt.timeIntervalSince1970
            let prefix = "\(id) \(seconds) \(message.order) \(message.bodyMissing ? 1 : 0) -->\n"
            blocks[id] = Block(id: id, timestamp: seconds, order: message.order, pending: message.bodyMissing,
                               raw: prefix + render(message) + "\n")
            changed = true
        }
        if !changed, let existing { return (existing, 0) }
        let ordered = blocks.values.sorted {
            ($0.timestamp, $0.order, $0.id) < ($1.timestamp, $1.order, $1.id)
        }
        let content = header + ordered.map { separator + $0.raw }.joined()
        let data = Data(content.utf8)
        guard data.count <= 64 * 1024 * 1024 else { throw ReadFailure("day_too_large") }
        return (data, blocks.count - oldCount)
    }
}
