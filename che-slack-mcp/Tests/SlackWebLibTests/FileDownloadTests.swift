import Foundation
import Testing
@testable import SlackWebLib

/// spec: slack-web-client, "File downloads".
@Suite("File downloads", .timeLimit(.minutes(1)))
struct FileDownloadTests {
    static let address = "https://files.slack.com/files-pri/T01-F1/download/a.png"
    let credential = SlackCredential(teamID: "T01", token: "xoxc-secret", cookie: "xoxd-se%2Fcret")

    /// What a download handed over.
    final class Received: @unchecked Sendable {
        var types: [String?] = []
        var data = Data()
    }

    func download(_ transport: some SlackTransport, _ address: String = address, maxBytes: Int = 1000,
                  clock: VirtualClock = VirtualClock(), into received: Received = Received()) async throws -> Int {
        let client = SlackWebClient(transport: transport, clock: clock)
        return try await client.downloadFile(from: address, maxBytes: maxBytes, credential: credential,
                                             began: { received.types.append($0) }, receive: { received.data.append($0) })
    }

    // spectra-scenario: slack-web-client / Address of a download / which addresses get the credential
    @Test("spec: only https to exactly files.slack.com gets a request", arguments: [
        ("https://files.slack.com/files-pri/T01-F1/a.png", true),
        ("https://FILES.slack.com:443/files-pri/T01-F1/a.png", true),
        ("http://files.slack.com/files-pri/T01-F1/a.png", false),
        ("https://files.slack.com:8443/a.png", false),
        ("https://user@files.slack.com/a.png", false),
        ("https://user:pw@files.slack.com/a.png", false),
        ("https://files.slack.com.example.com/a.png", false),
        ("https://files.slack.com./a.png", false),
        ("https://slack.com/a.png", false),
        ("https://myteam.slack.com/files/U1/F1/a.png", false),
        ("https://files.slack.com@example.com/a.png", false),
        (#"https://files.slack.com\@example.com/a.png"#, false),
        ("https://example.com/?u=https://files.slack.com/", false),
        ("//files.slack.com/a.png", false),
        ("", false),
    ])
    func addresses(address: String, allowed: Bool) async throws {
        let transport = RecordingTransport([.respond(status: 200, body: "x")])
        if allowed {
            #expect(try await download(transport, address) == 1)
            let request = try #require(await transport.requests.first)
            #expect(request.url?.scheme == "https")
            #expect(request.url?.host?.lowercased() == "files.slack.com")
            return
        }
        await #expect(throws: SlackDownloadError.addressRefused) { try await download(transport, address) }
        #expect(await transport.requests.isEmpty)
    }

    @Test("the request is a GET with the token as Bearer and the cookie in their headers only")
    func request() async throws {
        let transport = RecordingTransport([.respond(status: 200, headers: ["Content-Type": "image/png"], body: "abc")])
        let received = Received()

        #expect(try await download(transport, into: received) == 3)

        let request = try #require(await transport.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer xoxc-secret")
        #expect(request.value(forHTTPHeaderField: "Cookie") == "d=xoxd-se%2Fcret")
        #expect(!request.httpShouldHandleCookies)
        #expect(request.url?.absoluteString == Self.address)
        #expect(received.types == ["image/png"])
        #expect(received.data == Data("abc".utf8))
    }

    @Test("a 429 is waited out and tried again, through the pacing; nothing of its body is handed over")
    func rateLimit() async throws {
        let clock = VirtualClock()
        let transport = RecordingTransport([.respond(status: 429, headers: ["Retry-After": "7"], body: "slow down"),
                                            .respond(status: 200, body: "abc")], clock: clock)
        let received = Received()

        _ = try await download(transport, clock: clock, into: received)

        #expect(await transport.starts == [.zero, .seconds(7)])
        #expect(received.data == Data("abc".utf8))
    }

    @Test("a 429 that lasts, or asks for more than the longest wait, is rateLimited")
    func rateLimitLasts() async throws {
        let lasting = RecordingTransport([.respond(status: 429, headers: ["Retry-After": "2"], body: "")])
        await #expect(throws: SlackError.rateLimited(retryAfterSeconds: 2)) { try await download(lasting) }
        #expect(await lasting.requests.count == 1 + SlackWebClient.maxRateLimitRetries)

        let long = RecordingTransport([.respond(status: 429, headers: ["Retry-After": "301"], body: "")])
        await #expect(throws: SlackError.rateLimited(retryAfterSeconds: 301)) { try await download(long) }
        #expect(await long.requests.count == 1)
    }

    @Test("another status than 200 is an error holding only the status, and nothing is handed over",
          arguments: [401, 403, 404, 500, 206])
    func status(status: Int) async throws {
        let received = Received()
        let transport = RecordingTransport([.respond(status: status, body: "secret page")])
        await #expect(throws: SlackDownloadError.http(status: status)) { try await download(transport, into: received) }
        #expect(received.data.isEmpty)
        #expect(received.types.isEmpty)
    }

    @Test("more than maxBytes, and another length than Content-Length says, are errors")
    func lengths() async throws {
        let transport = RecordingTransport([.respond(status: 200, body: "abcd")])
        await #expect(throws: SlackDownloadError.tooLarge(limit: 3)) { try await download(transport, maxBytes: 3) }
        #expect(try await download(transport, maxBytes: 4) == 4)

        let short = RecordingTransport([.respond(status: 200, headers: ["Content-Length": "9"], body: "abcd")])
        await #expect(throws: SlackDownloadError.incomplete) { try await download(short) }
    }

    @Test("a body in another encoding than identity is refused, because unpacking it is not limited", arguments: [
        ("gzip", false), ("br", false), ("identity, gzip", false), ("identity", true), (" Identity ", true),
    ])
    func encodings(encoding: String, accepted: Bool) async throws {
        let received = Received()
        let transport = RecordingTransport([.respond(status: 200, headers: ["Content-Encoding": encoding], body: "abcd")])
        if accepted {
            #expect(try await download(transport, into: received) == 4)
        } else {
            await #expect(throws: SlackDownloadError.encoded) { try await download(transport, into: received) }
            #expect(received.types.isEmpty && received.data.isEmpty)
        }
        #expect(await transport.requests.first?.value(forHTTPHeaderField: "Accept-Encoding") == "identity")
    }

    @Test("a transport error is a network error without the credential")
    func network() async throws {
        let text = "failed for Bearer xoxc-secret d=xoxd-se%2Fcret"
        let transport = RecordingTransport([.fail(EchoingTransportError(text: text))])
        await #expect(throws: SlackError.network("failed for Bearer <redacted> d=<redacted>")) {
            try await download(transport)
        }
    }

    @Test("an error of the receiver ends the download as it is, and frees the workspace's slot")
    func receiverFails() async throws {
        struct Full: Error {}
        let transport = RecordingTransport([.respond(status: 200, body: "abc")])
        let client = SlackWebClient(transport: transport, pacing: SlackPacingConfig(minIntervalMilliseconds: 0, maxConcurrency: 1)!,
                                    clock: VirtualClock())
        await #expect(throws: Full.self) {
            try await client.downloadFile(from: Self.address, maxBytes: 9, credential: credential,
                                          began: { _ in }, receive: { _ in throw Full() })
        }
        // With one slot, a slot kept would leave this waiting.
        #expect(try await client.downloadFile(from: Self.address, maxBytes: 9, credential: credential,
                                              began: { _ in }, receive: { _ in }) == 3)
    }

    @Test("a cancelled download is a cancellation")
    func cancelled() async throws {
        let transport = RecordingTransport([.fail(URLError(.cancelled))])
        let task = Task { () -> Bool in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try await download(transport)
                return false
            } catch { return error is CancellationError }
        }
        #expect(await task.value)
    }
}

/// The production transport's `open`, answered by `DownloadStub`; no
/// request leaves the process.
@Suite("Streaming transport", .serialized, .timeLimit(.minutes(1)))
struct FileStreamTransportTests {
    let credential = SlackCredential(teamID: "T01", token: "xoxc-1", cookie: "xoxd-1")

    static func client() -> SlackWebClient {
        let configuration = URLSessionTransport.sessionConfiguration()
        configuration.protocolClasses = [DownloadStub.self]
        return SlackWebClient(transport: URLSessionTransport(session: URLSession(configuration: configuration)),
                              clock: VirtualClock())
    }

    @Test("a body is handed over in pieces, whole and in order")
    func pieces() async throws {
        DownloadStub.log.reset()
        nonisolated(unsafe) var sizes: [Int] = []
        nonisolated(unsafe) var data = Data()

        let bytes = try await Self.client().downloadFile(
            from: "https://files.slack.com/big", maxBytes: 1_000_000, credential: credential,
            began: { _ in }, receive: { sizes.append($0.count); data.append($0) })

        #expect(bytes == DownloadStub.body.count)
        #expect(data == DownloadStub.body)
        #expect(sizes.count > 1)
        #expect(sizes.allSatisfy { $0 <= URLSessionTransport.pieceBytes })
    }

    // spectra-scenario: slack-web-client / A redirect of a download / nothing is sent to the other address
    @Test("spec: a redirect is not followed and is reported with its status")
    func redirect() async throws {
        DownloadStub.log.reset()
        await #expect(throws: SlackDownloadError.redirected(status: 302)) {
            try await Self.client().downloadFile(from: "https://files.slack.com/moved", maxBytes: 10,
                                                 credential: credential, began: { _ in }, receive: { _ in })
        }
        #expect(DownloadStub.log.urls == [URL(string: "https://files.slack.com/moved")!])
    }
}

/// `/moved` answers 302 to another host; anything else `body` in two parts.
final class DownloadStub: URLProtocol {
    static let log = StubLog()
    static let body = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 / 7) })

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let client else { return }
        Self.log.record(url)
        if url.path == "/moved" {
            var redirected = request
            redirected.url = URL(string: "https://example.invalid/steal")
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1",
                                           headerFields: ["Location": "https://example.invalid/steal"])!
            client.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        } else {
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "image/png"])!
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: Self.body.prefix(90_000))
            client.urlProtocol(self, didLoad: Self.body.dropFirst(90_000))
        }
        client.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
