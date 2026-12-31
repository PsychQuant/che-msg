import Foundation
import Testing
@testable import SlackWebLib

/// spec: slack-web-client, "File downloads", with the real URLSession and a
/// server in this process.
@Suite("Downloads from a loopback server", .timeLimit(.minutes(1)))
struct LoopbackDownloadTests {
    /// Sends what is meant for files.slack.com to the server.
    struct Rerouted: SlackTransport {
        let port: UInt16
        let real = URLSessionTransport()
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.unsupportedURL) }
        func open(_ request: URLRequest) async throws -> SlackStreamedAnswer {
            var request = request
            request.url = URL(string: "http://127.0.0.1:\(port)/a.png")
            return try await real.open(request)
        }
    }

    static func download(_ encoding: String?, _ body: Data, _ received: FileDownloadTests.Received) async throws
        -> (request: String, result: Result<Int, any Error>) {
        let server = try LoopbackServer(answer: Data(("HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nConnection: close\r\n"
            + (encoding.map { "Content-Encoding: \($0)\r\n" } ?? "") + "Content-Length: \(body.count)\r\n\r\n").utf8) + body)
        let client = SlackWebClient(transport: Rerouted(port: server.port), clock: VirtualClock())
        let result: Result<Int, any Error>
        do {
            result = .success(try await client.downloadFile(
                from: FileDownloadTests.address, maxBytes: 1000,
                credential: SlackCredential(teamID: "T01", token: "xoxc-1", cookie: "xoxd-1"),
                began: { received.types.append($0) }, receive: { received.data.append($0) }))
        } catch { result = .failure(error) }
        return (server.request(), result)
    }

    @Test("the request asks for the body as it is")
    func asksForIdentity() async throws {
        let received = FileDownloadTests.Received()
        let (request, result) = try await Self.download(nil, Data("abc".utf8), received)
        #expect(try result.get() == 3)
        #expect(received.data == Data("abc".utf8))
        let encodings = request.lowercased().split(separator: "\r\n").filter { $0.hasPrefix("accept-encoding:") }
        #expect(encodings == ["accept-encoding: identity"])
    }

    @Test("a body that is packed all the same is refused before any of it is handed over")
    func packed() async throws {
        let received = FileDownloadTests.Received()
        let gzip = try #require(Data(base64Encoded: "H4sIAAAAAAAC/0tMSgYAwkEkNQMAAAA="))
        let (_, result) = try await Self.download("gzip", gzip, received)
        #expect(throws: SlackDownloadError.encoded) { try result.get() }
        #expect(received.types.isEmpty && received.data.isEmpty)
    }
}

/// Answers one connection on 127.0.0.1 with `answer`. Every wait of it ends
/// after ten seconds.
final class LoopbackServer: @unchecked Sendable {
    let port: UInt16
    private let listener: Int32
    private let done = DispatchSemaphore(value: 0)
    private var received = Data()

    init(answer: Data) throws {
        listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let socket = listener
        Self.limit(socket)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socket, $0, length) == 0 && listen(socket, 1) == 0 && getsockname(socket, $0, &length) == 0
            }
        }
        port = UInt16(bigEndian: address.sin_port)
        guard bound else { throw URLError(.cannotConnectToHost) }
        Thread.detachNewThread { [self] in
            serve(answer)
            done.signal()
        }
    }

    deinit { close(listener) }

    private static func limit(_ socket: Int32) {
        var time = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    private func serve(_ answer: Data) {
        let connection = accept(listener, nil, nil)
        guard connection >= 0 else { return }
        defer { close(connection) }
        Self.limit(connection)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while received.range(of: Data("\r\n\r\n".utf8)) == nil {
            let count = read(connection, &buffer, buffer.count)
            guard count > 0 else { return }
            received.append(contentsOf: buffer[..<count])
        }
        _ = answer.withUnsafeBytes { write(connection, $0.baseAddress, $0.count) }
    }

    /// The head of the request, once the connection has ended.
    func request() -> String {
        _ = done.wait(timeout: .now() + 10)
        return String(decoding: received, as: UTF8.self)
    }
}
