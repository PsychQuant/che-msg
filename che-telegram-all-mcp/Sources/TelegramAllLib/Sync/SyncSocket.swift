import Darwin
import Foundation

/// Where the sync process listens for the requests it takes (telegram-sync-process, PsychQuant/che-msg#62): a
/// Unix domain socket in a directory of its own next to the state file, because the directory of the state file,
/// `~/.cache`, can be open to others.
public struct SyncSocket: Sendable {
    /// Why the socket cannot be made or used.
    struct Unusable: LocalizedError, Equatable {
        let reason: String
        var errorDescription: String? { reason }
    }

    /// What `sockaddr_un` holds besides the final NUL.
    static let longestPath = MemoryLayout.size(ofValue: sockaddr_un().sun_path) - 1

    let directory: URL
    var url: URL { directory.appendingPathComponent("relay.sock") }

    public init(cacheDirectory: URL) {
        directory = cacheDirectory.appendingPathComponent("che-telegram-all-mcp.sync")
    }

    /// The user ID of the process at the other end of a connection.
    public static let peerUserID: @Sendable (Int32) -> uid_t? = { descriptor in
        var user = uid_t(), group = gid_t()
        return getpeereid(descriptor, &user, &group) == 0 ? user : nil
    }

    /// The path as an address holds it. One that does not fit is refused: cut short it would be another file.
    private func addressPath() throws -> [UInt8] {
        let path = Array(url.path.utf8)
        guard path.count <= Self.longestPath else {
            throw Unusable(reason: "the path of its socket is longer than \(Self.longestPath) bytes")
        }
        return path
    }

    /// Calls `body` with the address.
    func withAddress<T>(_ body: (UnsafePointer<sockaddr>, socklen_t) throws -> T) throws -> T {
        let path = try addressPath()
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        return try withUnsafePointer(to: &address) {
            try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { try body($0, length) }
        }
    }

    /// Makes the directory and the socket, both for the user only, and listens. The caller holds TDLib, so a socket
    /// that is already there belongs to nobody any more. Returns a descriptor that does not block.
    func listen() throws -> Int32 {
        _ = try addressPath()
        try makeDirectory()
        guard remove() else { throw Unusable(reason: "\(url.lastPathComponent) is there and is not a socket") }
        let descriptor = try Self.newSocket()
        do {
            // Nobody else can enter the directory, and nobody can connect before `listen`.
            guard try withAddress({ bind(descriptor, $0, $1) }) == 0, chmod(url.path, 0o600) == 0,
                  fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0, Darwin.listen(descriptor, SOMAXCONN) == 0 else {
                throw Unusable(reason: "its socket cannot be made: \(String(cString: strerror(errno)))")
            }
            return descriptor
        } catch {
            close(descriptor)
            throw error
        }
    }

    /// Removes the socket. False when something else is at its place, which stays there.
    @discardableResult
    func remove() -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return true }
        guard info.st_mode & S_IFMT == S_IFSOCK else { return false }
        unlink(url.path)
        return true
    }

    func connect() throws -> UnixStream {
        let stream = UnixStream(descriptor: try Self.newSocket())
        guard try withAddress({ Darwin.connect(stream.descriptor, $0, $1) }) == 0 else {
            switch errno {
            case ENOENT, ENOTDIR: throw Unusable(reason: "its socket is not there")
            case ECONNREFUSED: throw Unusable(reason: "nothing answers at its socket")
            default: throw Unusable(reason: "its socket cannot be used: \(String(cString: strerror(errno)))")
            }
        }
        return stream
    }

    private static func newSocket() throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Unusable(reason: "no socket can be made: \(String(cString: strerror(errno)))") }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        return descriptor
    }

    /// The same checks as for the chat cache: the user's own directory, not a link, closed to others.
    private func makeDirectory() throws {
        let parent = open(directory.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard parent >= 0 else { throw Unusable(reason: "the directory of the state file cannot be opened") }
        do {
            _ = try CacheFolder(descriptor: parent, owner: getuid()).subfolder(directory.lastPathComponent, creating: true)
        } catch CacheUnavailable.unsafePath {
            throw Unusable(reason: "\(directory.lastPathComponent) is a symbolic link, belongs to another user or cannot be closed to others")
        } catch {
            throw Unusable(reason: "the directory \(directory.lastPathComponent) cannot be made or written")
        }
    }
}

/// One end of a connection, closed when released.
final class UnixStream: Sendable {
    let descriptor: Int32
    /// Whether writing to a peer that has gone away is an error rather than a SIGPIPE, which would end this
    /// process. macOS refuses the option for a connection whose peer had gone before it was accepted.
    private let isSafeToWrite: Bool

    init(descriptor: Int32) {
        self.descriptor = descriptor
        var on: Int32 = 1
        isSafeToWrite = setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        // An accepted connection takes this over from a listening socket that does not block.
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) & ~O_NONBLOCK)
    }

    deinit { close(descriptor) }

    /// How long one read or write waits for the peer; without it, as long as the peer is there.
    func setTimeout(seconds: Int) {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        for option in [SO_RCVTIMEO, SO_SNDTIMEO] {
            setsockopt(descriptor, SOL_SOCKET, option, &timeout, socklen_t(MemoryLayout<timeval>.size))
        }
    }

    /// Up to and with the first newline, or nil when the connection ends, waits too long or sends more than `limit`
    /// bytes before one.
    func readLine(limit: Int) -> Data? {
        var line = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while line.count <= limit {
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            if let end = buffer[..<count].firstIndex(of: UInt8(ascii: "\n")) { return line + buffer[...end] }
            line += buffer[..<count]
        }
        return nil
    }

    /// Whether the peer has ended the connection. Does not wait, and drops what the peer has sent.
    func peerHasEnded() -> Bool {
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = recv(descriptor, &buffer, buffer.count, MSG_DONTWAIT)
            if count > 0 || (count < 0 && errno == EINTR) { continue }
            return count == 0 || errno != EAGAIN
        }
    }

    func write(_ data: Data) throws {
        guard isSafeToWrite else { throw POSIXError(.EPIPE) }
        try data.withUnsafeBytes { bytes in
            var written = 0
            while written < bytes.count {
                let count = Darwin.write(descriptor, bytes.baseAddress! + written, bytes.count - written)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                written += count
            }
        }
    }
}
