import Darwin
import Foundation

/// Only aggregate observations leave the scanner. A file signature cannot
/// establish the account, LINE schema, synchronization state, or message access.
public struct LocalStatus: Encodable, Sendable {
    public let accessPath = "path0"
    public let source = "local-cache"
    public let syncState = "unknown"
    public let lineState: String
    public fileprivate(set) var primaryCount = 0
    public fileprivate(set) var auxiliaryCount = 0
    public fileprivate(set) var sqliteHeaders = 0
    public fileprivate(set) var unknownHeaders = 0
    public fileprivate(set) var shortHeaders = 0
    public fileprivate(set) var unsafeFiles = 0
    public fileprivate(set) var unreadableFiles = 0
    public private(set) var readerStatus = "not_configured"
    public private(set) var canReadMessages: Bool
    public fileprivate(set) var reason: String
    public private(set) var blockedAt: String?

    package init(reason: String = "store_missing", lineState: LineAppState = .closed) {
        self.reason = reason
        self.lineState = lineState.rawValue
        self.canReadMessages = false
    }

    package static func verificationFailed(_ reason: String) -> Self {
        // Only fixed, reviewed codes leave the verification boundary. No
        // database errors, input strings or filenames can become status text.
        let stage: String
        switch reason {
        case "line_running", "line_state_unknown", "line_state_changed":
            stage = "app_state"
        case "multiple_stores", "store_missing", "store_busy", "read_failed", "unsafe_source",
             "permission_denied", "source_changed":
            stage = "source"
        case "short_header", "unrecognized_header", "open_failed", "sqlite_notadb", "sqlite_corrupt":
            stage = "file_format"
        case "unsupported_schema", "unsafe_session":
            stage = "schema"
        case "test_scope_required", "invalid_arguments", "chat_not_found", "identity_ambiguous":
            stage = "scope"
        case "invalid_record", "snapshot_too_large", "test_marker_missing", "test_marker_ambiguous",
             "incomplete_test":
            stage = "verification"
        default:
            stage = "unknown"
        }
        let reason = stage == "unknown" ? "unknown" : reason
        let state: LineAppState
        switch reason {
        case "line_running": state = .running
        case "line_state_unknown", "line_state_changed", "unknown": state = .unknown
        default: state = .closed
        }
        var status = Self(reason: reason, lineState: state)
        status.readerStatus = "blocked"
        status.blockedAt = stage
        return status
    }

    static func verifiedStore() -> Self {
        Self(reason: "ready")
    }

    /// File evidence and registered capabilities are independent. Only a
    /// verified reader can report "ready". A header check alone never does.
    package func reportingReader(_ operations: Set<ReadOperation>?) -> Self {
        guard let operations, blockedAt == nil else { return self }
        var result = self
        let hasMessages = operations.contains(.history) || operations.contains(.search)
        result.readerStatus = hasMessages ? "configured" : "metadata_only"
        result.canReadMessages = hasMessages && lineState == "closed" && reason == "ready"
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case accessPath, source, syncState, lineState, readerStatus, canReadMessages, reason, blockedAt
        case primaryCount, auxiliaryCount, sqliteHeaders, unknownHeaders, shortHeaders, unsafeFiles, unreadableFiles
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(accessPath, forKey: .accessPath)
        try c.encode(source, forKey: .source)
        try c.encode(syncState, forKey: .syncState)
        try c.encode(lineState, forKey: .lineState)
        try c.encode(readerStatus, forKey: .readerStatus)
        try c.encode(canReadMessages, forKey: .canReadMessages)
        try c.encode(reason, forKey: .reason)
        try c.encodeIfPresent(blockedAt, forKey: .blockedAt)
        // Only the standalone header scan counts all candidates. Do not
        // present unmeasured counters as zero in a native preflight report.
        guard readerStatus == "not_configured", lineState == "closed" else { return }
        try c.encode(primaryCount, forKey: .primaryCount)
        try c.encode(auxiliaryCount, forKey: .auxiliaryCount)
        try c.encode(sqliteHeaders, forKey: .sqliteHeaders)
        try c.encode(unknownHeaders, forKey: .unknownHeaders)
        try c.encode(shortHeaders, forKey: .shortHeaders)
        try c.encode(unsafeFiles, forKey: .unsafeFiles)
        try c.encode(unreadableFiles, forKey: .unreadableFiles)
    }
}

public struct NativeProbe: Sendable {
    private let directory: URL
    private let appState: @Sendable () -> LineAppState

    /// The host fixes the source. Tool arguments and environment variables
    /// cannot select a database. An alternate directory is internal to tests.
    public init() {
        directory = Self.storeDirectory
        appState = { LineAppState.current() }
    }

    static var storeDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Containers/jp.naver.line.mac/Data/Library/Containers/jp.naver.line/Data/db")
    }

    static func isPrimaryName(_ name: String) -> Bool {
        name.hasSuffix(".edb") && name.utf8.count == 36 &&
            name.dropLast(4).allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    init(directory: URL, appState: @escaping @Sendable () -> LineAppState = { .closed }) {
        self.directory = directory
        self.appState = appState
    }

    public func inspect() -> LocalStatus {
        let before = appState()
        if let refusal = before.refusal { return LocalStatus(reason: refusal, lineState: before) }
        let result = inspectClosedStore()
        let after = appState()
        guard after == .closed else { return LocalStatus(reason: "line_state_changed", lineState: after) }
        return result
    }

    private func inspectClosedStore() -> LocalStatus {
        var status = LocalStatus()
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else {
            status.reason = Self.failure(errno)
            return status
        }
        var primaryIssues = Set<String>()
        // scan takes ownership of fd and closes it.
        if let issue = Self.scan(fd, auxiliary: false, status: &status, primaryIssues: &primaryIssues) {
            status.reason = issue
        } else if status.primaryCount > 0 {
            status.reason = primaryIssues.count == 1 ? (primaryIssues.first ?? "unknown") : "mixed_sources"
        }
        return status
    }

    static func failure(_ error: Int32) -> String {
        switch error {
        case ENOENT: return "store_missing"
        case EACCES, EPERM: return "permission_denied"
        case ELOOP, ENOTDIR, EISDIR: return "unsafe_source"
        case EBUSY, EAGAIN: return "store_busy"
        default: return "read_failed"
        }
    }

    private static func scan(_ fd: Int32, auxiliary: Bool, status: inout LocalStatus,
                             primaryIssues: inout Set<String>) -> String? {
        guard let dir = fdopendir(fd) else {
            let issue = failure(errno)
            close(fd)
            return issue
        }
        defer { closedir(dir) }
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                let code = errno
                return code == 0 ? nil : failure(code)
            }
            let count = Int(entry.pointee.d_namlen)
            let name = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(count), as: UTF8.self)
            }
            if !auxiliary && name == "AutoSuggest" {
                let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                if child < 0 {
                    let issue = failure(errno)
                    if issue == "unsafe_source" { status.unsafeFiles += 1 }
                    else { status.unreadableFiles += 1 }
                } else if scan(child, auxiliary: true, status: &status, primaryIssues: &primaryIssues) != nil {
                    status.unreadableFiles += 1
                }
                continue
            }
            // These are filename *shapes*, not account identifiers. Exclude
            // WAL/SHM companions, imports and unrelated database names.
            let edb = name.hasSuffix(".edb")
            // The db directory also holds an extensionless auxiliary cache.
            // Count its header separately from the primary store's availability.
            guard edb || (!auxiliary && name.count == 32) else { continue }
            let parts = name.dropLast(edb ? 4 : 0).split(separator: "_", omittingEmptySubsequences: false)
            guard let stem = parts.last, stem.count == 32,
                  stem.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                  parts.count == 1 || (parts.count == 2 && (1...24).contains(parts[0].count)
                      && parts[0].allSatisfy({ $0.isASCII && $0.isLetter })) else { continue }
            let primary = !auxiliary && isPrimaryName(name)
            if primary { status.primaryCount += 1 } else { status.auxiliaryCount += 1 }
            let issue = inspectFile(fd, name)
            if primary { primaryIssues.insert(issue) }
            switch issue {
            case "unsupported_version": status.sqliteHeaders += 1
            case "unrecognized_header": status.unknownHeaders += 1
            case "short_header": status.shortHeaders += 1
            case "unsafe_source": status.unsafeFiles += 1
            default: status.unreadableFiles += 1
            }
        }
    }

    private static func inspectFile(_ directory: Int32, _ name: String) -> String {
        var before = stat()
        guard fstatat(directory, name, &before, AT_SYMLINK_NOFOLLOW) == 0 else { return failure(errno) }
        guard before.st_mode & S_IFMT == S_IFREG, before.st_nlink == 1 else { return "unsafe_source" }
        let fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return failure(errno) }
        defer { close(fd) }
        var current = stat()
        guard fstat(fd, &current) == 0 else { return failure(errno) }
        guard current.st_dev == before.st_dev, current.st_ino == before.st_ino,
              current.st_nlink == 1, current.st_mode & S_IFMT == S_IFREG else { return "unsafe_source" }
        var bytes = [UInt8](repeating: 0, count: 16)
        let n = bytes.withUnsafeMutableBytes { pread(fd, $0.baseAddress, $0.count, 0) }
        guard n >= 0 else { return failure(errno) }
        guard n == bytes.count else { return "short_header" }
        return bytes.elementsEqual("SQLite format 3\0".utf8) ? "unsupported_version" : "unrecognized_header"
    }
}
