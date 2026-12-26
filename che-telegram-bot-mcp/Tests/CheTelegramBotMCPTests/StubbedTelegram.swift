import Foundation
@testable import TelegramBotAPI

/// Answers every request of its own `URLSession` in place of Telegram and records the bodies, so
/// no test reaches the network. XCTest runs the tests one at a time, so the shared state is safe;
/// `makeAPI()` clears it.
final class StubbedTelegram: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var recorded: [(method: String, body: [String: Any])] = []

    /// The JSON bodies sent since `makeAPI()`, in order; an unreadable one is empty.
    static var bodies: [[String: Any]] { lock.withLock { recorded.map(\.body) } }
    /// The Bot API methods called since `makeAPI()`, in order.
    static var methods: [String] { lock.withLock { recorded.map(\.method) } }

    static func makeAPI() -> TelegramAPI {
        lock.withLock { recorded = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubbedTelegram.self]
        return TelegramAPI(token: "test", session: URLSession(configuration: configuration))
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let body = (try? JSONSerialization.jsonObject(with: Self.body(of: request))) as? [String: Any]
        Self.lock.withLock { Self.recorded.append((request.url?.lastPathComponent ?? "", body ?? [:])) }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"ok":true,"result":{"message_id":7}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// `URLSession` hands a protocol the body as a stream.
    private static func body(of request: URLRequest) -> Data {
        guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer[..<count])
        }
        return data
    }
}
