import Foundation

/// Why a download ended, when it was neither the network nor a rate limit
/// (`SlackError`). Holds no address: a private one is not repeated.
public enum SlackDownloadError: Error, Equatable, Sendable {
    /// Not an address the credential may be sent to; nothing was sent.
    case addressRefused
    case redirected(status: Int)
    case http(status: Int)
    case tooLarge(limit: Int)
    /// Another number of bytes than `Content-Length` says.
    case incomplete
    /// A body in another `Content-Encoding` than identity.
    case encoded
}

extension SlackWebClient {
    /// The one host file contents are fetched from: the host Slack's
    /// documentation names, and the one seen in `url_private`.
    public static let fileHost = "files.slack.com"

    /// `address` when the credential may be sent to it: https, exactly
    /// `fileHost`, the default port and no user information (spec:
    /// slack-web-client, "File downloads").
    static func fileURL(_ address: String) -> URL? {
        guard var parts = URLComponents(string: address, encodingInvalidCharacters: false),
              parts.scheme?.lowercased() == "https", parts.host?.lowercased() == fileHost,
              parts.port == nil || parts.port == 443, parts.user == nil, parts.password == nil
        else { return nil }
        parts.scheme = "https"
        parts.host = fileHost
        parts.port = nil
        parts.fragment = nil
        return parts.url
    }

    /// Fetches a file's contents. `began` gets the `Content-Type` of the 200
    /// answer, then `receive` its body piece by piece; an error either
    /// throws ends the download as it is. Returns the number of bytes. What
    /// `receive` got before an error is not a whole file.
    ///
    /// Paced and retried after a 429 like `call`. The workspace's slot is
    /// held until the body has ended.
    public func downloadFile(from address: String, maxBytes: Int, credential: SlackCredential,
                             began: (String?) throws -> Void,
                             receive: (Data) throws -> Void) async throws -> Int {
        guard let url = Self.fileURL(address) else { throw SlackDownloadError.addressRefused }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue("Bearer \(credential.token)", forHTTPHeaderField: "Authorization")
        request.setValue("d=\(credential.cookie)", forHTTPHeaderField: "Cookie")
        // URLSession unpacks a compressed body in memory, whatever its size.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        var retries = 0
        while true {
            try await pacer.acquire(workspace: credential.teamID)
            let result: Result<Int, any Error>
            do {
                result = .success(try await fetch(request, maxBytes: maxBytes, credential: credential,
                                                  began: began, receive: receive))
            } catch { result = .failure(error) }
            await pacer.release(workspace: credential.teamID)
            do {
                return try result.get()
            } catch let SlackError.rateLimited(seconds)
                where retries < Self.maxRateLimitRetries && seconds <= Self.maxRetryAfterSeconds {
                retries += 1
                try await clock.sleep(for: .seconds(seconds))
            }
        }
    }

    private func fetch(_ request: URLRequest, maxBytes: Int, credential: SlackCredential,
                       began: (String?) throws -> Void, receive: (Data) throws -> Void) async throws -> Int {
        let answer = try await reportingNetwork(credential) { try await transport.open(request) }
        defer { answer.cancel() }
        let response = answer.response
        switch response.statusCode {
        case 200: break
        case 429:
            let header = response.value(forHTTPHeaderField: "Retry-After")
            throw SlackError.rateLimited(retryAfterSeconds: SlackResponseClassifier.retryAfterSeconds(header))
        case 300...399: throw SlackDownloadError.redirected(status: response.statusCode)
        default: throw SlackDownloadError.http(status: response.statusCode)
        }
        let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?.trimmingCharacters(in: .whitespaces)
        guard ["", "identity"].contains(encoding?.lowercased() ?? "") else { throw SlackDownloadError.encoded }
        try began(response.value(forHTTPHeaderField: "Content-Type"))
        var bytes = 0
        var pieces = answer.pieces.makeAsyncIterator()
        while let piece = try await reportingNetwork(credential, { try await pieces.next() }) {
            bytes += piece.count
            guard bytes <= maxBytes else { throw SlackDownloadError.tooLarge(limit: maxBytes) }
            try receive(piece)
        }
        // A cancelled task's stream ends early without an error.
        try Task.checkCancellation()
        if let sent = response.value(forHTTPHeaderField: "Content-Length").flatMap({ Int($0) }), sent != bytes {
            throw SlackDownloadError.incomplete
        }
        return bytes
    }

    /// Turns what the transport throws into a cancellation, a refused
    /// redirect or a `SlackError.network` without the credential.
    private func reportingNetwork<T>(_ credential: SlackCredential, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            if let refused = error as? SlackRedirectRefused {
                throw SlackDownloadError.redirected(status: refused.status)
            }
            throw SlackError.network(error.localizedDescription).redacting(credential)
        }
    }
}
