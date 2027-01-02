import CryptoKit
import Darwin
import Foundation

extension TimeZone {
    /// The Mac's time zone now. `current` alone can keep the one from when
    /// the process started, and a server outlives a change (#227).
    static var mac: TimeZone {
        NSTimeZone.resetSystemTimeZone()
        return .current
    }
}

/// A file or a dedicated directory, fixed by the host. No scanning Downloads,
/// GUI automation or account resolution occurs in this reader.
package struct ExportReader: Sendable {
    package let root: URL
    private let readZone: @Sendable () -> TimeZone
    let maxBytes: Int
    var zone: TimeZone { readZone() }

    package static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/che-line-mcp/exports", isDirectory: true)
    }

    package init(root: URL, zone: @autoclosure @escaping @Sendable () -> TimeZone = .mac, maxBytes: Int = 32 * 1024 * 1024) {
        self.root = root
        readZone = zone
        self.maxBytes = maxBytes
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func chatID(_ name: String) -> String { "export_" + digest(Data(name.utf8)).prefix(24) }

    /// The chat ID of the only file, without parsing it.
    func singleChatID() throws -> String {
        try withSelection(requireSingle: true) { _, _, _, names in Self.chatID(names[0]) }
    }

    package func snapshot(requireSingle: Bool = false) throws -> AccountSnapshot {
        try indexedSnapshot(requireSingle: requireSingle).account
    }

    /// `zones`: the time zones of the files that are known, by the file's
    /// content revision. A file does not say its time zone; the others are
    /// read in the Mac's.
    func indexedSnapshot(requireSingle: Bool = false,
                         zones: [String: TimeZone] = [:]) throws -> (account: AccountSnapshot, versions: [String: String]) {
        var versions = [String: String]()
        var chats: [Chat] = []
        var revisions: [String] = []
        let zone = zone
        try forEachFile(requireSingle: requireSingle) { name, bytes in
            let id = Self.chatID(name)
            let revision = Self.digest(bytes)
            chats.append(try ExportParser(zone: zones[revision] ?? zone).parse(bytes, id: id, revision: revision))
            versions[id] = revision
            revisions.append(id + revision)
        }
        let account = AccountSnapshot("exports", revision: Self.digest(Data(revisions.joined().utf8)),
                                      timeZone: zone, chats: chats, origin: .exportFile)
        return (account, versions)
    }

    private func withSelection<T>(requireSingle: Bool, _ body: (Int32, stat, Bool, [String]) throws -> T) throws -> T {
        guard root.isFileURL, (root.host ?? "").isEmpty, !root.path.contains("\0"),
              !root.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else {
            throw ReadFailure("unsafe_export")
        }
        let fd = open(root.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw ReadFailure(errno == ENOENT ? "export_missing" : "unsafe_export") }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid() else { throw ReadFailure("unsafe_export") }
        let folder = info.st_mode & S_IFMT == S_IFDIR
        let names: [String]
        if folder {
            let duplicate = dup(fd)
            guard duplicate >= 0 else { throw ReadFailure("unsafe_export") }
            guard let dir = fdopendir(duplicate) else {
                close(duplicate)
                throw ReadFailure("unsafe_export")
            }
            defer { closedir(dir) }
            var files: [String] = []
            while true {
                errno = 0
                guard let entry = readdir(dir) else {
                    guard errno == 0 else { throw ReadFailure("unsafe_export") }
                    break
                }
                let length = Int(entry.pointee.d_namlen)
                let name = withUnsafeBytes(of: entry.pointee.d_name) {
                    String(bytes: $0.prefix(length), encoding: .utf8)
                }
                guard let name else { throw ReadFailure("unsafe_export") }
                if !name.hasPrefix("."), name.lowercased().hasSuffix(".txt") {
                    guard files.count < 256 else { throw ReadFailure("export_too_large") }
                    files.append(name)
                }
            }
            names = files.sorted()
        } else {
            guard root.pathExtension.lowercased() == "txt" else { throw ReadFailure("unsupported_export") }
            names = [root.lastPathComponent]
        }
        guard !names.isEmpty else { throw ReadFailure("export_missing") }
        if requireSingle && names.count != 1 { throw ReadFailure("select_one_export") }
        let result = try body(fd, info, folder, names)
        var current = stat()
        guard lstat(root.path, &current) == 0, unchanged(info, current) else {
            throw ReadFailure("source_changed")
        }
        return result
    }

    /// Only lightweight filesystem metadata is needed between background
    /// checks. Pin both the selected name and its underlying file identity.
    func singleFileIdentity() throws -> String {
        try withSelection(requireSingle: true) { fd, info, folder, names in
            let name = names[0]
            var file = info
            if folder, fstatat(fd, name, &file, AT_SYMLINK_NOFOLLOW) != 0 { throw ReadFailure("source_changed") }
            guard file.st_mode & S_IFMT == S_IFREG, file.st_nlink == 1, file.st_uid == geteuid()
            else { throw ReadFailure("unsafe_export") }
            let stamp = [String(info.st_dev), String(info.st_ino), String(file.st_dev), String(file.st_ino),
                         String(file.st_size), String(file.st_mtimespec.tv_sec), String(file.st_mtimespec.tv_nsec),
                         String(file.st_ctimespec.tv_sec), String(file.st_ctimespec.tv_nsec), name].joined(separator: "/")
            return Self.digest(Data(stamp.utf8))
        }
    }

    func forEachFile(requireSingle: Bool = false, _ visit: (String, Data) throws -> Void) throws {
        try withSelection(requireSingle: requireSingle) { fd, _, folder, names in
            var total = 0
            var versions: [(String, stat)] = []
            for name in names {
                let file = folder ? openat(fd, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC) : fd
                guard file >= 0 else { throw ReadFailure("unsafe_export") }
                defer { if folder { close(file) } }
                let (bytes, version) = try read(file, remaining: 64 * 1024 * 1024 - total)
                if folder { versions.append((name, version)) }
                total += bytes.count
                try visit(name, bytes)
            }
            // Editing an earlier file in place does not change its parent's
            // modification time. Revalidate every entry after the last parse.
            var current = stat()
            for (name, expected) in versions {
                guard fstatat(fd, name, &current, AT_SYMLINK_NOFOLLOW) == 0,
                      unchanged(expected, current) else { throw ReadFailure("source_changed") }
            }
        }
    }

    private func unchanged(_ a: stat, _ b: stat) -> Bool {
        a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_size == b.st_size &&
        a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec &&
        a.st_ctimespec.tv_sec == b.st_ctimespec.tv_sec && a.st_ctimespec.tv_nsec == b.st_ctimespec.tv_nsec
    }

    /// Validate a newly saved capture from the exact open file descriptor.
    /// This never enumerates Downloads or reopens a name after checking it.
    func validateCapture(_ fd: Int32) throws -> (messages: Int, skipped: Int) {
        let (bytes, _) = try read(fd, remaining: maxBytes)
        let chat = try ExportParser(zone: zone).parse(bytes, id: "capture", revision: "pending")
        guard !chat.messages.isEmpty else { throw ReadFailure("unsupported_export") }
        return (chat.messages.count, chat.undecodable)
    }

    private func read(_ fd: Int32, remaining: Int) throws -> (Data, stat) {
        var before = stat()
        guard fstat(fd, &before) == 0, before.st_uid == geteuid(), before.st_nlink == 1,
              before.st_mode & S_IFMT == S_IFREG else { throw ReadFailure("unsafe_export") }
        guard before.st_size > 0 else { throw ReadFailure("unsupported_export") }
        guard before.st_size <= min(maxBytes, remaining) else { throw ReadFailure("export_too_large") }
        var data = Data(count: Int(before.st_size))
        try data.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { throw ReadFailure("unsupported_export") }
            var offset = 0
            while offset < buffer.count {
                let n = Darwin.read(fd, base.advanced(by: offset), buffer.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw ReadFailure("source_changed") }
                offset += n
            }
        }
        var after = stat()
        guard fstat(fd, &after) == 0, unchanged(before, after) else { throw ReadFailure("source_changed") }
        return (data, after)
    }
}

private struct ExportParser {
    let zone: TimeZone
    private static let day = try! NSRegularExpression(
        pattern: #"^(\d{4})[./年-](\d{1,2})[./月-](\d{1,2})日?(?:\s*(?:[（(][^）)]{1,12}[）)]|[^\d\t ]{1,12}))?\s*$"#)
    private static let row = try! NSRegularExpression(
        pattern: #"^(上午|下午|AM|PM)?[ ]*(\d{1,2}):(\d{2})(?::(\d{2}))?[ ]*(AM|PM)?(?:\t| +)(.*)$"#,
        options: [.caseInsensitive])

    private func groups(_ pattern: NSRegularExpression, _ line: String) -> [String]? {
        guard let m = pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return (1..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: line).map { String(line[$0]) } ?? ""
        }
    }

    /// A quoted continuation may itself start with a date or a timestamp.
    /// Commit the extra lines only after a real closing quote. A broken
    /// quote must not swallow all subsequent messages.
    private func quoted(_ body: String, lines: [Substring], index: inout Int) -> String? {
        var part = body.dropFirst()
        var cursor = index
        var pieces: [Substring] = []
        while true {
            var rest = part
            while let quote = rest.firstIndex(of: "\"") {
                let next = rest[rest.index(after: quote)...]
                if next.isEmpty {
                    pieces.append(part[..<quote])
                    index = cursor
                    return pieces.joined(separator: "\n").replacingOccurrences(of: "\"\"", with: "\"")
                }
                guard next.first == "\"" else { return nil }
                rest = next.dropFirst()
            }
            guard cursor < lines.count else { return nil }
            pieces.append(part)
            part = lines[cursor]
            cursor += 1
        }
    }

    // The Traditional Chinese macOS export starts at a weekday line and
    // uses a single space after the clock, even for names containing spaces.
    private static let macDay = try! NSRegularExpression(
        pattern: #"^([0-9]{4})\.([0-9]{2})\.([0-9]{2}) 星期([日一二三四五六天])\s*$"#)
    private static let macRow = try! NSRegularExpression(
        pattern: #"^([01][0-9]|2[0-3]):([0-5][0-9]) (.+)$"#, options: [.dotMatchesLineSeparators])

    private func parseMac(_ lines: [Substring], id: String, revision: String) throws -> Chat {
        let invalid = ReadFailure("unsupported_export")
        let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var date: DateComponents?
        var messages: [Message] = []
        var parts: [String] = []
        var sentAt: Date?

        func flush() throws {
            guard let time = sentAt else { return }
            while parts.last == "" { parts.removeLast() }
            guard messages.count < 100_000 else { throw ReadFailure("export_too_large") }
            let rowID = "\(id):\(revision.prefix(16)):\(messages.count)"
            messages.append(Message(rowID, at: time, order: messages.count,
                                    text: parts.joined(separator: "\n"), type: "unknown"))
            sentAt = nil
            parts.removeAll(keepingCapacity: true)
        }

        for slice in lines {
            let line = String(slice)
            if let day = groups(Self.macDay, line) {
                guard date == nil || sentAt != nil else { throw invalid }
                try flush()
                guard let year = Int(day[0]), year > 0, let month = Int(day[1]), let number = Int(day[2])
                else { throw invalid }
                let stamp = DateComponents(year: year, month: month, day: number)
                guard let instant = calendar.date(from: stamp),
                      calendar.dateComponents([.year, .month, .day], from: instant) == stamp,
                      weekdays[calendar.component(.weekday, from: instant) - 1] == (day[3] == "天" ? "日" : day[3])
                else { throw invalid }
                date = stamp
            } else if let row = groups(Self.macRow, line) {
                try flush()
                guard var stamp = date else { throw invalid }
                stamp.hour = Int(row[0])
                stamp.minute = Int(row[1])
                // A time that this zone skips moves ahead. The file was saved
                // in another zone, and must not close the library (#227).
                guard let instant = calendar.date(from: stamp) else { throw invalid }
                sentAt = instant
                parts.append(row[2])
            } else {
                guard sentAt != nil else { throw invalid }
                parts.append(line)
            }
        }
        guard sentAt != nil else { throw invalid }
        try flush()
        return Chat(id, title: nil, messages: messages, senderUnavailable: true)
    }

    func parse(_ data: Data, id: String, revision: String) throws -> Chat {
        guard var raw = String(data: data, encoding: .utf8), !raw.contains("\0") else {
            throw ReadFailure("unsupported_export")
        }
        if raw.first == "\u{FEFF}" { raw.removeFirst() }
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", maxSplits: 400_000, omittingEmptySubsequences: false)
        guard lines.count <= 400_000 else { throw ReadFailure("export_too_large") }
        guard let first = lines.first, first.utf8.count <= 4096 else { throw ReadFailure("unsupported_export") }
        if !first.hasPrefix("[LINE]") {
            guard groups(Self.macDay, String(first)) != nil else { throw ReadFailure("unsupported_export") }
            return try parseMac(lines, id: id, revision: revision)
        }
        var title = first.dropFirst(6).trimmingCharacters(in: .whitespaces)
        for suffix in ["的聊天記錄","的聊天紀錄","的聊天记录","とのトーク"] where title.hasSuffix(suffix) {
            title.removeLast(suffix.count)
            if title.hasPrefix("與") || title.hasPrefix("和") { title.removeFirst() }
            break
        }
        if title.hasPrefix("Chat history with ") { title.removeFirst("Chat history with ".count) }
        guard !title.isEmpty else { throw ReadFailure("unsupported_export") }
        var date: DateComponents?
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var messages: [Message] = []
        var gaps = 0
        var index = 1
        var inHistory = false

        while index < lines.count {
            let line = String(lines[index])
            index += 1
            if line.isEmpty { continue }
            if let parts = groups(Self.day, line), let year = Int(parts[0]), let month = Int(parts[1]),
               let day = Int(parts[2]) {
                inHistory = true
                let components = DateComponents(year: year, month: month, day: day)
                guard let checked = calendar.date(from: components),
                      calendar.dateComponents([.year,.month,.day], from: checked) == components else {
                    gaps += 1; date = nil; continue
                }
                date = components
                continue
            }
            guard let parts = groups(Self.row, line), var stamp = date,
                  var hour = Int(parts[1]), let minute = Int(parts[2]), minute < 60 else {
                if inHistory { gaps += 1 }
                continue
            }
            let period = (parts[0] + parts[4]).uppercased()
            if !period.isEmpty {
                guard (1...12).contains(hour), ["上午","下午","AM","PM"].contains(period) else {
                    gaps += 1; continue
                }
                hour = hour % 12 + (["下午","PM"].contains(period) ? 12 : 0)
            }
            let second = Int(parts[3]) ?? 0
            guard hour < 24, second < 60 else { gaps += 1; continue }
            stamp.hour = hour; stamp.minute = minute; stamp.second = second
            guard let time = calendar.date(from: stamp),
                  calendar.dateComponents([.year,.month,.day,.hour,.minute,.second], from: time) == stamp else {
                gaps += 1; continue
            }
            let fields = parts[5].split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            let sender = fields.count == 2 ? String(fields[0]) : ""
            var body = String(fields.last ?? "")
            if fields.count == 1 {
                // Space-delimited exports do not identify where a display name
                // ends. Preserve the full text, with no inferred sender.
                gaps += 1
            }
            if body.hasPrefix("\"") {
                if let text = quoted(body, lines: lines, index: &index) {
                    body = text
                } else { gaps += 1 }
            }
            let kind: String
            if fields.count == 1 { kind = "unknown" }
            else if sender.isEmpty { kind = "system" }
            else if ["[照片]", "[圖片]", "[Photo]"].contains(body) { kind = "photo" }
            else if ["[貼圖]", "[Sticker]"].contains(body) { kind = "sticker" }
            else { kind = "text" }
            guard messages.count < 100_000 else { throw ReadFailure("export_too_large") }
            let rowID = "\(id):\(revision.prefix(16)):\(messages.count)"
            messages.append(Message(rowID, at: time, order: messages.count, text: body, type: kind,
                                    sender: Person(nil, sender.isEmpty ? nil : sender)))
        }
        guard !messages.isEmpty else { throw ReadFailure("unsupported_export") }
        return Chat(id, title: title, messages: messages, undecodable: gaps)
    }
}
