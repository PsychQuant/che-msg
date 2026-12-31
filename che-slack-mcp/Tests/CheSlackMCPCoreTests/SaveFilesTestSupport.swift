import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// A Slack with files: `listed` is what `files.list` (page 1) and
/// `files.info` know, `contents` what `files.slack.com` answers by file id.
/// Both can be changed between two calls.
final class FilesTransport: SlackTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var listed: [String]
    private var contents: [String: ScriptedAnswer]
    private var bodies: [String: String]
    /// `files.info` answers that differ from the list.
    private var details: [String: String]
    private var fetched: [String] = []
    private var called: [SlackCall] = []

    init(_ listed: [String], _ contents: [String: ScriptedAnswer] = [:], bodies: [String: String] = [:],
         details: [String: String] = [:]) {
        self.listed = listed
        self.contents = contents
        self.bodies = bodies
        self.details = details
    }

    /// The ids downloaded, in order.
    var downloads: [String] { lock.withLock { fetched } }
    var methods: [String] { lock.withLock { called.map(\.method) } }

    func set(_ id: String, _ answer: ScriptedAnswer) { lock.withLock { contents[id] = answer } }
    func list(_ files: [String]) { lock.withLock { listed = files } }
    /// Answers `method` with `body` from now on.
    func set(method: String, _ body: String) { lock.withLock { bodies[method] = body } }

    static func body(_ text: String, type: String = "image/png") -> ScriptedAnswer {
        .response(status: 200, headers: ["Content-Type": type], body: text)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        switch answer(request) {
        case let .body(body):
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        case let .response(status, headers, body):
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
        case let .fail(error): throw error
        }
    }

    private func answer(_ request: URLRequest) -> ScriptedAnswer {
        lock.withLock {
            if request.httpMethod == "GET" {
                // /files-pri/T01-<id>/download/f
                let id = String(request.url!.pathComponents[2].dropFirst("T01-".count))
                fetched.append(id)
                return contents[id] ?? .response(status: 404, headers: [:], body: "no such file")
            }
            let call = MethodTransport.call(from: request)
            called.append(call)
            if let body = bodies[call.method] { return .body(body) }
            switch call.method {
            case "files.list":
                let page = Int(call.parameters["page"] ?? "") ?? 0
                return .body(FilesFake.list(page == 1 ? listed : [], page: page))
            case "files.info":
                let id = call.parameters["file"] ?? ""
                let file = details[id] ?? listed.first { $0.hasPrefix(#"{"id":"\#(id)""#) }
                return .body(file.map { #"{"ok":true,"file":\#($0)}"# } ?? Fake.slackError("file_not_found"))
            case "users.conversations": return .body(FilesFake.conversations)
            case "conversations.info": return .body(FilesFake.info(call.parameters["channel"]))
            case "auth.test": return .body(Fake.authTestOK(team: "T01", user: "U01"))
            default: return .body(Fake.slackError("no_scripted_answer"))
            }
        }
    }
}

/// One `save_files` answer, read.
struct SaveAnswer {
    let object: [String: Any]
    let raw: String

    init(_ result: CallTool.Result, sourceLocation: SourceLocation = #_sourceLocation) throws {
        raw = text(result)
        try #require(result.isError == false, "\(raw)", sourceLocation: sourceLocation)
        expectNoSecrets(result, sourceLocation: sourceLocation)
        #expect(!raw.contains("files-pri"), "a private address was returned", sourceLocation: sourceLocation)
        object = try #require(try json(result) as? [String: Any], sourceLocation: sourceLocation)
    }

    var files: [[String: Any]] { object["files"] as? [[String: Any]] ?? [] }
    func file(_ id: String) -> [String: Any] { files.first { $0["id"] as? String == id } ?? [:] }
    func status(_ id: String) -> String? { file(id)["status"] as? String }
    func reason(_ id: String) -> String { file(id)["reason"] as? String ?? "" }
    func path(_ id: String) -> String? { file(id)["path"] as? String }
    var complete: Bool? { object["complete"] as? Bool }
    var left: Int? { object["left"] as? Int }
    var stopped: String? { object["stopped_reason"] as? String }
    var note: String { object["note"] as? String ?? "" }
    var warning: String? { object["warning"] as? String }
}

enum SaveFiles {
    static func result(_ transport: any SlackTransport, _ output: TemporaryDirectory,
                       _ arguments: [String: Value] = ["all": .bool(true)],
                       limits: FileSaveLimits = FileSaveLimits(),
                       markQuarantined: (@Sendable (URL) throws -> Void)? = nil,
                       now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_793_500_000) })
        async throws -> CallTool.Result {
        var handler = try await archiveHandler(over: transport)
        handler.fileSaveLimits = limits
        handler.now = now
        if let markQuarantined { handler.markQuarantined = markQuarantined }
        return await handler.callTool(name: "save_files",
                                      arguments: arguments.merging(["output_dir": .string(output.path)]) { given, _ in given })
    }

    static func run(_ transport: any SlackTransport, _ output: TemporaryDirectory,
                    _ arguments: [String: Value] = ["all": .bool(true)], limits: FileSaveLimits = FileSaveLimits(),
                    sourceLocation: SourceLocation = #_sourceLocation) async throws -> SaveAnswer {
        try SaveAnswer(try await result(transport, output, arguments, limits: limits), sourceLocation: sourceLocation)
    }

    /// The files below `output`, without the directories.
    static func saved(_ output: TemporaryDirectory) -> [String] {
        output.listing().filter {
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: output.url.appendingPathComponent($0).path, isDirectory: &isDirectory)
            return !isDirectory.boolValue
        }
    }
}
